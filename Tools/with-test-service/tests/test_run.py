import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = os.getenv("TEST_SERVICE_CLI", str(ROOT / "with-test-service"))
FIXTURE = [sys.executable, "-IB", str(ROOT / "tests" / "fixture.py")]


def await_value(fn, seconds=6):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        value = fn()
        if value:
            return value
        time.sleep(0.04)
    raise AssertionError(f"等待超时 {fn}")


def listening(port):
    with socket.socket() as s:
        s.settimeout(0.2)
        return s.connect_ex(("127.0.0.1", port)) == 0


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False


class TestRun(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(dir="/private/tmp")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.env = dict(os.environ, HOME=tmp.name)
        self.stamp = str(self.home / "port")

    def spawn(self, args):
        proc = subprocess.Popen(args, env=self.env, cwd=self.home, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        self.addCleanup(self.close, proc)
        return proc

    def close(self, proc):
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=8)
        proc.stderr.close()

    def result(self, proc, want):
        code = proc.wait(timeout=10)
        self.assertEqual(code, want, proc.stderr.read())

    def live(self, stamp=None):
        path = Path(stamp or self.stamp)
        await_value(path.exists)
        return json.loads(path.read_text())

    def gone(self, info):
        await_value(lambda: not alive(info["pid"]))
        self.assertFalse(listening(info["port"]))

    def run_cmd(self, args, **options):
        return subprocess.run([CLI, *args], capture_output=True, text=True, timeout=10,
                              env=self.env, cwd=self.home, **options)

    def test_exit_and_argv(self):
        arg = '空 格;$HOME * && echo "test"'
        code = "import sys; print(sys.argv[1]);sys.exit(23)"
        result = self.run_cmd(["run", "--", sys.executable, "-c", code, arg])
        self.assertEqual(result.returncode, 23, result.stderr)
        self.assertEqual(result.stdout.strip(), arg)
        self.assertNotIn(arg, result.stderr)

    def test_orphan_after_failure(self):
        proc = self.spawn([CLI, "run", "--", *FIXTURE, "orphan", self.stamp, "0"])
        info = self.live()
        self.result(proc, 17)
        self.gone(info)


    def test_ttl(self):
        proc = self.spawn([CLI, "run", "--ttl", "1", "--", *FIXTURE, "branch", self.stamp, "0"])
        self.result(proc, 124)
        self.gone(self.live())

    def test_term_and_stubborn_child(self):
        proc = self.spawn([CLI, "run", "--", *FIXTURE, "hard", self.stamp, "0"])
        info = self.live()
        proc.terminate()
        self.result(proc, 143)
        self.gone(info)

    def test_wrapper_killed(self):
        proc = self.spawn([CLI, "run", "--", *FIXTURE, "branch", self.stamp, "0"])
        info = self.live()
        proc.kill()
        self.assertEqual(proc.wait(timeout=3), -signal.SIGKILL)
        self.gone(info)

    def test_parent_dies(self):
        script = ("import subprocess,sys,time,pathlib;subprocess.Popen(sys.argv[1:]);"
                  "\nwhile not pathlib.Path(sys.argv[-2]).exists(): time.sleep(.02)")
        parent = self.spawn([sys.executable, "-c", script, CLI, "run", "--", *FIXTURE, "branch", self.stamp, "0"])
        info = self.live()
        self.assertEqual(parent.wait(timeout=4), 0)
        self.gone(info)

    def test_missing_command(self):
        result = self.run_cmd(["run", "--", "/no/such/test/program"])
        self.assertEqual(result.returncode, 127, result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def listings(self):
        return json.loads(self.run_cmd(["list", "--json"], check=True).stdout)

    def test_lifetime_control(self):
        command = [CLI, "run", "--ttl", "2", "--", *FIXTURE, "branch", self.stamp, "0"]
        proc = self.spawn(command)
        info = self.live()
        listing, = await_value(self.listings)
        key = listing["id"]
        self.assertEqual(listing["pid"], info["pgid"])
        self.assertEqual(listing["ports"], [info["port"]])
        self.assertEqual(Path(listing["project"]), self.home)
        self.assertTrue(listing["started"])
        self.assertNotIn("fixture.py", json.dumps(listing))
        self.assertIn(key, self.run_cmd(["list"]).stdout)
        self.assertEqual(self.run_cmd(["renew", key, "--ttl", "8"]).returncode, 0)
        time.sleep(2.1)
        self.assertTrue(listening(info["port"]))
        self.assertGreater(self.listings()[0]["remaining"], 1)
        self.assertEqual(self.run_cmd(["stop", key]).returncode, 0)
        self.result(proc, 143)
        self.gone(info)
        self.assertEqual(self.listings(), [])
        self.assertNotEqual(self.run_cmd(["stop", key]).returncode, 0)

    def test_run_isolation(self):
        other = self.stamp + "-other"
        a = self.spawn([CLI,"run","--",*FIXTURE,"service",self.stamp,"0"])
        b = self.spawn([CLI,"run","--",*FIXTURE,"service",other,"0"])
        one, two = self.live(), self.live(other)
        runs = self.listings()
        self.assertEqual(len(runs), 2)
        key = next(r["id"] for r in runs if r["pid"] == one["pid"])
        for invalid in [str(two["pid"]), "../" + key, "0000000000000000"]:
            self.assertNotEqual(self.run_cmd(["stop",invalid]).returncode, 0)
        self.assertTrue(listening(one["port"]))
        self.run_cmd(["stop",key], check=True)
        self.result(a, 143)
        self.gone(one)
        self.assertTrue(listening(two["port"]))
        b.send_signal(signal.SIGINT)
        self.result(b, 130)
        self.gone(two)

    def free_port(self):
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            return str(sock.getsockname()[1])

    def test_service_and_checks(self):
        port = self.free_port()
        test = ("import socket, sys;socket.create_connection(('127.0.0.1',int(sys.argv[1])));"
                "print('端口就绪');sys.exit(37)")
        res = self.run_cmd(["run","--port",port,"--",*FIXTURE,"branch",self.stamp,port,
                            ":::",sys.executable,"-c",test,port])
        self.assertEqual(res.returncode, 37, res.stderr)
        self.assertEqual(res.stdout.strip(), "端口就绪")
        self.gone(self.live())
        self.assertEqual(self.listings(), [])

    def test_busy_port_never_triggers_checks(self):
        other = self.spawn([*FIXTURE,"alone",self.stamp,"0"])
        existing = self.live()
        check = "from pathlib import Path;Path('unexpected').touch()"
        res = self.run_cmd(["run","--port",str(existing["port"]),"--wait","1","--",
                            "/bin/sleep","8",":::",sys.executable,"-c",check])
        self.assertEqual(res.returncode,124,res.stderr)
        self.assertFalse((self.home/"unexpected").exists())
        self.assertIsNone(other.poll())
        self.assertTrue(listening(existing["port"]))

    def test_service_exits_before_ready(self):
        res = self.run_cmd(["run","--port",self.free_port(),"--","/usr/bin/true",
                            ":::","/usr/bin/true"])
        self.assertEqual(res.returncode,125,res.stderr)

    def test_bad_parameters(self):
        for args in [["--ttl","0"], ["--ttl","-2"], ["--port","65536"], ["--port","0"]]:
            res = self.run_cmd(["run",*args,"--","/usr/bin/true"])
            self.assertEqual(res.returncode, 2)
        for tail in [[":::", "a"],["run", "--","a",":::"],["run","--","a",":::","b"]]:
            self.assertEqual(self.run_cmd(tail).returncode, 2)


    def test_real_node_and_python(self):
        import shutil
        node = shutil.which("node")
        if not node:
            self.skipTest("需要 Node.js")
        code = ("const {spawn}=require('node:child_process');const fs=require('node:fs');"
                "spawn(process.argv[1],process.argv.slice(2),{stdio:'ignore'});"
                "setInterval(()=>{if(fs.existsSync(process.argv.at(-2)))process.exit(0)},20)")
        proc = self.spawn([CLI,"run","--",node,"-e",code,*FIXTURE,"alone",self.stamp,"0"])
        info = self.live()
        self.result(proc,0)
        self.gone(info)

    def test_check_is_also_reaped(self):
        stamp = self.stamp + "-test"
        port = self.free_port()
        proc = self.spawn([CLI,"run","--port",port,"--",*FIXTURE,"alone",self.stamp,port,
                           ":::",*FIXTURE,"branch",stamp,"0"])
        service, check = self.live(), self.live(stamp)
        row, = self.listings()
        self.assertEqual(row["ports"], sorted([service["port"], check["port"]]))
        self.assertEqual(row["check_pid"], check["pgid"])
        proc.send_signal(signal.SIGHUP)
        self.result(proc,129)
        self.gone(service)
        self.gone(check)

    def test_refuse_orphaned_start(self):
        script = ("import os,sys,time,pathlib;top=os.getpid();pid=os.fork();\n"
                  "if pid: os._exit(0)\n"
                  "while os.getppid()==top: time.sleep(.01)\n"
                  "os.execv(sys.argv[1],sys.argv[1:])")
        target = "from pathlib import Path;Path('unexpected').touch()"
        proc = self.spawn([sys.executable,"-c",script,CLI,"run","--",sys.executable,"-c",target])
        self.result(proc,0)
        self.assertFalse((self.home/"unexpected").exists())

    def test_public_state_dir_rejected(self):
        control = self.home/".local/state/with-test-service"
        control.mkdir(parents=True)
        control.chmod(0o755)
        result = self.run_cmd(["run","--","/usr/bin/true"])
        self.assertNotEqual(result.returncode,0)
        self.assertIn("仅本人可访问", result.stderr)

    def test_backpressure_does_not_prevent_timeout(self):
        flood = "import os,signal;signal.alarm(12);os.write(2,b'x'*(2**22))"
        proc = self.spawn([CLI,"run","--ttl","1","--",sys.executable,"-c",flood])
        try:
            self.assertEqual(proc.wait(timeout=4),124)
        finally:
            proc.stderr.close()

    def test_simultaneous_service_failure(self):
        service = """import os, socket, pathlib, time, signal, sys
signal.alarm(10)
s = socket.socket()
s.bind(('127.0.0.1',int(sys.argv[1])))
s.listen()

while not pathlib.Path('go').exists(): time.sleep(.01)
sys.exit(41)"""
        check = """import time, pathlib, signal
signal.alarm(10)
pathlib.Path('ready').touch()
while not pathlib.Path('go').exists(): time.sleep(.01)
time.sleep(.1)"""
        port = self.free_port()
        proc = self.spawn([CLI,"run","--port",port,"--",sys.executable,"-c",service,port,
                           ":::",sys.executable,"-c",check])
        await_value((self.home/"ready").exists)
        # 模拟控制端发起查询后短暂停顿，让两个退出事件在同一批次到达。
        address, = self.home.rglob("*.sock")
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as peer:
            peer.connect(str(address))
            time.sleep(.13)
            (self.home/"go").touch()
            time.sleep(.3)
        self.result(proc,125)

    def test_exit_after_deadline_is_timeout(self):
        # 截止时间从命令启动前计起，子进程退出事件不能覆盖到期结果。
        result = self.run_cmd(["run","--ttl","1","--","/bin/sleep","1.01"])
        self.assertEqual(result.returncode,124,result.stderr)

"""命令行入口和临时监护进程相互独立。任何时刻只持有本次命令的进程对象。"""
import datetime
import math
import os
import select
import signal
import subprocess
import threading
import time

from control import MAX_SECONDS, channel, receive, respond
from groups import Job, TICK, ports, shutdown, status, wait_events

DEFAULT_TTL = 1800
DEFAULT_WAIT = 30
READY_POLL = 0.25
LOG_BUDGET = 0.04
TIMEOUT = 124
ERROR = 125
CANCEL = 143
SIGNALS = (signal.SIGTERM, signal.SIGHUP, signal.SIGINT, signal.SIGQUIT)


def note(message):
    # stderr 可能已被服务写满，日志不能拖住超时或回收。
    writer = threading.Thread(target=write_note, args=(message,), daemon=True)
    writer.start()
    writer.join(LOG_BUDGET)


def write_note(message):
    try:
        os.write(2, ("[with-test-service] " + message + "\n").encode())
    except OSError:
        pass


class Lifetime:
    def __init__(self, owner):
        self.owner = owner
        self.cancelled = None
        for signum in SIGNALS:
            signal.signal(signum, self.interrupt)

    def interrupt(self, signum, frame):
        self.cancelled = signum

    def reason(self):
        if os.getppid() != self.owner:
            return signal.SIGTERM
        return self.cancelled


def forward(child, lifetime):
    # waitpid 返回后立即停止发信号，避免按已释放的 PID 操作。
    notified = False
    while True:
        pid, code = os.waitpid(child, os.WNOHANG)
        if pid:
            return os.WEXITSTATUS(code) if os.WIFEXITED(code) else 128 + os.WTERMSIG(code)
        reason = lifetime.reason()
        if reason and not notified:
            try:
                os.kill(child, reason)
            except ProcessLookupError:
                pass
            notified = True
        time.sleep(TICK)


def supervise(options):
    signal.signal(signal.SIGCHLD, signal.SIG_DFL)
    lifetime = Lifetime(os.getppid())
    if lifetime.owner <= 1:
        note("启动时已经脱离调用方，请通过前台命令或宿主托管会话运行")
        return ERROR
    parent = os.getpid()
    child = os.fork()
    if child:
        return forward(child, lifetime)
    # 前台入口被强杀时，监护进程仍能完成限时回收。它自身不驻留。
    code = ERROR
    try:
        os.setsid()
        lifetime.owner = parent
        if not lifetime.reason():
            code = Run(options, lifetime).execute()
    except FileNotFoundError:
        note("未找到启动命令或工作目录")
        code = 127
    except (OSError, RuntimeError, subprocess.SubprocessError) as exc:
        note("运行或清理失败 " + str(exc))
    finally:
        os._exit(code)


class Run:
    def __init__(self, options, lifetime):
        self.opt = options
        self.lifetime = lifetime
        self.deadline = time.monotonic() + options.ttl
        self.started = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
        self.project = os.getcwd()
        self.check = None
        self.ready = options.port is None
        self.ready_until = time.monotonic() + (options.wait or DEFAULT_WAIT)
        self.next_probe = 0
        self.stop_client = None
        self.jobs = []
        self.queue = select.kqueue()

    def launch(self, command):
        job = Job(command)
        self.jobs.append(job)
        job.observe(self.queue)
        return job

    def execute(self):
        with channel() as (self.key, self.server):
            try:
                self.service = self.launch(self.opt.command)
                note(f"ID {self.key} · PID {self.service.proc.pid} · 限时 {self.opt.ttl} 秒")
                result = self.loop()
            finally:
                self.queue.close()
                shutdown(self.jobs)
        if self.stop_client:
            respond(self.stop_client, {"id": self.key, "stopped": True})
        if isinstance(result, Job):
            return status(result)
        return result

    def details(self):
        service_ports = ports(self.service)
        check_ports = ports(self.check) if self.check else []
        return dict(id=self.key, pid=self.service.proc.pid, project=self.project,
                    check_pid=self.check.proc.pid if self.check else None,
                    service_ports=service_ports, check_ports=check_ports,
                    command=os.path.basename(self.opt.command[0]), started=self.started,
                    remaining=max(0, math.ceil(self.deadline - time.monotonic())),
                    ports=sorted(set(service_ports + check_ports)))

    def handle(self):
        conn, msg = receive(self.server)
        if not conn:
            return False
        if msg == "stop":
            self.stop_client = conn
            return True
        try:
            data = self.reply(msg)
        except (ValueError, RuntimeError, OSError, subprocess.TimeoutExpired) as exc:
            data = {"id": self.key, "error": str(exc)}
        respond(conn, data)
        return False

    def reply(self, msg):
        if msg == "list":
            return self.details()
        if msg.startswith("renew "):
            ttl = int(msg.split(" ", 1)[1])
            if 0 < ttl <= MAX_SECONDS and time.monotonic() < self.deadline:
                self.deadline = time.monotonic() + ttl
                return dict(id=self.key, remaining=ttl)
        raise ValueError("请求无效或已到期")

    def check_ready(self, now):
        if now >= self.ready_until:
            note("端口就绪超时，未启动测试")
            return TIMEOUT
        if now < self.next_probe:
            return None
        self.next_probe = now + READY_POLL
        if self.opt.port not in ports(self.service):
            return None
        wait_events(self.queue, self.jobs, 0)
        if self.service.exited or self.lifetime.reason():
            return None
        if time.monotonic() >= min(self.deadline, self.ready_until):
            return TIMEOUT
        self.ready = True
        note(f"本次服务已监听 TCP {self.opt.port}")
        if self.opt.check:
            self.check = self.launch(self.opt.check)
        return None

    def finished(self):
        # 同一批中收到两个退出事件，不能断言服务在测试结束时可用。
        if self.service.exited:
            if not self.ready or self.check:
                note("服务提前退出，未能完成检查")
                return ERROR
            return self.service
        if self.check and self.check.exited:
            return self.check
        return None

    def loop(self):
        while True:
            reason = self.lifetime.reason()
            if reason:
                return 128 + reason
            if time.monotonic() >= self.deadline:
                note("已超时，正在收回本次启动的进程组")
                return TIMEOUT
            result = self.finished()
            if result is not None:
                return result
            if self.handle():
                return CANCEL
            if not self.ready and self.check_ready(time.monotonic()) == TIMEOUT:
                return TIMEOUT
            until = self.deadline if self.ready else min(self.deadline, self.ready_until)
            wait_events(self.queue, self.jobs, max(0, min(TICK, until - time.monotonic())))

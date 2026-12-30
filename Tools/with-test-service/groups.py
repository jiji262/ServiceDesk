"""仅操作本次 Popen 新建的会话。组长在清场完毕后才 wait，防止 PID 被复用。"""
import os
import select
import signal
import subprocess
import time

TICK = 0.08
GRACE = 2.0
PROBE_TIMEOUT = 1.5
SYSTEM_ENV = {"LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"}


def probe(args):
    return subprocess.run(args, capture_output=True, text=True, env=SYSTEM_ENV,
                          timeout=PROBE_TIMEOUT, errors="replace")


def members(groups):
    result = probe(["/bin/ps", "-A", "-o", "pid=,pgid=,state="])
    if result.returncode or not result.stdout.strip():
        raise RuntimeError("无法核对进程组")
    return {int(pid) for pid, pgid, state in map(str.split, result.stdout.splitlines())
            if int(pgid) in groups and not state.startswith("Z")}


def send(groups, sig):
    for pgid in groups:
        try:
            os.killpg(pgid, sig)
        except (ProcessLookupError, PermissionError):
            # macOS 对已无活进程的组也返回 EPERM，下方以进程表复核。
            pass


def empty(groups):
    deadline = time.monotonic() + GRACE
    while members(groups):
        if time.monotonic() >= deadline:
            return False
        time.sleep(TICK)
    return True


def reap(jobs):
    # 此处是唯一的 wait。之后永不按该 PID 或进程组发信号。
    for job in jobs:
        job.proc.wait(timeout=GRACE)


def shutdown(jobs):
    groups = {job.proc.pid for job in jobs if job.proc.returncode is None}
    if not groups:
        return
    try:
        send(groups, signal.SIGTERM)
        if not empty(groups):
            send(groups, signal.SIGKILL)
            if not empty(groups):
                raise RuntimeError("进程组尚未清空，请检查本次启动记录")
    except Exception:
        send(groups, signal.SIGKILL)
        raise
    finally:
        reap(jobs)


class Job:
    def __init__(self, args):
        self.proc = subprocess.Popen(args, start_new_session=True)
        self.exited = False

    def observe(self, queue):
        # 只接收退出通知，事件到达时保留组长的 PID。
        event = select.kevent(self.proc.pid, filter=select.KQ_FILTER_PROC,
                              flags=select.KQ_EV_ADD | select.KQ_EV_ONESHOT,
                              fflags=select.KQ_NOTE_EXIT)
        try:
            queue.control([event], 0, 0)
        except ProcessLookupError:
            self.exited = True


def wait_events(queue, jobs, timeout=TICK):
    for event in queue.control([], len(jobs), timeout):
        for job in jobs:
            if event.ident == job.proc.pid:
                job.exited = True


def status(job):
    code = job.proc.returncode
    return code if code >= 0 else 128 - code


def ports(job):
    output = probe(["/usr/sbin/lsof", "-nP", "-a", "-g", str(job.proc.pid),
                    "-iTCP", "-sTCP:LISTEN", "-Fpn"])
    if output.returncode == 1 and not output.stderr:
        return []
    if output.returncode:
        raise RuntimeError("无法核对本次服务的 TCP 监听端口")
    return sorted({int(line.rsplit(":", 1)[1]) for line in output.stdout.splitlines()
                   if line.startswith("n") and ":" in line})

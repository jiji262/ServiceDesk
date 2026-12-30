"""仅用于测试。即使启动器失效，也会由系统计时器终止。"""
import json
import os
import signal
import socket
import sys
import time
from pathlib import Path

signal.alarm(18)
mode, target, port = sys.argv[1:]
if mode in {"orphan", "branch", "hard"}:
    pid = os.fork()
    if pid:
        if mode == "orphan":
            while not Path(target).exists():
                time.sleep(0.01)
            os._exit(17)
        signal.pause()
        os._exit(1)
    signal.alarm(18)
if mode == "hard":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
with socket.socket() as sock:
    sock.bind(("127.0.0.1", int(port)))
    sock.listen()
    result = dict(pid=os.getpid(), pgid=os.getpgrp(), port=sock.getsockname()[1])
    tmp = Path(target + ".part")
    tmp.write_text(json.dumps(result))
    tmp.replace(target)
    signal.pause()

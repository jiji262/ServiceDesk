"""本用户的短期控制通道。命令只能经活跃实例的随机 ID 发给监护进程。"""
import json
import os
from pathlib import Path
import re
import secrets
import socket
import stat
from contextlib import contextmanager

from groups import GRACE, PROBE_TIMEOUT

KEY = re.compile("[0-9a-f]{16}")
READ_LIMIT = 128
REPLY_LIMIT = 65536
REQUEST_TIMEOUT = 0.3
STOP_TIMEOUT = 4 * GRACE + 2 * PROBE_TIMEOUT + 2
MAX_SECONDS = 2**31 - 1


def directory():
    root = Path.home() / ".local/state/with-test-service"
    root.mkdir(mode=0o700, exist_ok=True, parents=True)
    info = root.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise RuntimeError("控制目录须由本人所有且仅本人可访问")
    return root


def endpoint(key):
    if not KEY.fullmatch(key):
        raise ValueError("需要完整的运行 ID，不能用 PID 或端口")
    return directory() / (key + ".sock")


def respond(conn, data):
    with conn:
        try:
            conn.sendall(json.dumps(data, ensure_ascii=True).encode() + b"\n")
        except OSError:
            pass


@contextmanager
def channel():
    key = secrets.token_hex(8)
    path = endpoint(key)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        server.bind(str(path))
        try:
            server.listen()
            server.setblocking(False)
            yield key, server
        finally:
            path.unlink(missing_ok=True)


def receive(server):
    try:
        conn, _ = server.accept()
    except BlockingIOError:
        return None, None
    conn.settimeout(REQUEST_TIMEOUT)
    try:
        with conn.makefile("rb") as stream:
            msg = stream.readline(READ_LIMIT)
        if msg.endswith(b"\n"):
            return conn, msg[:-1].decode("ascii")
    except (OSError, UnicodeError):
        pass
    conn.close()
    return None, None


def request(key, msg):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
        sock.settimeout(STOP_TIMEOUT if msg == "stop" else PROBE_TIMEOUT + 2)
        sock.connect(str(endpoint(key)))
        sock.sendall(msg.encode("ascii") + b"\n")
        with sock.makefile("rb") as stream:
            result = json.loads(stream.readline(REPLY_LIMIT))
    if result.get("id") != key or "error" in result:
        raise RuntimeError(result.get("error", "未收到对应实例的确认"))
    return result


def listings():
    for path in sorted(directory().glob("*.sock")):
        if not KEY.fullmatch(path.stem):
            continue
        try:
            yield request(path.stem, "list")
        except (FileNotFoundError, ConnectionRefusedError, ConnectionResetError):
            continue

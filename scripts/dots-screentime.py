from __future__ import annotations

import datetime as dt
import glob
import itertools
import os
import signal
import socket
import sqlite3
import sys
import time
from types import FrameType
from urllib.parse import quote

STATE = os.path.join(
    os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "dots"
)
DB = os.path.join(STATE, "screentime.db")
FLUSH = 30


def db_readonly() -> sqlite3.Connection | None:
    if not os.path.exists(DB):
        return None
    return sqlite3.connect(f"file:{quote(os.path.abspath(DB))}?mode=ro", uri=True)


def db_rw() -> sqlite3.Connection:
    os.umask(0o077)
    os.makedirs(STATE, exist_ok=True)
    con = sqlite3.connect(DB)
    os.chmod(DB, 0o600)
    con.execute(
        "CREATE TABLE IF NOT EXISTS usage (day TEXT NOT NULL, app TEXT NOT NULL,"
        " seconds REAL NOT NULL, PRIMARY KEY (day, app))"
    )
    return con


def _mtime(path: str) -> float:
    try:
        return os.path.getmtime(path)
    except OSError:
        return 0.0


def socket_path() -> str | None:
    run = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    if sig:
        p = os.path.join(run, "hypr", sig, ".socket2.sock")
        if os.path.exists(p):
            return p
    found = sorted(
        glob.glob(os.path.join(run, "hypr", "*", ".socket2.sock")), key=_mtime
    )
    return found[-1] if found else None


def _is_lock_cmdline(args: list[bytes]) -> bool:
    if not args or not args[0].endswith(b"quickshell"):
        return False
    # unified lock screen: `quickshell -p .../Lock.qml`
    for a, b in itertools.pairwise(args):
        if a in (b"-p", b"--path") and b.endswith(b"/Lock.qml"):
            return True
    return False


def locked() -> bool:
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                args = f.read().split(b"\0")
        except OSError:
            continue
        if _is_lock_cmdline(args):
            return True
    return False


class Tracker:
    def __init__(self, con: sqlite3.Connection) -> None:
        self.con = con
        self.app: str | None = None
        self.since = time.monotonic()

    def flush(self) -> None:
        now = time.monotonic()
        spent = now - self.since
        self.since = now
        if not self.app or spent <= 0 or locked():
            return
        day = dt.date.today().isoformat()
        self.con.execute(
            "INSERT INTO usage (day, app, seconds) VALUES (?, ?, ?)"
            " ON CONFLICT(day, app) DO UPDATE SET seconds = seconds + excluded.seconds",
            (day, self.app, spent),
        )
        self.con.commit()

    def focus(self, app: str | None) -> None:
        self.flush()
        self.app = app or None


def _consume_events(buf: bytes, tracker: Tracker) -> bytes:
    while b"\n" in buf:
        line, buf = buf.split(b"\n", 1)
        event, _, data = line.decode(errors="replace").partition(">>")
        if event == "activewindow":
            tracker.focus(data.split(",", 1)[0])
    return buf


def _serve_socket(path: str, tracker: Tracker) -> None:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        s.connect(path)
        s.settimeout(FLUSH)
        buf = b""
        tracker.since = time.monotonic()
        while True:
            try:
                chunk = s.recv(4096)
            except TimeoutError:
                tracker.flush()
                continue
            if not chunk:
                break
            if time.monotonic() - tracker.since >= FLUSH:
                tracker.flush()
            buf = _consume_events(buf + chunk, tracker)
    except OSError:
        pass
    finally:
        tracker.focus(None)
        s.close()


def daemon() -> None:
    tracker = Tracker(db_rw())

    def _stop(_sig: int, _frame: FrameType | None) -> None:
        tracker.focus(None)
        sys.exit(0)

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)
    while True:
        path = socket_path()
        if not path:
            time.sleep(5)
            continue
        _serve_socket(path, tracker)
        time.sleep(2)


def fmt(sec: float) -> str:
    whole = int(sec)
    h, m = divmod(whole // 60, 60)
    return f"{h}h{m:02d}m" if h else f"{m}m"


def _parse_range(arg: str) -> tuple[dt.date, dt.date]:
    today = dt.date.today()
    presets: dict[str, tuple[dt.date, dt.date]] = {
        "": (today, today),
        "today": (today, today),
        "yesterday": (today - dt.timedelta(days=1), today - dt.timedelta(days=1)),
        "week": (today - dt.timedelta(days=6), today),
        "month": (today - dt.timedelta(days=29), today),
    }
    if arg in presets:
        return presets[arg]
    try:
        day = dt.date.fromisoformat(arg)
    except ValueError:
        sys.exit(
            "usage: dots-screentime [today|yesterday|week|month|YYYY-MM-DD|daemon]"
        )
    return day, day


def report(arg: str) -> None:
    start, end = _parse_range(arg)
    con = db_readonly()
    rows: list[tuple[str, float]] = (
        con.execute(
            "SELECT app, SUM(seconds) FROM usage WHERE day BETWEEN ? AND ? GROUP BY app ORDER BY 2 DESC",
            (start.isoformat(), end.isoformat()),
        ).fetchall()
        if con is not None
        else []
    )
    total = sum(r[1] for r in rows)
    span = (
        start.isoformat()
        if start == end
        else f"{start.isoformat()} → {end.isoformat()}"
    )
    print(f"\033[1m{span}  total {fmt(total)}\033[0m")
    if not rows:
        return
    top = rows[0][1]
    for app, sec in rows[:20]:
        n = int(30 * sec / top) if top else 0
        print(f"{app[:28]:<28} {fmt(sec):>7}  {'█' * n}")


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else ""
    if arg == "daemon":
        daemon()
    else:
        report(arg)

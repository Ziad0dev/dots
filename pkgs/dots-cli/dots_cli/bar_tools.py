"""Backends for the QuickShell Rise bar's world clock, reminders, disk, and remote tools."""

from __future__ import annotations

import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from types import FrameType
from typing import IO, Literal, assert_never
from zoneinfo import ZoneInfo

from .common import CliError, CmdResult, parse_json, run_cmd, xdg_cache_home

USAGE = "usage: dots-bar-tools tz|remind|disk|remote \u2026"
ZONE_RE = re.compile(r"^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$")
UNIT_RE = re.compile(r"^dots-reminder-[0-9]+$")
HEX_ESC_RE = re.compile(r"\\x([0-9a-fA-F]{2})")
DD_PROG_RE = re.compile(r"^([0-9]+) bytes.*copied, ([0-9.]+) s")
DD_ERR_RE = re.compile(r"(Invalid argument|error|No space)")
BENCH_FSTYPES = "ext4,btrfs,xfs,f2fs,exfat,vfat,ntfs3,ntfs,bcachefs,zfs"
SKIP_PREFIXES = ("/boot/", "/nix/", "/var/", "/persist")
SKIP_EXACT = frozenset({"/", "/boot", "/nix"})
GIB = 1024 * 1024 * 1024
CHUNK_MIB = 64 * 1024 * 1024


@dataclass(frozen=True, slots=True)
class TzCmd:
    zones: tuple[str, ...]
    kind: Literal["tz"] = "tz"


@dataclass(frozen=True, slots=True)
class RemindCmd:
    args: tuple[str, ...]
    kind: Literal["remind"] = "remind"


@dataclass(frozen=True, slots=True)
class DiskCmd:
    args: tuple[str, ...]
    kind: Literal["disk"] = "disk"


@dataclass(frozen=True, slots=True)
class SimpleBarCmd:
    action: Literal["remote", "help"]
    kind: Literal["simple"] = "simple"


type BarCmd = TzCmd | RemindCmd | DiskCmd | SimpleBarCmd


def _try_run(cmd: list[str]) -> CmdResult | None:
    try:
        return run_cmd(cmd, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None


def _zone_offset(zone_dir: Path, zone: str) -> str | None:
    path = zone_dir / zone
    if not ZONE_RE.match(zone) or not path.is_file():
        return None
    try:
        with path.open("rb") as fh:
            tz = ZoneInfo.from_file(fh, key=zone)
        offset = datetime.now(tz).strftime("%z")
    except (OSError, ValueError):
        return None
    return offset or None


def _cmd_tz(zones: tuple[str, ...]) -> int:
    zone_dir = Path(os.environ.get("TZDIR") or "/etc/zoneinfo")
    for zone in zones:
        off = _zone_offset(zone_dir, zone)
        print(f"{zone} {off}" if off else f"{zone} invalid")
    return 0


def _remind_add(args: tuple[str, ...]) -> int:
    sec_raw = args[0] if args else ""
    if not sec_raw.isdigit() or not (1 <= int(sec_raw) <= 2_592_000):
        print("error: seconds", file=sys.stderr)
        return 2
    text = (args[1] if len(args) > 1 else "") or "Reminder"
    run_cmd([
        "systemd-run", "--user", "--quiet", "--collect", "--expand-environment=no",
        f"--unit=dots-reminder-{time.time_ns()}", f"--description={text}",
        f"--on-active={int(sec_raw)}s", "--timer-property=AccuracySec=1s",
        "--timer-property=RemainAfterElapse=no",
        "--", "notify-send", "-a", "Reminder", "-u", "critical", "-i", "alarm-symbolic",
        "--", "Reminder", text,
    ])
    return 0


def _remind_list() -> int:
    res = _try_run(["systemctl", "--user", "list-timers", "--all", "--output=json", "--", "dots-reminder-*"])
    raw = parse_json(res.stdout) if (res and res.code == 0 and res.stdout.strip()) else []
    items = raw if isinstance(raw, list) else []
    rows: list[tuple[int, str, str]] = []
    for entry in items:
        if not isinstance(entry, dict):
            continue
        unit, nxt = entry.get("unit"), entry.get("next")
        if not isinstance(unit, str) or not unit or not isinstance(nxt, int) or nxt <= 0:
            continue
        base = unit.removesuffix(".timer")
        desc_res = _try_run(["systemctl", "--user", "show", "-p", "Description", "--value", "--", f"{base}.service"])
        desc = desc_res.stdout.rstrip("\r\n") if (desc_res and desc_res.code == 0) else ""
        rows.append((nxt // 1_000_000, base, desc))
    rows.sort(key=lambda r: r[0])
    payload = [{"unit": u, "next": n, "text": d} for n, u, d in rows]
    print(json.dumps(payload, separators=(",", ":")))
    return 0


def _remind_cancel(unit: str) -> int:
    if not UNIT_RE.match(unit):
        print("error: unit", file=sys.stderr)
        return 2
    _try_run(["systemctl", "--user", "stop", "--", f"{unit}.timer", f"{unit}.service"])
    return 0


def _cmd_remind(args: tuple[str, ...]) -> int:
    sub = args[0] if args else ""
    if sub == "add":
        return _remind_add(args[1:])
    if sub == "list":
        return _remind_list()
    if sub == "cancel":
        return _remind_cancel(args[1] if len(args) > 1 else "")
    print("usage: dots-bar-tools remind add|list|cancel", file=sys.stderr)
    return 2


def _disk_targets() -> int:
    targets: list[dict[str, str]] = [{"dir": str(xdg_cache_home()), "label": "Home"}]
    res = _try_run(["findmnt", "-rn", "-o", "TARGET,FSTYPE", "-t", BENCH_FSTYPES])
    lines = res.stdout.splitlines() if (res and res.code == 0) else []
    for line in lines:
        parts = line.split(None, 1)
        if len(parts) != 2:
            continue
        target = HEX_ESC_RE.sub(lambda m: chr(int(m.group(1), 16)), parts[0])
        if target in SKIP_EXACT or target.startswith(SKIP_PREFIXES):
            continue
        if os.access(target, os.W_OK):
            targets.append({"dir": target, "label": f"{target} ({parts[1].strip()})"})
    print(json.dumps(targets, separators=(",", ":")))
    return 0


def _feed_stdin(pipe: IO[bytes], chunk: bytes, count: int) -> None:
    try:
        for _ in range(count):
            pipe.write(chunk)
    except OSError:
        pass
    finally:
        pipe.close()


def _stream_dd(cmd: list[str], phase: str, feed: bytes | None = None) -> None:
    env = {**os.environ, "LC_ALL": "C"}
    stdin_cfg = subprocess.PIPE if feed is not None else subprocess.DEVNULL
    proc = subprocess.Popen(
        cmd, stdin=stdin_cfg, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, env=env,
    )
    if feed is not None and proc.stdin is not None:
        threading.Thread(
            target=_feed_stdin, args=(proc.stdin, feed, GIB // CHUNK_MIB), daemon=True,
        ).start()
    raw_err = proc.stderr
    buf = ""
    while raw_err is not None:
        ch = raw_err.read(1)
        if not ch:
            break
        if ch in (b"\r", b"\n"):
            _emit_dd_line(phase, buf.strip())
            buf = ""
        else:
            buf += ch.decode("utf-8", errors="replace")
    if buf.strip():
        _emit_dd_line(phase, buf.strip())
    proc.wait()


def _emit_dd_line(phase: str, line: str) -> None:
    if not line:
        return
    if match := DD_PROG_RE.match(line):
        copied, secs = int(match.group(1)), float(match.group(2))
        if secs > 0:
            print(f"{phase} {copied / secs / 1e6:.0f} {copied}", flush=True)
    elif DD_ERR_RE.search(line):
        print(f"error {line}", flush=True)


def _on_abort_signal(_signum: int, _frame: FrameType | None) -> None:
    raise SystemExit(130)


def _disk_run(target_dir: str) -> int:
    if not target_dir or not Path(target_dir).is_dir() or not os.access(target_dir, os.W_OK):
        print("error not a writable directory", flush=True)
        return 0
    st = os.statvfs(target_dir)
    if (st.f_bavail * st.f_frsize) <= (GIB * 2):
        print("error needs 2 GiB free", flush=True)
        return 0
    try:
        fd, tmp_str = tempfile.mkstemp(dir=target_dir, prefix=".dots-disk-speed.")
        os.close(fd)
    except OSError:
        print("error cannot create a test file", flush=True)
        return 0
    tmp_path = Path(tmp_str)
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, _on_abort_signal)
    try:
        probe = _try_run(["dd", "if=/dev/zero", f"of={tmp_path}", "bs=1M", "count=1", "oflag=direct", "status=none"])
        direct = probe is not None and probe.code == 0
        wflag = "oflag=direct" if direct else "conv=fdatasync"
        rflags = ["iflag=direct"] if direct else []
        note = "" if direct else " (no direct I/O: read may hit the cache)"
        _stream_dd(
            ["dd", f"of={tmp_path}", "bs=4M", "iflag=fullblock", wflag, "status=progress"],
            "write",
            feed=os.urandom(CHUNK_MIB),
        )
        _stream_dd(["dd", f"if={tmp_path}", "of=/dev/null", "bs=4M", *rflags, "status=progress"], "read")
        print(f"done{note}", flush=True)
    finally:
        tmp_path.unlink(missing_ok=True)
    return 0


def _cmd_disk(args: tuple[str, ...]) -> int:
    sub = args[0] if args else ""
    if sub == "targets":
        return _disk_targets()
    if sub == "run":
        return _disk_run(args[1] if len(args) > 1 else "")
    print("usage: dots-bar-tools disk targets|run <dir>", file=sys.stderr)
    return 2


def _cmd_remote() -> int:
    listed = _try_run(["loginctl", "list-sessions", "--no-legend"])
    lines = listed.stdout.splitlines() if (listed and listed.code == 0) else []
    for line in lines:
        cols = line.split()
        if not cols:
            continue
        shown = _try_run(["loginctl", "show-session", "-p", "Remote", "-p", "RemoteHost", "-p", "Name", "-p", "Service", "--", cols[0]])
        if shown is None or shown.code != 0:
            continue
        props = dict(ln.split("=", 1) for ln in shown.stdout.splitlines() if "=" in ln)
        if props.get("Remote") == "yes":
            user = props.get("Name") or "?"
            host = props.get("RemoteHost") or "-"
            svc = props.get("Service") or "?"
            print(f"{user} {host} {svc}")
    return 0


def _parse_cmd(argv: list[str]) -> BarCmd | None:
    if not argv:
        return None
    sub, rest = argv[0], tuple(argv[1:])
    table: dict[str, BarCmd] = {
        "-h": SimpleBarCmd("help"),
        "--help": SimpleBarCmd("help"),
        "tz": TzCmd(rest),
        "remind": RemindCmd(rest),
        "disk": DiskCmd(rest),
        "remote": SimpleBarCmd("remote"),
    }
    return table.get(sub)


def _run_simple_bar(act: Literal["help", "remote"]) -> int:
    if act == "help":
        print(USAGE)
        return 0
    return _cmd_remote()


def _dispatch_bar(cmd: BarCmd) -> int:
    match cmd:
        case SimpleBarCmd(action=act):
            rc = _run_simple_bar(act)
        case TzCmd(zones=zones):
            rc = _cmd_tz(zones)
        case RemindCmd(args=args):
            rc = _cmd_remind(args)
        case DiskCmd(args=args):
            rc = _cmd_disk(args)
        case _ as unreachable:
            assert_never(unreachable)
    return rc


def run_bar_tools(argv: list[str]) -> int:
    """Entrypoint for dots-bar-tools."""
    cmd = _parse_cmd(argv)
    if cmd is None:
        print(USAGE, file=sys.stderr)
        return 2
    try:
        return _dispatch_bar(cmd)
    except CliError as err:
        if err.message:
            print(f"dots-bar-tools: {err.message}", file=sys.stderr)
        return err.code

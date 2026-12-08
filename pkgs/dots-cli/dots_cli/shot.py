"""Wayland screenshot helper with clipboard + notification actions (port of scripts/dots-shot.sh)."""

from __future__ import annotations

from datetime import datetime
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import JsonValue, parse_json, run_cmd, which

USAGE = "usage: dots-shot region|screen|window|import FILE"
IMPORT_NAME_RE = re.compile(r"^rise-shot-[0-9]+-[0-9]+\.png$")


@dataclass(frozen=True, slots=True)
class RegionShot:
    kind: Literal["region"] = "region"


@dataclass(frozen=True, slots=True)
class ScreenShot:
    kind: Literal["screen"] = "screen"


@dataclass(frozen=True, slots=True)
class WindowShot:
    kind: Literal["window"] = "window"


@dataclass(frozen=True, slots=True)
class ImportShot:
    src: str
    kind: Literal["import"] = "import"


@dataclass(frozen=True, slots=True)
class HelpShot:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class InvalidShot:
    kind: Literal["invalid"] = "invalid"


type ShotCommand = RegionShot | ScreenShot | WindowShot | ImportShot | HelpShot | InvalidShot


def _parse_shot(argv: list[str]) -> ShotCommand:
    mode = argv[0] if argv else "region"
    if mode in ("-h", "--help"):
        return HelpShot()
    if mode == "import":
        return ImportShot(src=argv[1] if len(argv) > 1 else "")
    simple: dict[str, ShotCommand] = {
        "region": RegionShot(),
        "screen": ScreenShot(),
        "window": WindowShot(),
    }
    return simple.get(mode, InvalidShot())


def _resolve_pictures_dir() -> Path:
    raw = os.environ.get("DOTS_SCREENSHOT_DIR") or os.environ.get("XDG_PICTURES_DIR") or ""
    if not raw and which("xdg-user-dir") is not None:
        res = run_cmd(["xdg-user-dir", "PICTURES"], check=False)
        raw = res.stdout.strip() if res.code == 0 else ""
    home = str(Path.home())
    target = (Path.home() / "Pictures") if (not raw or raw == home) else Path(raw)
    target.mkdir(parents=True, exist_ok=True)
    return target


def _next_shot_path(directory: Path) -> Path:
    stamp = datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    base = directory / stamp
    candidate = Path(f"{base}.png")
    seq = 2
    while os.path.lexists(candidate):
        candidate = Path(f"{base}-{seq}.png")
        seq += 1
    return candidate


def _try_rise_areapicker() -> bool:
    if which("qs") is None:
        return False
    res = run_cmd(["qs", "-c", "rise", "ipc", "call", "areapicker", "open"], check=False)
    return res.code == 0 and any(ln.strip() == "true" for ln in res.stdout.splitlines())


def _stop_freeze(proc: subprocess.Popen[bytes] | None) -> None:
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=0.5)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def _capture_region(dest: Path) -> int | None:
    if _try_rise_areapicker():
        return 0
    freeze: subprocess.Popen[bytes] | None = None
    if which("hyprpicker") is not None:
        freeze = subprocess.Popen(
            ["hyprpicker", "-r", "-z"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    try:
        time.sleep(0.1)
        slurp = run_cmd(["slurp", "-d"], check=False)
    finally:
        _stop_freeze(freeze)
    geom = slurp.stdout.strip() if slurp.code == 0 else ""
    if not geom:
        return 0
    run_cmd(["grim", "-g", geom, str(dest)], check=True)
    return None


def _focused_monitor_name(raw_json: str) -> str:
    try:
        parsed: JsonValue = parse_json(raw_json)
    except json.JSONDecodeError:
        return ""
    if not isinstance(parsed, list):
        return ""
    for item in parsed:
        if isinstance(item, dict) and item.get("focused") is True:
            name = item.get("name")
            if isinstance(name, str) and name:
                return name
    return ""


def _capture_screen(dest: Path) -> int | None:
    res = run_cmd(["hyprctl", "monitors", "-j"], check=True)
    output = _focused_monitor_name(res.stdout)
    if not output:
        return 1
    run_cmd(["grim", "-o", output, str(dest)], check=True)
    return None


def _int_pair(val: JsonValue) -> tuple[int, int] | None:
    if isinstance(val, list) and len(val) >= 2 and isinstance(val[0], int) and isinstance(val[1], int):
        return val[0], val[1]
    return None


def _active_window_geom(raw_json: str) -> str:
    try:
        parsed: JsonValue = parse_json(raw_json)
    except json.JSONDecodeError:
        return ""
    if not isinstance(parsed, dict):
        return ""
    at = _int_pair(parsed.get("at"))
    size = _int_pair(parsed.get("size"))
    return f"{at[0]},{at[1]} {size[0]}x{size[1]}" if (at and size) else ""


def _capture_window(dest: Path) -> int | None:
    res = run_cmd(["hyprctl", "activewindow", "-j"], check=True)
    geom = _active_window_geom(res.stdout)
    if not geom:
        return 0
    run_cmd(["grim", "-g", geom, str(dest)], check=True)
    return None


def _import_picker_file(src: str, dest: Path) -> int | None:
    runtime = (os.environ.get("XDG_RUNTIME_DIR") or "/tmp").rstrip("/") or "/"
    src_dir = os.path.dirname(src)
    src_name = os.path.basename(src)
    if src.endswith("/") or src_dir != runtime or not IMPORT_NAME_RE.fullmatch(src_name):
        print("dots-shot: import takes the area picker's file", file=sys.stderr)
        return 2
    try:
        st = os.lstat(src)
    except OSError:
        return 2
    if not stat.S_ISREG(st.st_mode):
        return 2
    shutil.move(src, str(dest))
    return None


def _copy_png_to_clipboard(path: Path) -> None:
    with path.open("rb") as fh:
        proc = subprocess.run(["wl-copy", "--type", "image/png"], stdin=fh, check=False)
    if proc.returncode != 0:
        raise OSError(f"wl-copy exited with {proc.returncode}")


def _notify_worker(shot_file: Path, body: str) -> None:
    cmd = [
        "notify-send",
        "-a",
        "Screenshot",
        "-i",
        str(shot_file),
        "-A",
        "default=Open",
        "-A",
        "edit=Edit",
        "Screenshot saved",
        body,
    ]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False)
    if proc.returncode != 0:
        return
    action = proc.stdout.strip()
    if action == "default":
        subprocess.run(["xdg-open", str(shot_file)], check=False)
    elif action == "edit":
        satty_cmd = [
            "satty",
            "--filename",
            str(shot_file),
            "--output-filename",
            str(shot_file),
            "--copy-command",
            "wl-copy",
        ]
        subprocess.run(satty_cmd, check=False)


def _daemonize_notify(shot_file: Path, body: str) -> None:
    os.setsid()
    if os.fork() != 0:
        os._exit(0)
    devnull = os.open(os.devnull, os.O_RDWR)
    for target_fd in (0, 1, 2):
        os.dup2(devnull, target_fd)
    if devnull > 2:
        os.close(devnull)
    try:
        _notify_worker(shot_file, body)
    except (OSError, subprocess.SubprocessError):
        pass
    finally:
        os._exit(0)


def _spawn_notify_watcher(shot_file: Path) -> None:
    if which("notify-send") is None:
        return
    home = str(Path.home())
    raw = str(shot_file)
    shown = f"~{raw[len(home):]}" if raw.startswith(home) else raw
    body = f"{shown} · copied to clipboard"
    pid = os.fork()
    if pid != 0:
        os.waitpid(pid, 0)
        return
    _daemonize_notify(shot_file, body)


def _capture_shot(cmd: RegionShot | ScreenShot | WindowShot | ImportShot, dest: Path) -> int | None:
    match cmd:
        case RegionShot():
            return _capture_region(dest)
        case ScreenShot():
            return _capture_screen(dest)
        case WindowShot():
            return _capture_window(dest)
        case ImportShot(src=src):
            return _import_picker_file(src, dest)
        case _ as unreachable:
            assert_never(unreachable)


def run_shot(argv: list[str]) -> int:
    cmd = _parse_shot(argv)
    if isinstance(cmd, HelpShot):
        print(USAGE)
        return 0
    if isinstance(cmd, InvalidShot):
        print(USAGE, file=sys.stderr)
        return 2
    dest = _next_shot_path(_resolve_pictures_dir())
    early = _capture_shot(cmd, dest)
    if early is not None:
        return early
    _copy_png_to_clipboard(dest)
    _spawn_notify_watcher(dest)
    return 0

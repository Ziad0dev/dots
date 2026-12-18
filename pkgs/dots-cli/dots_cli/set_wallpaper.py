"""Live wallpaper setter and greeter blur worker (ports scripts/dots-set-wallpaper.sh)."""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import sys
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, TextIO, assert_never

from .common import (
    atomic_symlink,
    atomic_write_text,
    parse_json,
    run_cmd,
    spawn_detached,
    which,
    xdg_state_home,
)

SET_WP_USAGE = "usage: dots-set-wallpaper <image-or-video>"


@dataclass(frozen=True, slots=True)
class SetWpHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class SetWpBlurWorkerCmd:
    image: Path
    kind: Literal["blur"] = "blur"


@dataclass(frozen=True, slots=True)
class SetWpApplyCmd:
    raw_path: str
    kind: Literal["apply"] = "apply"


type SetWallpaperCmd = SetWpHelpCmd | SetWpBlurWorkerCmd | SetWpApplyCmd


def parse_set_wallpaper_cmd(argv: list[str]) -> SetWallpaperCmd:
    if argv and argv[0] in ("-h", "--help"):
        return SetWpHelpCmd()
    if len(argv) == 2 and argv[0] == "--greeter-blur":
        return SetWpBlurWorkerCmd(image=Path(argv[1]))
    return SetWpApplyCmd(raw_path=argv[0] if argv else "")


def _display_wallpaper(img: Path) -> None:
    if which("qs") is not None:
        res = run_cmd(["qs", "-c", "rise", "ipc", "call", "wallpaper", "display", str(img)], check=False)
        if any(line.strip() == "true" for line in res.stdout.splitlines()):
            return
    run_cmd([
        "awww", "img", str(img),
        "--transition-type", "random", "--transition-fps", "60", "--transition-duration", "1",
    ])


def _resolve_wallpaper_still(img: Path) -> Path:
    shell_dir = Path(os.environ.get("DOTS_SHELL_PATH") or (Path.home() / ".config" / "quickshell" / "rise"))
    helper = shell_dir / "ext" / "scripts" / "wallpaper-still"
    if not (helper.is_file() and os.access(helper, os.X_OK)):
        return img
    res = run_cmd([str(helper), str(img)], check=False)
    lines = res.stdout.strip().splitlines()
    return Path(lines[0]) if (res.code == 0 and lines and Path(lines[0]).is_file()) else img


def _acquire_greeter_lock(lockfile: Path, timeout_sec: float) -> TextIO | None:
    lockfile.parent.mkdir(parents=True, exist_ok=True)
    fh = lockfile.open("a+", encoding="utf-8")
    deadline = time.monotonic() + timeout_sec
    while True:
        try:
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            return fh
        except BlockingIOError:
            if time.monotonic() >= deadline:
                fh.close()
                return None
            time.sleep(0.05)


def _update_greeter_json(greeter_json: Path) -> None:
    if not greeter_json.is_file():
        return
    try:
        loaded = parse_json(greeter_json.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return
    if isinstance(loaded, dict):
        loaded["wallpaper"] = "file:///var/lib/dots-theme/wallpaper.jpg"
        atomic_write_text(greeter_json, json.dumps(loaded, separators=(",", ":")) + "\n", mode=0o644)


def _greeter_blur_worker(img: Path) -> None:
    greeter = Path("/var/lib/dots-theme")
    if not os.access(greeter, os.W_OK) or which("magick") is None:
        return
    lock_fh = _acquire_greeter_lock(xdg_state_home() / "dots" / "greeter.lock", 30.0)
    if lock_fh is None:
        return
    fd, wtmp = tempfile.mkstemp(dir=greeter, prefix=".wallpaper.")
    os.close(fd)
    try:
        still = _resolve_wallpaper_still(img)
        res = run_cmd([
            "magick", f"{still}[0]", "-resize", "2560x", "-blur", "0x18",
            "-modulate", "45", "-quality", "90", f"jpg:{wtmp}",
        ], check=False)
        if res.code == 0:
            os.chmod(wtmp, 0o644)
            os.replace(wtmp, greeter / "wallpaper.jpg")
            _update_greeter_json(greeter / "greeter.json")
    finally:
        with contextlib.suppress(OSError):
            os.unlink(wtmp)
        lock_fh.close()


def _apply_set_wallpaper(raw_path: str) -> int:
    if not raw_path or not Path(raw_path).is_file():
        return 1
    img = Path(raw_path).resolve()
    _display_wallpaper(img)
    atomic_symlink(img, xdg_state_home() / "dots" / "theme" / "wallpaper")
    if os.access("/var/lib/dots-theme", os.W_OK):
        pkg_parent = Path(__file__).resolve().parent.parent
        spawn_detached(
            [sys.executable, "-m", "dots_cli.set_wallpaper", "--greeter-blur", str(img)],
            cwd=pkg_parent,
        )
    return 0


def run_set_wallpaper(argv: list[str]) -> int:
    cmd = parse_set_wallpaper_cmd(argv)
    match cmd:
        case SetWpHelpCmd():
            print(SET_WP_USAGE)
            return 0
        case SetWpBlurWorkerCmd(image=image):
            _greeter_blur_worker(image)
            return 0
        case SetWpApplyCmd(raw_path=raw_path):
            return _apply_set_wallpaper(raw_path)
        case _ as unreachable:
            assert_never(unreachable)


if __name__ == "__main__":
    sys.exit(run_set_wallpaper(sys.argv[1:]))

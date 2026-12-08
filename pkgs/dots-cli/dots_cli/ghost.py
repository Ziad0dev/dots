"""Koenigsegg Ghost Mode and 7-slide showcase gallery for Quickshell (rise)."""

from __future__ import annotations

import sys
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Literal, assert_never

from .common import CliError, atomic_write_text, die, run_cmd, xdg_state_home
from .ghost_bento import arrange_bento, focused_monitor, try_run

USAGE = "usage: dots-ghost {on | off | layout [workspace] | shoot [out_dir]}"


@dataclass(frozen=True, slots=True)
class SlideSpec:
    before: tuple[tuple[str, ...], ...]
    filename: str
    delay: float
    after: tuple[tuple[str, ...], ...] = ()


@dataclass(frozen=True, slots=True)
class GhostOnCmd:
    kind: Literal["on"] = "on"


@dataclass(frozen=True, slots=True)
class GhostOffCmd:
    kind: Literal["off"] = "off"


@dataclass(frozen=True, slots=True)
class GhostLayoutCmd:
    workspace: str
    kind: Literal["layout"] = "layout"


@dataclass(frozen=True, slots=True)
class GhostShootCmd:
    out_dir: str
    kind: Literal["shoot"] = "shoot"


@dataclass(frozen=True, slots=True)
class GhostHelpCmd:
    exit_code: int
    kind: Literal["help"] = "help"


type GhostCmd = GhostOnCmd | GhostOffCmd | GhostLayoutCmd | GhostShootCmd | GhostHelpCmd

GHOST_ON_CALLS: tuple[tuple[str, ...], ...] = (
    ("cavaWidget", "toggle"),
    ("dashboard", "toggle"),
    ("ai", "toggle"),
    ("utilities", "toggle"),
    ("gamebar", "toggle"),
    ("popout", "open", "media"),
)
GHOST_OFF_ALWAYS: tuple[tuple[str, ...], ...] = (
    ("popout", "close"),
    ("settings", "toggle"),
    ("expose", "hide"),
    ("screensaver", "stop"),
)
GHOST_OFF_ACTIVE: tuple[tuple[str, ...], ...] = (
    ("gamebar", "toggle"),
    ("utilities", "toggle"),
    ("ai", "toggle"),
    ("dashboard", "toggle"),
    ("cavaWidget", "toggle"),
)
SLIDES: tuple[SlideSpec, ...] = (
    SlideSpec(
        before=(("cavaWidget", "toggle"),),
        filename="01-hero.png",
        delay=1.0,
    ),
    SlideSpec(
        before=(
            ("dashboard", "toggle"),
            ("ai", "toggle"),
            ("utilities", "toggle"),
            ("gamebar", "toggle"),
            ("popout", "open", "media"),
        ),
        filename="02-ghost-mode.png",
        delay=1.2,
        after=(
            ("popout", "close"),
            ("utilities", "toggle"),
            ("ai", "toggle"),
            ("cavaWidget", "toggle"),
        ),
    ),
    SlideSpec(
        before=(("popout", "open", "calendar"),),
        filename="03-command-center.png",
        delay=1.0,
        after=(("popout", "close"), ("gamebar", "toggle"), ("dashboard", "toggle")),
    ),
    SlideSpec(
        before=(("picker", "theme"),),
        filename="04-theme-picker.png",
        delay=1.1,
        after=(("picker", "theme"),),
    ),
    SlideSpec(
        before=(("ai", "toggle"), ("settings", "toggle")),
        filename="05-ai-settings.png",
        delay=1.1,
        after=(("settings", "toggle"), ("ai", "toggle")),
    ),
    SlideSpec(
        before=(("expose", "open"),),
        filename="06-expose.png",
        delay=1.0,
        after=(("expose", "hide"),),
    ),
    SlideSpec(
        before=(("screensaver", "start"),),
        filename="07-screensaver.png",
        delay=1.5,
        after=(("screensaver", "stop"),),
    ),
)


def _state_file() -> Path:
    return xdg_state_home() / "dots" / "ghost-mode.state"


def _qs_batch(calls: tuple[tuple[str, ...], ...]) -> None:
    for call in calls:
        try_run(["qs", "-c", "rise", "ipc", "call", *call])


def _ghost_on() -> int:
    sf = _state_file()
    if sf.is_file():
        print('dots-ghost: already active (run "dots-ghost off" first)', file=sys.stderr)
        return 0
    atomic_write_text(sf, "")
    _qs_batch(GHOST_ON_CALLS)
    atomic_write_text(sf, "active\n")
    print("dots-ghost: ghost mode ON")
    return 0


def _ghost_off(*, quiet: bool = False) -> int:
    sf = _state_file()
    _qs_batch(GHOST_OFF_ALWAYS)
    if sf.is_file():
        _qs_batch(GHOST_OFF_ACTIVE)
        sf.unlink(missing_ok=True)
    if not quiet:
        print("dots-ghost: ghost mode OFF")
    return 0


def _shoot_gallery(out_arg: str) -> int:
    stamp = datetime.now().strftime("%Y-%m-%d_%H-%M")
    out_dir = Path(out_arg) if out_arg else (Path.home() / "Pictures" / f"showcase-{stamp}")
    out_dir.mkdir(parents=True, exist_ok=True)
    mon = focused_monitor()
    if not mon:
        die("could not detect focused monitor", code=1)
    print(f"dots-ghost: capturing 7-slide autoshow on {mon} -> {out_dir}")
    try:
        for slide in SLIDES:
            _qs_batch(slide.before)
            time.sleep(slide.delay)
            dest = out_dir / slide.filename
            run_cmd(["grim", "-o", mon, "--", str(dest)])
            print(f"  captured {dest}")
            _qs_batch(slide.after)
    except BaseException:
        _ghost_off(quiet=True)
        raise
    print(f"dots-ghost: done \u2014 7 slides saved in {out_dir}")
    return 0


def _parse_cmd(argv: list[str]) -> GhostCmd:
    sub = argv[0] if argv else ""
    arg = argv[1] if len(argv) > 1 else ""
    table: dict[str, GhostCmd] = {
        "-h": GhostHelpCmd(exit_code=0),
        "--help": GhostHelpCmd(exit_code=0),
        "on": GhostOnCmd(),
        "off": GhostOffCmd(),
        "layout": GhostLayoutCmd(workspace=arg),
        "shoot": GhostShootCmd(out_dir=arg),
    }
    return table.get(sub, GhostHelpCmd(exit_code=2))


def _dispatch_ghost(cmd: GhostCmd) -> int:
    match cmd:
        case GhostOnCmd():
            rc = _ghost_on()
        case GhostOffCmd():
            rc = _ghost_off()
        case GhostLayoutCmd(workspace=ws):
            rc = arrange_bento(ws)
        case GhostShootCmd(out_dir=dest):
            rc = _shoot_gallery(dest)
        case GhostHelpCmd(exit_code=code):
            print(USAGE, file=sys.stdout if code == 0 else sys.stderr)
            rc = code
        case _ as unreachable:
            assert_never(unreachable)
    return rc


def run_ghost(argv: list[str]) -> int:
    """Entrypoint for dots-ghost."""
    try:
        return _dispatch_ghost(_parse_cmd(argv))
    except CliError as err:
        if err.message:
            print(f"dots-ghost: {err.message}", file=sys.stderr)
        return err.code

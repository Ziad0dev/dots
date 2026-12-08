"""Per-workspace tiling, scrolling, and floating layouts (dots-layout)."""

from __future__ import annotations

import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    CmdResult,
    JsonValue,
    atomic_write_text,
    die,
    parse_json,
    run_cmd,
    which,
    xdg_state_home,
)

USAGE = "usage: dots-layout {current [WS]|next|back|set MODE [WS]|default [MODE]}"
WS_RE = re.compile(r"^[1-9][0-9]{0,8}$")

type LayoutMode = Literal["dwindle", "scrolling", "floating"]

MODE_ALIASES: dict[str, LayoutMode] = {
    "tiling": "dwindle",
    "dwindle": "dwindle",
    "scrolling": "scrolling",
    "floating": "floating",
}
MODE_LABELS: dict[LayoutMode, str] = {
    "dwindle": "Tiling",
    "scrolling": "Scrolling",
    "floating": "Floating",
}
NEXT_CYCLE: dict[LayoutMode, LayoutMode] = {
    "dwindle": "scrolling",
    "scrolling": "floating",
    "floating": "dwindle",
}
BACK_CYCLE: dict[LayoutMode, LayoutMode] = {
    "dwindle": "floating",
    "floating": "scrolling",
    "scrolling": "dwindle",
}


@dataclass(frozen=True, slots=True)
class CurrentCmd:
    ws: str
    kind: Literal["current"] = "current"


@dataclass(frozen=True, slots=True)
class CycleCmd:
    direction: Literal["next", "back"]
    kind: Literal["cycle"] = "cycle"


@dataclass(frozen=True, slots=True)
class SetWsCmd:
    mode: LayoutMode
    ws: str
    kind: Literal["set"] = "set"


@dataclass(frozen=True, slots=True)
class DefaultCmd:
    mode: LayoutMode | None
    kind: Literal["default"] = "default"


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


type LayoutCmd = CurrentCmd | CycleCmd | SetWsCmd | DefaultCmd | HelpCmd


def _state_file() -> Path:
    return xdg_state_home() / "dots" / "workspace-layouts"


def _try_run(cmd: list[str]) -> CmdResult | None:
    try:
        return run_cmd(cmd, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None


def _valid_ws(ws: str) -> bool:
    return bool(WS_RE.match(ws))


def _saved(key: str) -> LayoutMode | None:
    sf = _state_file()
    if not sf.is_file():
        return None
    prefix = f"{key}="
    found: LayoutMode | None = None
    for line in sf.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith(prefix):
            val = line[len(prefix) :]
            if val in ("dwindle", "scrolling", "floating"):
                found = val
    return found


def _put(key: str, mode: LayoutMode | None) -> None:
    sf = _state_file()
    prefix = f"{key}="
    kept: list[str] = []
    if sf.is_file():
        kept = [
            f"{ln}\n"
            for ln in sf.read_text(encoding="utf-8", errors="replace").splitlines()
            if not ln.startswith(prefix)
        ]
    if mode is not None:
        kept.append(f"{key}={mode}\n")
    atomic_write_text(sf, "".join(kept))


def _hypr_json(args: list[str]) -> JsonValue:
    res = _try_run(["hyprctl", *args, "-j"])
    if res is None or res.code != 0 or not res.stdout.strip():
        return None
    try:
        return parse_json(res.stdout)
    except ValueError:
        return None


def _active_ws() -> str:
    data = _hypr_json(["activeworkspace"])
    ws_id = data.get("id") if isinstance(data, dict) else None
    return str(ws_id) if isinstance(ws_id, int) else ""


def _default_mode() -> LayoutMode:
    saved_def = _saved("default")
    if saved_def is not None:
        return saved_def
    opt = _hypr_json(["getoption", "general.layout"])
    raw = opt.get("str") if isinstance(opt, dict) else None
    mapped = MODE_ALIASES.get(raw) if isinstance(raw, str) else None
    if mapped is not None and mapped != "floating":
        return mapped
    return "dwindle"


def _current_mode(ws_arg: str) -> LayoutMode:
    ws = ws_arg or _active_ws()
    if _valid_ws(ws):
        return _saved(ws) or _default_mode()
    return "dwindle"


def _layout_notify(msg: str) -> None:
    if which("notify-send") is None:
        return
    rt = os.environ.get("XDG_RUNTIME_DIR")
    idf = (Path(rt) if rt else Path("/tmp")) / "dots-layout-notification"
    last_raw = idf.read_text(encoding="utf-8", errors="replace").strip() if idf.is_file() else "0"
    last = last_raw if last_raw.isdigit() else "0"
    res = _try_run(["notify-send", "-p", "-r", last, "-a", "Layout", "-t", "1500", "--", msg])
    if res is not None and res.code == 0 and res.stdout.strip().isdigit():
        atomic_write_text(idf, f"{res.stdout.strip()}\n")


def _apply_ws(ws: str, mode: LayoutMode) -> bool:
    res = _try_run(["hyprctl", "eval", f'dots_workspace_modes.set("{ws}", "{mode}")'])
    return res is not None and res.code == 0


def _set_ws(ws: str, mode: LayoutMode) -> int:
    if not _valid_ws(ws):
        die(f"not a workspace: {ws}")
    if not _apply_ws(ws, mode):
        _layout_notify("Layouts need a Hyprland reload first")
        return 1
    if mode == _default_mode():
        _put(ws, None)
        _try_run(["hyprctl", "eval", f'dots_workspace_modes.clear("{ws}")'])
    else:
        _put(ws, mode)
    _layout_notify(f"{MODE_LABELS[mode]} on workspace {ws}")
    return 0


def _occupied_workspaces() -> list[str]:
    raw = _hypr_json(["workspaces"])
    if not isinstance(raw, list):
        return []
    out: list[str] = []
    for item in raw:
        if not isinstance(item, dict):
            continue
        ws_id, wins = item.get("id"), item.get("windows")
        if isinstance(ws_id, int) and ws_id >= 1 and isinstance(wins, int) and wins > 0:
            ws = str(ws_id)
            if _valid_ws(ws):
                out.append(ws)
    return out


def _set_default(mode: LayoutMode) -> int:
    for ws in _occupied_workspaces():
        if _saved(ws) is not None:
            continue
        cur = _current_mode(ws)
        if cur != mode:
            _put(ws, cur)
            _apply_ws(ws, cur)
    _put("default", mode)
    _try_run(["hyprctl", "eval", f'dots_workspace_modes.set(nil, "{mode}")'])
    _layout_notify(f"New workspaces: {MODE_LABELS[mode]}")
    return 0


def _parse_mode_arg(raw: str, usage_msg: str) -> LayoutMode:
    mode = MODE_ALIASES.get(raw)
    if mode is None:
        raise CliError(usage_msg, 1)
    return mode


def _parse_cmd(argv: list[str]) -> LayoutCmd:
    sub = argv[0] if argv else "current"
    a1 = argv[1] if len(argv) > 1 else ""
    a2 = argv[2] if len(argv) > 2 else ""
    simple: dict[str, LayoutCmd] = {
        "-h": HelpCmd(),
        "--help": HelpCmd(),
        "current": CurrentCmd(ws=a1),
        "next": CycleCmd(direction="next"),
        "back": CycleCmd(direction="back"),
    }
    if sub in simple:
        return simple[sub]
    if sub == "set":
        return SetWsCmd(mode=_parse_mode_arg(a1, "usage: dots-layout set tiling|scrolling|floating [WS]"), ws=a2)
    if sub == "default":
        mode = _parse_mode_arg(a1, "usage: dots-layout default [tiling|scrolling|floating]") if a1 else None
        return DefaultCmd(mode=mode)
    raise CliError(USAGE, 1)


def _run_cycle(direction: Literal["next", "back"]) -> int:
    ws = _active_ws()
    if not _valid_ws(ws):
        return 1
    table = NEXT_CYCLE if direction == "next" else BACK_CYCLE
    return _set_ws(ws, table[_current_mode(ws)])


def _run_default_cmd(mode: LayoutMode | None) -> int:
    if mode is None:
        print(_default_mode())
        return 0
    return _set_default(mode)


def _execute(cmd: LayoutCmd) -> int:
    match cmd:
        case HelpCmd():
            print(USAGE)
            rc = 0
        case CurrentCmd(ws=ws):
            print(_current_mode(ws))
            rc = 0
        case CycleCmd(direction=direction):
            rc = _run_cycle(direction)
        case SetWsCmd(mode=mode, ws=ws_arg):
            rc = _set_ws(ws_arg or _active_ws(), mode)
        case DefaultCmd(mode=mode):
            rc = _run_default_cmd(mode)
        case _ as unreachable:
            assert_never(unreachable)
    return rc


def run_layout(argv: list[str]) -> int:
    """Entrypoint for dots-layout."""
    try:
        return _execute(_parse_cmd(argv))
    except CliError as err:
        if err.message:
            print(f"dots-layout: {err.message}", file=sys.stderr)
        return err.code

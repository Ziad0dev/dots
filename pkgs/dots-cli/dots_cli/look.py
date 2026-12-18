"""Hyprland look controls: animations, shaders, blur, glass, dev, and game mode (ports scripts/dots-look.sh)."""

from __future__ import annotations

import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    CmdSpec,
    atomic_write_text,
    die,
    run_cmd,
    which,
    xdg_config_home,
    xdg_state_home,
)

NAME_RE = re.compile(r"^[A-Za-z0-9_-]+$")
ERR_RE = re.compile(r"unknown|error|invalid", re.IGNORECASE)
USAGE = (
    "usage: dots-look {anim [pick|list|<name>] | shader [pick|list|off|<name>] | "
    "blur [on|off|toggle|status] | glass [on|off|toggle|status] | "
    "dev [on|off|toggle|status] | game [on|off|toggle|status]}"
)

type LookKind = Literal["anim", "shader", "blur", "glass", "dev", "game"]


@dataclass(frozen=True, slots=True)
class LookHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class LookActionCmd:
    section: LookKind
    arg: str
    kind: Literal["action"] = "action"


type LookCmd = LookHelpCmd | LookActionCmd


def _hypr_dir() -> Path:
    return xdg_config_home() / "hypr"


def _state_dir() -> Path:
    return xdg_state_home() / "dots" / "hypr"


def _get(key: str) -> str:
    target = _state_dir() / key
    if not target.is_file():
        return ""
    lines = target.read_text(encoding="utf-8", errors="replace").splitlines()
    return lines[0] if lines else ""


def _put(key: str, value: str) -> None:
    target = _state_dir() / key
    if value:
        atomic_write_text(target, f"{value}\n")
    else:
        target.unlink(missing_ok=True)


def _apply_eval(expr: str) -> None:
    res = run_cmd(["hyprctl", "eval", expr], check=False)
    if res.code == 0 and not ERR_RE.search(res.stdout + res.stderr):
        return
    run_cmd(["hyprctl", "reload"], check=False)


def _list_names(directory: Path, ext: str) -> list[str]:
    if not directory.is_dir():
        return []
    suffix = f".{ext}"
    return sorted(p.name.removesuffix(suffix) for p in directory.iterdir() if p.is_file() and p.name.endswith(suffix))


def _pick_fuzzel(prompt: str, cur: str, items: list[str]) -> str:
    rendered = "\n".join(f"{it}  (current)" if it == cur else it for it in items) + "\n"
    res = run_cmd(
        ["fuzzel", "--dmenu", "--prompt", f"{prompt} "],
        check=False,
        spec=CmdSpec(input_text=rendered),
    )
    if res.code != 0:
        return ""
    return res.stdout.strip().removesuffix("  (current)")


def _notify_look(title: str, body: str) -> None:
    if which("notify-send") is None:
        return
    subprocess.run(
        [
            "notify-send", "-a", "dots-look", "-t", "1500",
            "-h", "string:x-canonical-private-synchronous:dots-look", "--", title, body,
        ],
        check=False,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def _try_qs_look(kind: Literal["anim", "shader"]) -> bool:
    if which("qs") is None:
        return False
    res = run_cmd(["qs", "-c", "rise", "ipc", "call", "look", kind], check=False)
    return res.stdout.strip() == "true"


def _validate_name(name: str) -> None:
    if not NAME_RE.fullmatch(name):
        die(f"invalid name '{name}'")


def _resolve_pick(kind: Literal["anim", "shader"], current: str, items: list[str]) -> str:
    if _try_qs_look(kind):
        return ""
    prompt = "animation" if kind == "anim" else "shader"
    return _pick_fuzzel(prompt, current, items)


def _apply_anim(name: str) -> int:
    _validate_name(name)
    if not (_hypr_dir() / "animations" / f"{name}.lua").is_file():
        die(f"no animation preset '{name}'")
    _put("animation", "" if name == "snap" else name)
    run_cmd(["hyprctl", "reload"], check=False)
    _notify_look("Animations", name)
    return 0


def _cmd_anim(name: str) -> int:
    presets = _list_names(_hypr_dir() / "animations", "lua")
    if name in ("", "list"):
        print("\n".join(presets) if name == "list" else (_get("animation") or "snap"))
        return 0
    if name == "pick":
        name = _resolve_pick("anim", _get("animation") or "snap", presets)
        if not name:
            return 0
    return _apply_anim(name)


def _apply_shader(name: str) -> int:
    if name == "off":
        _put("shader", "")
        _apply_eval('hl.config({ decoration = { screen_shader = "" } })')
    else:
        _validate_name(name)
        shader_path = _hypr_dir() / "shaders" / f"{name}.glsl"
        if not shader_path.is_file():
            die(f"no shader '{name}'")
        _put("shader", name)
        _apply_eval(f'hl.config({{ decoration = {{ screen_shader = "{shader_path}" }} }})')
    _notify_look("Shader", name)
    return 0


def _cmd_shader(name: str) -> int:
    shaders = ["off", *_list_names(_hypr_dir() / "shaders", "glsl")]
    if name in ("", "list"):
        print("\n".join(shaders) if name == "list" else (_get("shader") or "off"))
        return 0
    if name == "pick":
        name = _resolve_pick("shader", _get("shader") or "off", shaders)
        if not name:
            return 0
    return _apply_shader(name)


def _cmd_blur(arg: str) -> int:
    want = arg or "toggle"
    if want == "toggle":
        want = "on" if _get("blur") == "off" else "off"
    if want == "status":
        print("off" if _get("blur") == "off" else "on")
        return 0
    if want not in ("on", "off"):
        die("usage: dots-look blur [on|off|toggle|status]")
    _put("blur", "" if want == "on" else "off")
    enabled = "true" if want == "on" else "false"
    _apply_eval(f"hl.config({{ decoration = {{ blur = {{ enabled = {enabled} }} }} }})")
    _notify_look("Blur", want)
    return 0


def _cmd_glass(arg: str) -> int:
    want = arg or "toggle"
    if want == "toggle":
        want = "off" if _get("glass") == "on" else "on"
    if want == "status":
        print("on" if _get("glass") == "on" else "off")
        return 0
    if want not in ("on", "off"):
        die("usage: dots-look glass [on|off|toggle|status]")
    _put("glass", want)
    if want == "on":
        _put("blur", "")
    run_cmd(["hyprctl", "reload"], check=False)
    if which("themectl") is not None:
        run_cmd(["themectl", "restyle"], check=False)
    _notify_look(f"Glass {want}", "Zen picks it up when restarted")
    return 0


def _dev_status() -> str:
    return "on" if _get("dev") == "on" else "off"


def _cmd_dev(arg: str) -> int:
    want = arg or "toggle"
    if want == "status":
        print(_dev_status())
        return 0
    if want == "toggle":
        want = "off" if _dev_status() == "on" else "on"
    if want not in ("on", "off"):
        raise CliError("usage: dots-look dev [on|off|toggle|status]", 1)
    _put("dev", want)
    run_cmd(["hyprctl", "reload"], check=False)
    _notify_look(f"Dev mode {want}", "Zero gaps, no animations, smart borders" if want == "on" else "")
    return 0


def _dnd_active(dnd_file: Path) -> bool:
    return dnd_file.is_file() and '"dnd":true' in dnd_file.read_text(encoding="utf-8", errors="replace")


def _game_on(dnd_file: Path) -> int:
    _put("game", "on")
    run_cmd(["hyprctl", "reload"], check=False)
    _notify_look("Game mode on", "Effects off, notifications silenced")
    if (
        not _dnd_active(dnd_file)
        and which("dots-toggle-notification-silencing") is not None
        and run_cmd(["dots-toggle-notification-silencing"], check=False).code == 0
    ):
        _put("game-dnd", "on")
    return 0


def _game_off(dnd_file: Path) -> int:
    _put("game", "off")
    if _get("game-dnd") == "on":
        _put("game-dnd", "")
        if _dnd_active(dnd_file) and which("dots-toggle-notification-silencing") is not None:
            run_cmd(["dots-toggle-notification-silencing"], check=False)
    run_cmd(["hyprctl", "reload"], check=False)
    _notify_look("Game mode off", "")
    return 0


def _cmd_game(arg: str) -> int:
    want = arg or "toggle"
    dnd_file = xdg_state_home() / "dots" / "notifications.json"
    if want == "toggle":
        want = "off" if _get("game") == "on" else "on"
    if want == "status":
        print("on" if _get("game") == "on" else "off")
        return 0
    if want == "on":
        return _game_on(dnd_file)
    if want == "off":
        return _game_off(dnd_file)
    raise CliError("usage: dots-look game [on|off|toggle|status]", 1)


def _parse_cmd(argv: list[str]) -> LookCmd:
    sub = argv[0] if argv else ""
    arg = argv[1] if len(argv) > 1 else ""
    if sub in ("-h", "--help"):
        return LookHelpCmd()
    sections: dict[str, LookKind] = {
        "anim": "anim", "shader": "shader", "blur": "blur",
        "glass": "glass", "dev": "dev", "game": "game",
    }
    if sub in sections:
        return LookActionCmd(section=sections[sub], arg=arg)
    raise CliError(USAGE, 1)


def _dispatch(section: LookKind, arg: str) -> int:
    table = {
        "anim": _cmd_anim,
        "shader": _cmd_shader,
        "blur": _cmd_blur,
        "glass": _cmd_glass,
        "dev": _cmd_dev,
        "game": _cmd_game,
    }
    return table[section](arg)


def run_look(argv: list[str]) -> int:
    """Entrypoint for dots-look."""
    try:
        cmd = _parse_cmd(argv)
        match cmd:
            case LookHelpCmd():
                print(USAGE)
                return 0
            case LookActionCmd(section=section, arg=arg):
                return _dispatch(section, arg)
            case _ as unreachable:
                assert_never(unreachable)
    except CliError as err:
        if err.message:
            print(f"dots-look: {err.message}", file=sys.stderr)
        return err.code

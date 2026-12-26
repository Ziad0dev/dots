"""Desktop GTK, Kvantum, icon, cursor, and font appearance manager (ports scripts/dots-appearance.sh)."""

from __future__ import annotations

import contextlib
import json
import os
import re
import signal
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .appearance_lists import build_lists_payload
from .common import (
    CliError,
    JsonValue,
    atomic_write_text,
    die,
    dots_dir,
    parse_json,
    run_cmd,
    which,
    xdg_config_home,
    xdg_state_home,
)

KEYS: tuple[str, ...] = (
    "gtk", "kvantum", "icons", "cursor", "cursor_size", "font", "font_size", "mono", "mono_size",
)
DEFAULTS: dict[str, str] = {
    "gtk": "adw-gtk3-dark",
    "kvantum": "KvGlass#",
    "icons": "candy-icons",
    "cursor": "Bibata-Modern-Classic",
    "cursor_size": "24",
    "font": "",
    "font_size": "11",
    "mono": "",
    "mono_size": "",
}
DCONF_PREFIX = "/org/gnome/desktop/interface"
SCHEME_RE = re.compile(r"^\s*--dots-color-scheme:\s*([a-z]+);", re.MULTILINE)
SIZE_RE = re.compile(r"^[0-9]{1,3}$")
USAGE = "usage: dots-appearance state|lists|set KEY [VALUE]|reset|apply [--quiet]"


@dataclass(frozen=True, slots=True)
class SimpleAppCmd:
    action: Literal["state", "lists", "reset", "help"]


@dataclass(frozen=True, slots=True)
class SetAppCmd:
    key: str
    value: str


@dataclass(frozen=True, slots=True)
class ApplyAppCmd:
    quiet: bool


type AppearanceCmd = SimpleAppCmd | SetAppCmd | ApplyAppCmd


def _state_dir() -> Path:
    return xdg_state_home() / "dots" / "appearance"


def _theme_state_dir() -> Path:
    return xdg_state_home() / "dots" / "theme"


def _theme_name() -> str:
    cur = _theme_state_dir() / "current"
    if not cur.is_file():
        return ""
    lines = cur.read_text(encoding="utf-8", errors="replace").splitlines()
    return lines[0] if lines else ""


def _scheme() -> str:
    css = _theme_state_dir() / "zen-palette.css"
    if not css.is_file():
        return ""
    match = SCHEME_RE.search(css.read_text(encoding="utf-8", errors="replace"))
    return match.group(1) if match else ""


def _theme_look() -> dict[str, str]:
    look_file = dots_dir() / "config" / "themes" / _theme_name() / "look.conf"
    if not look_file.is_file():
        return {}
    out: dict[str, str] = {}
    for line in look_file.read_text(encoding="utf-8", errors="replace").splitlines():
        if "=" not in line:
            continue
        raw_k, _, raw_v = line.partition("=")
        k = "".join(raw_k.split())
        if not k or k.startswith("#") or k not in DEFAULTS:
            continue
        out[k] = raw_v.strip().removeprefix('"').removesuffix('"')
    return out


def _read_choice() -> dict[str, str]:
    choice_file = _state_dir() / "choice.json"
    if not choice_file.is_file() or choice_file.stat().st_size == 0:
        return {}
    try:
        loaded = parse_json(choice_file.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    if not isinstance(loaded, dict):
        return {}
    return {k: v for k, v in loaded.items() if isinstance(v, str)}


def _compute_state() -> dict[str, JsonValue]:
    defs = dict(DEFAULTS)
    if _scheme() == "light":
        defs["gtk"] = "adw-gtk3"
    look = _theme_look()
    choice = _read_choice()
    effective = dict(defs)
    for src in (look, choice):
        for k, v in src.items():
            if v:
                effective[k] = v
    return {
        "theme": _theme_name(),
        "look": dict[str, JsonValue](look),
        "choice": dict[str, JsonValue](choice),
        "defaults": dict[str, JsonValue](defs),
        "effective": dict[str, JsonValue](effective),
    }


def _gv(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace("'", "\\'")
    return f"'{escaped}'"


def _xml_escape(value: str) -> str:
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _write_real_file(path: Path, content: str) -> None:
    if path.is_symlink():
        path.unlink()
    atomic_write_text(path, content)


def _write_dconf(eff: dict[str, str]) -> None:
    if which("dconf") is None:
        return
    writes = [
        ("gtk-theme", _gv(eff["gtk"])),
        ("icon-theme", _gv(eff["icons"])),
        ("cursor-theme", _gv(eff["cursor"])),
        ("cursor-size", eff["cursor_size"]),
    ]
    if os.environ.get("CLEARSTEM_MODE", "") not in ("", "stock"):
        writes.extend([("font-antialiasing", _gv("grayscale")), ("font-hinting", _gv("none"))])
    for key, val in writes:
        run_cmd(["dconf", "write", f"{DCONF_PREFIX}/{key}", val], check=False)
    for dkey, fam, sz in (
        ("font-name", eff["font"], eff["font_size"]),
        ("monospace-font-name", eff["mono"], eff["mono_size"] or eff["font_size"]),
    ):
        if fam:
            run_cmd(["dconf", "write", f"{DCONF_PREFIX}/{dkey}", _gv(f"{fam} {sz}")], check=False)
        else:
            run_cmd(["dconf", "reset", f"{DCONF_PREFIX}/{dkey}"], check=False)


def _write_gtk_ini(eff: dict[str, str]) -> None:
    dark = "0" if _scheme() == "light" else "1"
    hintless = os.environ.get("CLEARSTEM_MODE", "") not in ("", "stock")
    cfg = xdg_config_home()
    for ver in ("3", "4"):
        lines = ["[Settings]", f"gtk-application-prefer-dark-theme={dark}"]
        if ver == "3":
            lines.append(f"gtk-theme-name={eff['gtk']}")
        lines.extend([f"gtk-icon-theme-name={eff['icons']}", f"gtk-cursor-theme-name={eff['cursor']}", f"gtk-cursor-theme-size={eff['cursor_size']}"])
        if eff["font"]:
            lines.append(f"gtk-font-name={eff['font']} {eff['font_size']}")
        if hintless:
            lines.extend(["gtk-xft-antialias=1", "gtk-xft-hinting=0", "gtk-xft-hintstyle=hintnone", "gtk-xft-rgba=none"])
            if ver == "4":
                lines.extend(["gtk-hint-font-metrics=0", "gtk-font-rendering=manual"])
        _write_real_file(cfg / f"gtk-{ver}.0" / "settings.ini", "\n".join(lines) + "\n")


def _write_fontconfig(cfg: Path, eff: dict[str, str]) -> None:
    fc_path = cfg / "fontconfig" / "conf.d" / "70-dots-appearance.conf"
    if not (eff["font"] or eff["mono"]):
        fc_path.unlink(missing_ok=True)
        return
    fc_lines = [
        '<?xml version="1.0"?>',
        '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">',
        "<!-- written by dots-appearance -->",
        "<fontconfig>",
    ]
    if eff["font"]:
        fc_lines.append(f'  <alias binding="strong"><family>sans-serif</family><prefer><family>{_xml_escape(eff["font"])}</family></prefer></alias>')
    if eff["mono"]:
        fc_lines.append(f'  <alias binding="strong"><family>monospace</family><prefer><family>{_xml_escape(eff["mono"])}</family></prefer></alias>')
    fc_lines.append("</fontconfig>")
    _write_real_file(fc_path, "\n".join(fc_lines) + "\n")


def _write_qt_and_fontconfig(eff: dict[str, str]) -> None:
    cfg = xdg_config_home()
    msize = eff["mono_size"] or eff["font_size"]
    for ver, tail in (("5", "-1,5,50,0,0,0,0,0"), ("6", "-1,5,400,0,0,0,0,0,0,0,0,0,0,1")):
        lines = [
            "[Appearance]",
            f"color_scheme_path={cfg}/qt{ver}ct/colors/dots.conf",
            "custom_palette=true",
            f"icon_theme={eff['icons']}",
            "style=kvantum",
        ]
        if eff["font"] or eff["mono"]:
            lines.extend(["", "[Fonts]"])
            if eff["mono"]:
                lines.append(f'fixed="{eff["mono"]},{msize},{tail}"')
            if eff["font"]:
                lines.append(f'general="{eff["font"]},{eff["font_size"]},{tail}"')
        _write_real_file(cfg / f"qt{ver}ct" / f"qt{ver}ct.conf", "\n".join(lines) + "\n")
    _write_real_file(cfg / "Kvantum" / "kvantum.kvconfig", f"[General]\ntheme={eff['kvantum']}\n")
    _write_fontconfig(cfg, eff)


def _reload_ghostty() -> None:
    res = run_cmd(["ps", "-u", str(os.getuid()), "-o", "pid=,etimes=,comm="], check=False)
    for line in res.stdout.splitlines():
        parts = line.split(None, 2)
        if len(parts) == 3 and "ghostty" in parts[2] and parts[0].isdigit() and parts[1].isdigit() and int(parts[1]) >= 3:
            with contextlib.suppress(OSError):
                os.kill(int(parts[0]), signal.SIGUSR2)


def _cmd_apply(*, quiet: bool) -> int:
    state = _compute_state()
    raw_eff = state["effective"]
    eff: dict[str, str] = {
        k: (v if isinstance(raw_eff, dict) and isinstance((v := raw_eff.get(k)), str) else "")
        for k in KEYS
    }
    eff["cursor_size"] = eff["cursor_size"] if eff["cursor_size"].isdigit() else DEFAULTS["cursor_size"]
    eff["font_size"] = eff["font_size"] if eff["font_size"].isdigit() else DEFAULTS["font_size"]
    eff["mono_size"] = eff["mono_size"] if eff["mono_size"].isdigit() else ""
    _write_dconf(eff)
    _write_gtk_ini(eff)
    _write_qt_and_fontconfig(eff)
    ghostty_lines = ([f'font-family = "{eff["mono"]}"'] if eff["mono"] else []) + ([f'font-size = {eff["mono_size"]}'] if eff["mono_size"] else [])
    ghostty_text = ("\n".join(ghostty_lines) + "\n") if ghostty_lines else ""
    ghostty_file = _state_dir() / "ghostty"
    old_text = ghostty_file.read_text(encoding="utf-8", errors="replace") if ghostty_file.is_file() else None
    if old_text != ghostty_text:
        atomic_write_text(ghostty_file, ghostty_text)
        _reload_ghostty()
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and which("hyprctl") is not None:
        run_cmd(["hyprctl", "setcursor", eff["cursor"], eff["cursor_size"]], check=False)
    if not quiet:
        print(json.dumps(raw_eff, separators=(",", ":")))
    return 0


def _cmd_set(key: str, value: str) -> int:
    if key not in DEFAULTS:
        die(f"unknown key '{key}' (one of: {' '.join(KEYS)})")
    if key.endswith("_size") and value and not SIZE_RE.fullmatch(value):
        die(f"{key} must be a number")
    if not key.endswith("_size") and ("\n" in value or '"' in value):
        die("invalid value")
    choice = _read_choice()
    if value:
        choice[key] = value
    else:
        choice.pop(key, None)
    atomic_write_text(_state_dir() / "choice.json", json.dumps(choice, separators=(",", ":")) + "\n")
    _cmd_apply(quiet=True)
    print(json.dumps(_compute_state(), separators=(",", ":")))
    return 0


def _parse_cmd(argv: list[str]) -> AppearanceCmd:
    sub = argv[0] if argv else ""
    simple: dict[str, AppearanceCmd] = {
        "-h": SimpleAppCmd("help"),
        "--help": SimpleAppCmd("help"),
        "state": SimpleAppCmd("state"),
        "lists": SimpleAppCmd("lists"),
        "reset": SimpleAppCmd("reset"),
    }
    if sub in simple:
        return simple[sub]
    if sub == "set":
        return SetAppCmd(key=argv[1] if len(argv) > 1 else "", value=argv[2] if len(argv) > 2 else "")
    if sub == "apply":
        return ApplyAppCmd(quiet=bool(len(argv) > 1 and argv[1]))
    raise CliError(USAGE, 1)


def _run_simple(action: Literal["state", "lists", "reset", "help"]) -> int:
    if action == "help":
        print(USAGE)
    elif action == "state":
        print(json.dumps(_compute_state(), separators=(",", ":")))
    elif action == "lists":
        print(json.dumps(build_lists_payload(), separators=(",", ":")))
    else:
        (_state_dir() / "choice.json").unlink(missing_ok=True)
        _cmd_apply(quiet=True)
        print(json.dumps(_compute_state(), separators=(",", ":")))
    return 0


def run_appearance(argv: list[str]) -> int:
    """Entrypoint for dots-appearance."""
    try:
        cmd = _parse_cmd(argv)
        match cmd:
            case SimpleAppCmd(action=action):
                return _run_simple(action)
            case SetAppCmd(key=key, value=value):
                return _cmd_set(key, value)
            case ApplyAppCmd(quiet=quiet):
                return _cmd_apply(quiet=quiet)
            case _ as unreachable:
                assert_never(unreachable)
    except CliError as err:
        if err.message:
            print(f"dots-appearance: {err.message}", file=sys.stderr)
        return err.code

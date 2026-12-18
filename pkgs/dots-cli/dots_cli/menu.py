"""Searchable fuzzel / Quickshell Rise menu dispatcher (dots-menu)."""

from __future__ import annotations

import subprocess
import sys
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Literal

from .common import CmdSpec, NotifyOpts, dots_dir, notify, run_cmd, spawn_detached, which

USAGE = "usage: dots-menu [apps|learn|capture|share|phone|toggle|style|setup|webapps|update|system]"

type SectionName = Literal[
    "apps", "learn", "capture", "share", "phone", "toggle",
    "style", "setup", "webapps", "update", "system",
]


@dataclass(frozen=True, slots=True)
class SpawnAct:
    cmd: tuple[str, ...]
    kind: Literal["spawn"] = "spawn"


@dataclass(frozen=True, slots=True)
class QsAct:
    args: tuple[str, ...]
    kind: Literal["qs"] = "qs"


@dataclass(frozen=True, slots=True)
class TermAct:
    cmd: tuple[str, ...]
    with_repo: bool = False
    kind: Literal["term"] = "term"


@dataclass(frozen=True, slots=True)
class DocAct:
    rel_path: str
    kind: Literal["doc"] = "doc"


@dataclass(frozen=True, slots=True)
class SubmenuAct:
    section: SectionName
    kind: Literal["sub"] = "sub"


@dataclass(frozen=True, slots=True)
class AudioAct:
    kind: Literal["audio"] = "audio"


type MenuAction = SpawnAct | QsAct | TermAct | DocAct | SubmenuAct | AudioAct


@dataclass(frozen=True, slots=True)
class StaticMenu:
    prompt: str
    entries: tuple[tuple[str, MenuAction], ...]


MAIN_MENU = StaticMenu(
    "Menu",
    (
        ("Apps", SubmenuAct("apps")),
        ("Learn", SubmenuAct("learn")),
        ("Capture", SubmenuAct("capture")),
        ("Share", SubmenuAct("share")),
        ("Toggle", SubmenuAct("toggle")),
        ("Style", SubmenuAct("style")),
        ("Setup", SubmenuAct("setup")),
        ("Web apps", SubmenuAct("webapps")),
        ("Update", SubmenuAct("update")),
        ("System", SubmenuAct("system")),
    ),
)

STATIC_SECTIONS: dict[str, StaticMenu] = {
    "learn": StaticMenu(
        "Learn",
        (
            ("Keybindings", QsAct(("keybinds", "toggle"))),
            ("Dots docs", DocAct("docs/README.md")),
            ("Hyprland wiki", SpawnAct(("xdg-open", "https://wiki.hypr.land"))),
            ("NixOS options", SpawnAct(("xdg-open", "https://search.nixos.org/options"))),
            (
                "Home Manager options",
                SpawnAct(("xdg-open", "https://home-manager-options.extranix.com")),
            ),
        ),
    ),
    "capture": StaticMenu(
        "Capture",
        (
            ("Screenshot area", SpawnAct(("dots-shot", "region"))),
            ("Screenshot screen", SpawnAct(("dots-shot", "screen"))),
            ("Screenshot window", SpawnAct(("dots-shot", "window"))),
            ("Record screen", SpawnAct(("dots-capture-screenrecording",))),
            ("Record area", SpawnAct(("dots-capture-screenrecording", "--region"))),
            ("Stop recording", SpawnAct(("dots-capture-screenrecording", "--stop"))),
            ("Colour picker", SpawnAct(("hyprpicker", "-a", "-n", "-f", "hex"))),
            ("Identify song", SpawnAct(("dots-songrec",))),
            ("Google Lens", SpawnAct(("dots-lens",))),
        ),
    ),
    "share": StaticMenu(
        "Share",
        (
            ("LocalSend", SpawnAct(("localsend_app",))),
            ("Phone", SubmenuAct("phone")),
            ("Clipboard history", QsAct(("clipboard", "toggle"))),
            ("Emoji", SpawnAct(("bemoji", "-n", "-t"))),
        ),
    ),
    "phone": StaticMenu(
        "Phone",
        (
            ("Send files", SpawnAct(("dots-phone", "send"))),
            ("Send clipboard", SpawnAct(("dots-phone", "send-clipboard"))),
            ("Ring phone", SpawnAct(("dots-phone", "ring"))),
            ("Messages", SpawnAct(("dots-phone", "sms"))),
            ("Mirror screen", SpawnAct(("dots-phone", "mirror"))),
            ("Phone as webcam", SpawnAct(("dots-phone", "webcam"))),
            ("QR of clipboard", SpawnAct(("dots-phone", "qr"))),
            ("Wi-Fi QR", SpawnAct(("dots-phone", "wifi-qr"))),
            ("Quick Share", SpawnAct(("dots-phone", "quickshare"))),
            ("Pair a phone", SpawnAct(("dots-phone", "pair"))),
        ),
    ),
    "toggle": StaticMenu(
        "Toggle",
        (
            ("Dev mode", SpawnAct(("dots-look", "dev", "toggle"))),
            ("Game mode", SpawnAct(("dots-look", "game", "toggle"))),
            ("Night light", SpawnAct(("dots-nightlight", "toggle"))),
            ("Do not disturb", SpawnAct(("dots-toggle-notification-silencing",))),
            ("Stay awake", SpawnAct(("dots-toggle-idle",))),
            ("Glass", SpawnAct(("dots-look", "glass", "toggle"))),
            ("Blur", SpawnAct(("dots-look", "blur", "toggle"))),
            ("Screensaver now", SpawnAct(("dots-screensaver", "start"))),
        ),
    ),
    "style": StaticMenu(
        "Style",
        (
            ("Theme", QsAct(("picker", "theme"))),
            ("Next theme", SpawnAct(("themectl", "next"))),
            ("Wallpaper", QsAct(("picker", "wallpaper"))),
            ("Next wallpaper", SpawnAct(("themectl", "bg", "next"))),
            ("Animations", SpawnAct(("dots-look", "anim", "pick"))),
            ("Screen shader", SpawnAct(("dots-look", "shader", "pick"))),
            ("Layout: tiling", SpawnAct(("dots-layout", "set", "tiling"))),
            ("Layout: scrolling", SpawnAct(("dots-layout", "set", "scrolling"))),
            ("Layout: floating", SpawnAct(("dots-layout", "set", "floating"))),
        ),
    ),
    "update": StaticMenu(
        "Update",
        (
            ("Rebuild system", TermAct(("nh", "os", "switch"), with_repo=True)),
            (
                "Update flake inputs and rebuild",
                TermAct(("nh", "os", "switch", "--update"), with_repo=True),
            ),
            ("Update Flatpak apps", TermAct(("flatpak", "update"))),
            ("Restart the bar", SpawnAct(("systemctl", "--user", "restart", "quickshell"))),
        ),
    ),
    "system": StaticMenu(
        "System",
        (
            ("Lock", SpawnAct(("dots-lock",))),
            ("Screensaver", SpawnAct(("dots-screensaver", "start"))),
            ("Session menu\u2026", QsAct(("session", "toggle"))),
        ),
    ),
}

ALL_SECTIONS: frozenset[str] = frozenset({
    "apps", "learn", "capture", "share", "phone", "toggle",
    "style", "setup", "webapps", "update", "system",
})


def _go(cmd: Sequence[str]) -> None:
    try:
        spawn_detached(cmd)
    except OSError:
        return


def _qs_call(*args: str) -> None:
    _go(["qs", "-c", "rise", "ipc", "call", *args])


def _term(cmd: Sequence[str]) -> None:
    wrapper = '"$@"; echo; read -rp "Done. Enter closes this window."'
    _go(["ghostty", "--class=com.dots.float.md", "-e", "bash", "-c", wrapper, "_", *cmd])


def _fuzzel(prompt: str, items: Sequence[str] = ()) -> str:
    lines = str(len(items) if items else 1)
    feed = ("\n".join(items) + "\n") if items else ""
    cmd = ["fuzzel", "--dmenu", "--prompt", f"{prompt} \u203a ", "--lines", lines, "--width", "34"]
    try:
        res = run_cmd(cmd, check=False, spec=CmdSpec(input_text=feed))
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return res.stdout.rstrip("\r\n") if res.code == 0 else ""


def _open_audio() -> None:
    if which("wiremix") is not None:
        _go(["ghostty", "--class=com.dots.float.md", "-e", "wiremix"])
    else:
        _go(["pavucontrol"])


def _run_action(action: MenuAction) -> None:
    if isinstance(action, SpawnAct):
        _go(action.cmd)
    elif isinstance(action, QsAct):
        _qs_call(*action.args)
    elif isinstance(action, TermAct):
        _term((*action.cmd, str(dots_dir())) if action.with_repo else action.cmd)
    elif isinstance(action, DocAct):
        _go(["xdg-open", str(dots_dir() / action.rel_path)])
    elif isinstance(action, SubmenuAct):
        _dispatch_section(action.section)
    else:
        _open_audio()


def _run_static_menu(spec: StaticMenu) -> None:
    labels = [label for label, _ in spec.entries]
    chosen = _fuzzel(spec.prompt, labels)
    lookup = dict(spec.entries)
    if chosen in lookup:
        _run_action(lookup[chosen])


def _run_setup() -> None:
    entries: list[tuple[str, MenuAction]] = [
        ("Settings", QsAct(("settings", "toggle"))),
        ("Settings app", QsAct(("nexus", "toggle"))),
        ("Audio", AudioAct()),
    ]
    if which("nm-connection-editor") is not None:
        entries.append(("Network connections", SpawnAct(("nm-connection-editor",))))
    _run_static_menu(StaticMenu("Setup", tuple(entries)))


def _install_webapp_flow() -> None:
    name = _fuzzel("Name (e.g. YouTube)")
    if not name:
        return
    url = _fuzzel("Address (https://\u2026)")
    if not url:
        return
    icon = _fuzzel("Icon PNG or SVG address (optional, Enter skips)")
    opts = NotifyOpts(app_name="dots-menu")
    try:
        res = run_cmd(["dots-webapp", "install", name, url, icon], check=False)
    except OSError as exc:
        notify(f"Couldn't install {name}", str(exc), opts=opts)
        return
    if res.code == 0:
        notify("Web app installed", f"{name} is in the launcher", opts=opts)
    else:
        detail = (res.stderr + res.stdout).strip()
        notify(f"Couldn't install {name}", detail, opts=opts)


def _remove_webapp_flow(apps: list[str]) -> None:
    target = _fuzzel("Remove", apps)
    if target and run_cmd(["dots-webapp", "remove", target], check=False).code == 0:
        notify("Web app removed", target, opts=NotifyOpts(app_name="dots-menu"))


def _list_webapps() -> list[str]:
    try:
        listed = run_cmd(["dots-webapp", "list"], check=False)
    except OSError:
        return []
    return [ln for ln in listed.stdout.splitlines() if ln] if listed.code == 0 else []


def _run_webapps() -> None:
    apps = _list_webapps()
    choice = _fuzzel("Web apps", ["Install\u2026", "Remove\u2026", *apps])
    if not choice:
        return
    if choice == "Install\u2026":
        _install_webapp_flow()
    elif choice == "Remove\u2026":
        _remove_webapp_flow(apps)
    else:
        _go(["dots-webapp", "open", choice])


def _dispatch_section(section: str) -> None:
    if section == "apps":
        _qs_call("launcher", "toggle")
    elif section == "setup":
        _run_setup()
    elif section == "webapps":
        _run_webapps()
    elif section in STATIC_SECTIONS:
        _run_static_menu(STATIC_SECTIONS[section])


def _try_bar_menu() -> bool:
    try:
        res = run_cmd(["qs", "-c", "rise", "ipc", "call", "launcher", "menu"], check=False)
    except (OSError, subprocess.TimeoutExpired):
        return False
    return res.code == 0 and res.stdout.strip() == "true"


def run_menu(argv: list[str]) -> int:
    """Entrypoint for dots-menu."""
    sub = argv[0] if argv else ""
    if sub in ("-h", "--help"):
        print(USAGE)
        return 0
    if not sub:
        if not _try_bar_menu():
            _run_static_menu(MAIN_MENU)
        return 0
    if sub in ALL_SECTIONS:
        _dispatch_section(sub)
        return 0
    print(USAGE, file=sys.stderr)
    return 2

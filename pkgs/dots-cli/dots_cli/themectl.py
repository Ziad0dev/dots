"""Theme manager CLI entrypoint (ports scripts/themectl.sh)."""

from __future__ import annotations

import fcntl
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import IO, Literal, assert_never

from .common import CliError, atomic_write_text, die, run_cmd, which, xdg_state_home
from .themectl_archive import cmd_export, cmd_import, cmd_save
from .themectl_compat import calibre_compat, gen_auto, gtk_compat, reload_apps, vscode_compat, zen_compat
from .themectl_palette import (
    ThemePaths,
    current_theme,
    list_themes,
    load_paths,
    theme_dir,
    theme_intro,
    theme_wallpaper,
    validate_name,
)
from .themectl_render import greeter_compat, kde_compat, kvantum_compat, qtct_compat, render_all, render_style, shell_compat

USAGE = (
    "usage: themectl {set <name>|set auto [image]|current|list|next|prev|reload|render|restyle|"
    "bg [set <path>|next|prev|workspace [<path>|clear]]|export <name> [file]|import <file> [name]|save <name>}"
)
WP_EXTS: frozenset[str] = frozenset({".jpg", ".jpeg", ".png", ".webp"})


@dataclass(frozen=True, slots=True)
class SimpleThemeCmd:
    action: Literal["current", "list", "next", "prev", "reload", "render", "restyle", "help"]


@dataclass(frozen=True, slots=True)
class SetThemeCmd:
    name: str
    extra: str


@dataclass(frozen=True, slots=True)
class BgThemeCmd:
    args: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class ArchiveThemeCmd:
    action: Literal["export", "import", "save"]
    arg1: str
    arg2: str


type ThemectlCmd = SimpleThemeCmd | SetThemeCmd | BgThemeCmd | ArchiveThemeCmd


def write_theme(paths: ThemePaths, name: str, *, keep_wallpaper: bool = False) -> None:
    render_all(paths, name)
    render_style(paths, name)
    atomic_write_text(paths.current, f"{name}\n")
    shell_compat(paths, name, keep_wallpaper=keep_wallpaper)
    greeter_compat(paths, name)
    kvantum_compat(paths)
    kde_compat(paths)
    qtct_compat(paths)
    calibre_compat(paths)
    gtk_compat(paths)
    zen_compat(paths)
    vscode_compat(paths)


def _apply_wallpaper_and_reload(paths: ThemePaths, name: str, previous: str) -> None:
    wp = theme_wallpaper(paths, name)
    intro = theme_intro(paths, name) if (name != previous and wp is not None) else None
    if intro is not None and wp is not None and which("qs") is not None:
        run_cmd(["qs", "-c", "rise", "ipc", "call", "wallpaper", "intro", str(intro), str(wp.resolve())], check=False)
    if wp is not None and which("dots-set-wallpaper") is not None:
        run_cmd(["dots-set-wallpaper", str(wp)], check=False)
    reload_apps(paths)
    if which("dots-appearance") is not None:
        run_cmd(["dots-appearance", "apply", "--quiet"], check=False)


def _cmd_set(paths: ThemePaths, name: str, extra: str = "") -> int:
    if not name:
        die("usage: themectl set <name>")
    if not validate_name(name):
        die(f"invalid theme name: {name}")
    if name == "auto":
        gen_auto(paths, extra)
    if not theme_dir(paths, name).is_dir():
        die(f"no such theme: {name}")
    previous = paths.current.read_text(encoding="utf-8", errors="replace").strip() if paths.current.is_file() else ""
    write_theme(paths, name, keep_wallpaper=False)
    _apply_wallpaper_and_reload(paths, name, previous)
    return 0


def _cmd_step(paths: ThemePaths, delta: int) -> int:
    themes = list_themes(paths)
    if not themes:
        die(f"no themes found in {paths.themes}")
    cur = current_theme(paths)
    idx = themes.index(cur) if cur in themes else 0
    return _cmd_set(paths, themes[(idx + delta) % len(themes)])


def _list_wallpapers() -> list[str]:
    base = Path.home() / "Pictures" / "wallpapers"
    if not base.is_dir():
        return []
    found: list[str] = []
    for item in base.iterdir():
        if item.is_file() and item.suffix.lower() in WP_EXTS:
            found.append(str(item))
        elif item.is_dir():
            found.extend(str(sub) for sub in item.iterdir() if sub.is_file() and sub.suffix.lower() in WP_EXTS)
    return sorted(found)


def _follow_wallpaper(paths: ThemePaths, wp: str) -> None:
    if current_theme(paths) == "auto":
        _cmd_set(paths, "auto", wp)


def _bg_workspace(arg: str) -> int:
    if which("qs") is None:
        die("bg workspace: needs the Rise shell (qs)")
    if arg == "clear":
        run_cmd(["qs", "-c", "rise", "ipc", "call", "wallpaper", "unassign", ""])
        return 0
    if not arg:
        run_cmd(["qs", "-c", "rise", "ipc", "call", "wallpaper", "assign", "", ""])
        return 0
    target = Path(arg)
    if not target.is_file():
        die(f"bg workspace: no such file: {arg}")
    run_cmd(["qs", "-c", "rise", "ipc", "call", "wallpaper", "assign", "", str(target.resolve())])
    return 0


def _bg_cycle(paths: ThemePaths, delta: int) -> int:
    wps = _list_wallpapers()
    if not wps:
        die("no wallpapers found")
    cur = run_cmd(["dots-current-wallpaper"], check=False).stdout.strip() if which("dots-current-wallpaper") else ""
    idx = wps.index(cur) if cur in wps else 0
    chosen = wps[(idx + delta) % len(wps)]
    run_cmd(["dots-set-wallpaper", chosen])
    _follow_wallpaper(paths, chosen)
    return 0


def _cmd_bg(paths: ThemePaths, args: tuple[str, ...]) -> int:
    sub = args[0] if args else ""
    arg = args[1] if len(args) > 1 else ""
    if not sub:
        return run_cmd(["dots-current-wallpaper"], check=False, capture=False).code
    if sub == "set":
        if not arg:
            die("usage: themectl bg set <path>")
        run_cmd(["dots-set-wallpaper", arg])
        _follow_wallpaper(paths, arg)
        return 0
    if sub in ("next", "prev"):
        return _bg_cycle(paths, 1 if sub == "next" else -1)
    if sub == "workspace":
        return _bg_workspace(arg)
    raise CliError("usage: themectl bg [set <path>|next|prev|workspace [<path>|clear]]", 1)


def _acquire_lock() -> IO[bytes]:
    lock_path = xdg_state_home() / "dots" / "themectl.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    fh = lock_path.open("wb")
    deadline = time.monotonic() + 60.0
    while True:
        try:
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            return fh
        except BlockingIOError:
            if time.monotonic() >= deadline:
                fh.close()
                die("another themectl run has held the lock for 60s")
            time.sleep(0.05)


def _needs_lock(cmd: ThemectlCmd) -> bool:
    if isinstance(cmd, SetThemeCmd):
        return True
    if isinstance(cmd, BgThemeCmd):
        return bool(cmd.args)
    if isinstance(cmd, ArchiveThemeCmd):
        return cmd.action in ("import", "save")
    return cmd.action in ("next", "prev", "reload", "render", "restyle")


def _parse_cmd(argv: list[str]) -> ThemectlCmd:
    sub = argv[0] if argv else ""
    a1 = argv[1] if len(argv) > 1 else ""
    a2 = argv[2] if len(argv) > 2 else ""
    simple: dict[str, ThemectlCmd] = {
        "-h": SimpleThemeCmd("help"), "--help": SimpleThemeCmd("help"),
        "current": SimpleThemeCmd("current"), "list": SimpleThemeCmd("list"),
        "next": SimpleThemeCmd("next"), "prev": SimpleThemeCmd("prev"),
        "reload": SimpleThemeCmd("reload"), "render": SimpleThemeCmd("render"),
        "restyle": SimpleThemeCmd("restyle"),
    }
    if sub in simple:
        return simple[sub]
    if sub == "set":
        return SetThemeCmd(name=a1, extra=a2)
    if sub == "bg":
        return BgThemeCmd(args=tuple(argv[1:]))
    if sub in ("export", "import", "save"):
        act: Literal["export", "import", "save"] = "export" if sub == "export" else ("import" if sub == "import" else "save")
        return ArchiveThemeCmd(action=act, arg1=a1, arg2=a2)
    raise CliError(USAGE, 1)


def _run_simple(paths: ThemePaths, action: Literal["current", "list", "next", "prev", "reload", "render", "restyle", "help"]) -> int:
    table = {
        "help": lambda: (print(USAGE), 0)[1],
        "current": lambda: (print(current_theme(paths)), 0)[1],
        "list": lambda: (print("\n".join(list_themes(paths))), 0)[1],
        "next": lambda: _cmd_step(paths, 1),
        "prev": lambda: _cmd_step(paths, -1),
        "reload": lambda: _cmd_set(paths, current_theme(paths)),
        "render": lambda: (write_theme(paths, current_theme(paths), keep_wallpaper=True), 0)[1],
        "restyle": lambda: (write_theme(paths, current_theme(paths), keep_wallpaper=True), reload_apps(paths), 0)[2],
    }
    return table[action]()


def _dispatch(paths: ThemePaths, cmd: ThemectlCmd) -> int:
    match cmd:
        case SimpleThemeCmd(action=action):
            rc = _run_simple(paths, action)
        case SetThemeCmd(name=name, extra=extra):
            rc = _cmd_set(paths, name, extra)
        case BgThemeCmd(args=args):
            rc = _cmd_bg(paths, args)
        case ArchiveThemeCmd(action=action, arg1=a1, arg2=a2):
            rc = cmd_export(paths, a1, a2) if action == "export" else (cmd_import(paths, a1, a2) if action == "import" else cmd_save(paths, a1))
        case _ as unreachable:
            assert_never(unreachable)
    return rc


def run_themectl(argv: list[str]) -> int:
    """Entrypoint for themectl."""
    try:
        paths = load_paths()
        cmd = _parse_cmd(argv)
        if _needs_lock(cmd):
            with _acquire_lock():
                return _dispatch(paths, cmd)
        return _dispatch(paths, cmd)
    except CliError as err:
        if err.message:
            print(f"themectl: {err.message}", file=sys.stderr)
        return err.code

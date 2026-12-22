"""Link Zen Browser profile chrome CSS and transparency prefs to dots theme state."""

from __future__ import annotations

import os
import time
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    atomic_symlink,
    atomic_write_text,
    die,
    dots_dir,
    xdg_config_home,
    xdg_state_home,
)

USAGE = "usage: zen-theme-link [-h|--help]"

REQUIRED_PREFS: tuple[tuple[str, bool], ...] = (
    ("toolkit.legacyUserProfileCustomizations.stylesheets", True),
    ("zen.widget.linux.transparency", True),
    ("browser.tabs.allow_transparent_browser", False),
)


@dataclass(frozen=True, slots=True)
class ZenHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class ZenLinkCmd:
    kind: Literal["link"] = "link"


type ZenCmd = ZenHelpCmd | ZenLinkCmd


def parse_zen_cmd(argv: list[str]) -> ZenCmd:
    if not argv:
        return ZenLinkCmd()
    if argv[0] in ("-h", "--help"):
        return ZenHelpCmd()
    raise CliError(USAGE, 1)


def _resolve_src_dir() -> Path:
    env_src = os.environ.get("SRC")
    if env_src:
        return Path(env_src)
    env_dots = os.environ.get("DOTS_DIR")
    if env_dots and (Path(env_dots) / "config" / "zen").is_dir():
        return (Path(env_dots) / "config" / "zen").resolve()
    linked = xdg_config_home() / "zen-theme"
    if linked.exists():
        return linked.resolve()
    return (dots_dir() / "config" / "zen").resolve()


def _candidate_roots(home: Path) -> tuple[Path, ...]:
    return (
        xdg_config_home() / "zen",
        home / ".zen-beta",
        home / ".zen",
        home / ".zen-twilight",
        home / ".var" / "app" / "io.github.zen_browser.zen" / ".zen",
        home / ".mozilla" / "zen",
    )


def _walk_for_profiles(home: Path) -> list[Path]:
    found: list[Path] = []
    base_parts = len(home.parts)
    for cur_root, dirnames, filenames in os.walk(home, followlinks=False):
        cur_path = Path(cur_root)
        if len(cur_path.parts) - base_parts >= 5:
            dirnames.clear()
        if "profiles.ini" in filenames and "zen" in str(cur_path / "profiles.ini").lower():
            found.append(cur_path)
    return found


def _discover_roots() -> list[Path]:
    env_root = os.environ.get("ROOT")
    if env_root:
        return [Path(env_root)]
    home = Path.home()
    known = [cand for cand in _candidate_roots(home) if (cand / "profiles.ini").is_file()]
    return known if known else _walk_for_profiles(home)


def _next_backup_path(dst: Path) -> Path:
    bak = dst.parent / f"{dst.name}.dots-backup"
    if not os.path.lexists(bak):
        return bak
    ts = time.strftime("%Y%m%d-%H%M%S")
    stamped = dst.parent / f"{dst.name}.dots-backup.{ts}"
    idx = 1
    while os.path.lexists(stamped):
        stamped = dst.parent / f"{dst.name}.dots-backup.{ts}.{idx}"
        idx += 1
    return stamped


def _link_with_backup(src: Path, dst: Path) -> None:
    if os.path.lexists(dst) and not dst.is_symlink():
        bak = _next_backup_path(dst)
        try:
            if os.path.lexists(bak):
                raise OSError("backup target exists")
            os.rename(dst, bak)
        except OSError:
            die(f"!! Failed to back up {dst} to {bak}; refusing to overwrite.")
        print(f"   kept your existing {dst.name} as {bak.name}")
    atomic_symlink(src, dst)


def _profile_paths(ini_file: Path, root: Path) -> list[tuple[str, Path]]:
    if not ini_file.is_file():
        return []
    entries: list[tuple[str, Path]] = []
    for raw_line in ini_file.read_text(encoding="utf-8", errors="replace").splitlines():
        if raw_line.lower().startswith("path="):
            rel = raw_line.split("=", 1)[1].strip()
            if rel:
                prof = Path(rel) if rel.startswith("/") else (root / rel)
                entries.append((rel, prof))
    return entries


def _upsert_pref_line(lines: list[str], pref: str, value: bool) -> bool:
    desired = f'user_pref("{pref}", {"true" if value else "false"});'
    for i, line in enumerate(lines):
        if f'"{pref}"' in line:
            if line.strip() == desired:
                return False
            lines[i] = desired
            return True
    lines.append(desired)
    return True


def _ensure_user_prefs(user_js: Path) -> None:
    existing = user_js.read_text(encoding="utf-8", errors="replace") if user_js.is_file() else ""
    lines = existing.splitlines()
    changed = not user_js.is_file()
    for pref, value in REQUIRED_PREFS:
        changed = _upsert_pref_line(lines, pref, value) or changed
    if changed:
        atomic_write_text(user_js, ("\n".join(lines) + "\n") if lines else "")


def _link_profile(prof: Path, src_dir: Path, theme_dir: Path) -> None:
    chrome = prof / "chrome"
    chrome.mkdir(parents=True, exist_ok=True)
    pairs: tuple[tuple[Path, Path], ...] = (
        (src_dir / "userChrome.css", chrome / "userChrome.css"),
        (src_dir / "userContent.css", chrome / "userContent.css"),
        (theme_dir / "zen-palette.css", chrome / "dots-palette.css"),
        (theme_dir / "zen-sites.css", chrome / "dots-sites.css"),
        (theme_dir / "zen-desktop-theme.css", chrome / "dots-desktop-theme.css"),
    )
    for src, dst in pairs:
        _link_with_backup(src, dst)
    _ensure_user_prefs(prof / "user.js")


def _link_all_roots(roots: Sequence[Path], src_dir: Path, theme_dir: Path) -> int:
    linked = 0
    for root in roots:
        print(f"==> {root}")
        for raw_rel, prof in _profile_paths(root / "profiles.ini", root):
            if not prof.is_dir():
                print(f"   skip (missing): {raw_rel}")
                continue
            _link_profile(prof, src_dir, theme_dir)
            print(f"   linked  {raw_rel}")
            linked += 1
    return linked


def _print_no_roots() -> int:
    print("!! No Zen profiles.ini found. Checked:")
    print("     ~/.config/zen  ~/.zen-beta  ~/.zen  ~/.zen-twilight  flatpak  ~/.mozilla/zen")
    print("   Launch Zen once and quit it fully, then re-run.")
    print("   Or locate it yourself and pass it:")
    print("     find $HOME -maxdepth 5 -name profiles.ini")
    print("     ROOT=/that/dir zen-theme-link")
    return 1


def _run_link() -> int:
    roots = _discover_roots()
    if not roots:
        return _print_no_roots()
    linked = _link_all_roots(roots, _resolve_src_dir(), xdg_state_home() / "dots" / "theme")
    if linked == 0:
        print("!! profiles.ini found but no profile directories exist yet.")
        print("   Launch Zen once and quit it fully, then re-run.")
        return 1
    print()
    print("Linked " + str(linked) + " profile(s). Fully quit and relaunch Zen \u2014 chrome CSS is")
    print("read once at startup, so a window reload will not pick it up.")
    return 0


def run_zen_theme_link(argv: list[str]) -> int:
    cmd = parse_zen_cmd(argv)
    match cmd:
        case ZenHelpCmd():
            print(USAGE)
            return 0
        case ZenLinkCmd():
            return _run_link()
        case _ as unreachable:
            assert_never(unreachable)

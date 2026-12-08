"""Desktop application scanner for QuickShell's launcher (port of find-apps.sh)."""

from __future__ import annotations

import json
import os
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

USAGE = "usage: find-apps"

BLACKLIST = frozenset({
    "xfce4-about.desktop",
    "avahi-discover.desktop",
    "bssh.desktop",
    "bvnc.desktop",
    "qv4l2.desktop",
    "qvidcap.desktop",
    "lstopo.desktop",
    "uuctl.desktop",
    "codium.desktop",
    "xgps.desktop",
    "xgpsspeed.desktop",
})

WHITELIST = frozenset({
    "wallpaper.desktop",
    "theme.desktop",
    "powermenu.desktop",
})

ICON_EXTS = ("png", "svg", "xpm")
ICON_SIZES = ("64", "48", "128", "256", "32", "24", "22", "16", "512", "scalable")
ICON_SUBDIRS = ("apps", "actions", "status", "devices", "places", "panel", "mimetypes")


@dataclass(frozen=True, slots=True)
class ListAppsCmd:
    kind: Literal["list"] = "list"


@dataclass(frozen=True, slots=True)
class HelpAppsCmd:
    kind: Literal["help"] = "help"


type FindAppsCommand = ListAppsCmd | HelpAppsCmd


@dataclass(frozen=True, slots=True)
class DesktopFields:
    name: str
    comment: str
    icon: str
    exec_cmd: str
    wm_class: str


@dataclass(frozen=True, slots=True)
class IconContext:
    theme_bases: tuple[Path, ...]
    pixmap_dirs: tuple[Path, ...]


def _clean_text(raw: str) -> str:
    return raw.replace("\r", "").replace("\n", " ")


def _data_dirs() -> tuple[Path, ...]:
    home = Path.home()
    user = os.environ.get("USER") or ""
    default_xdg = (
        f"/etc/profiles/per-user/{user}/share:"
        "/run/current-system/sw/share:/usr/local/share:/usr/share"
    )
    raw_xdg = os.environ.get("XDG_DATA_DIRS") or default_xdg
    candidates = [
        str(home / ".local" / "share"),
        *raw_xdg.split(":"),
        f"/etc/profiles/per-user/{user}/share",
        "/run/current-system/sw/share",
        "/usr/share",
    ]
    seen: set[str] = set()
    ordered: list[Path] = []
    for entry in candidates:
        if entry and entry not in seen:
            seen.add(entry)
            ordered.append(Path(entry))
    return tuple(ordered)


def _app_search_paths(data_dirs: tuple[Path, ...]) -> tuple[Path, ...]:
    home = Path.home()
    paths = [d / "applications" for d in data_dirs]
    paths.append(home / ".local/share/flatpak/exports/share/applications")
    paths.append(Path("/var/lib/flatpak/exports/share/applications"))
    seen: set[Path] = set()
    unique: list[Path] = []
    for path in paths:
        if path not in seen and path.is_dir():
            seen.add(path)
            unique.append(path)
    return tuple(unique)


def _build_icon_context(data_dirs: tuple[Path, ...]) -> IconContext:
    papirus = [d / "icons" / "Papirus" for d in data_dirs if (d / "icons" / "Papirus").is_dir()]
    hicolor = [d / "icons" / "hicolor" for d in data_dirs if (d / "icons" / "hicolor").is_dir()]
    pixmaps = [d / "pixmaps" for d in data_dirs if (d / "pixmaps").is_dir()]
    return IconContext(theme_bases=tuple([*papirus, *hicolor]), pixmap_dirs=tuple(pixmaps))


def _search_size_ext(base: Path, size: str, ext: str, icon_name: str) -> str | None:
    size_dir = base / f"{size}x{size}"
    if size_dir.is_dir():
        for subdir in ICON_SUBDIRS:
            candidate = size_dir / subdir / f"{icon_name}.{ext}"
            if candidate.is_file():
                return str(candidate)
    scalable = base / "scalable" / "apps" / f"{icon_name}.{ext}"
    return str(scalable) if scalable.is_file() else None


def _search_theme_base(base: Path, icon_name: str) -> str | None:
    for size in ICON_SIZES:
        for ext in ICON_EXTS:
            found = _search_size_ext(base, size, ext, icon_name)
            if found is not None:
                return found
    return None


def _find_pixmap_icon(icon_name: str, pixmap_dirs: tuple[Path, ...]) -> str | None:
    for pix_dir in pixmap_dirs:
        for ext in ICON_EXTS:
            candidate = pix_dir / f"{icon_name}.{ext}"
            if candidate.is_file():
                return str(candidate)
    return None


def _find_icon(raw_icon: str, ctx: IconContext) -> str:
    icon_name = raw_icon.removeprefix("theme://")
    if not icon_name or icon_name.startswith("/"):
        return icon_name
    for base in ctx.theme_bases:
        found = _search_theme_base(base, icon_name)
        if found is not None:
            return found
    return _find_pixmap_icon(icon_name, ctx.pixmap_dirs) or icon_name


def _extract_entry_lines(path: Path) -> list[str]:
    try:
        raw_lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return []
    in_entry = False
    collected: list[str] = []
    for raw in raw_lines:
        line = raw.rstrip("\r")
        if line == "[Desktop Entry]":
            in_entry = True
        elif in_entry and line.startswith("[") and line.endswith("]"):
            break
        elif in_entry and "=" in line:
            collected.append(line)
    return collected


def _parse_desktop_entry(path: Path) -> DesktopFields | None:
    lines = _extract_entry_lines(path)
    if not lines:
        return None
    flags: dict[str, str] = {"NoDisplay": "", "Hidden": "", "Type": ""}
    firsts: dict[str, str] = {"Name": "", "Comment": "", "Icon": "", "Exec": "", "StartupWMClass": ""}
    for line in lines:
        key, _, val = line.partition("=")
        if key in flags:
            flags[key] = val
        elif key in firsts and not firsts[key]:
            firsts[key] = val
    hidden = flags["NoDisplay"] == "true" or flags["Hidden"] == "true"
    bad_type = bool(flags["Type"] and flags["Type"] != "Application")
    if hidden or bad_type or not firsts["Name"] or not firsts["Exec"]:
        return None
    return DesktopFields(
        name=firsts["Name"],
        comment=firsts["Comment"] or "Application",
        icon=firsts["Icon"],
        exec_cmd=firsts["Exec"],
        wm_class=firsts["StartupWMClass"],
    )


def _walk_desktop_files(root: Path) -> list[Path]:
    visited_dirs: set[tuple[int, int]] = set()
    found: list[Path] = []
    for cur_root, dirnames, filenames in os.walk(root, followlinks=True):
        try:
            st = os.stat(cur_root)
        except OSError:
            dirnames.clear()
            continue
        ident = (st.st_dev, st.st_ino)
        if ident in visited_dirs:
            dirnames.clear()
            continue
        visited_dirs.add(ident)
        base_path = Path(cur_root)
        for fname in filenames:
            if fname.endswith(".desktop") and (base_path / fname).is_file():
                found.append(base_path / fname)
    return found


def _format_app_json(fields: DesktopFields, icon_path: str, desktop_id: str) -> str:
    payload = {
        "name": _clean_text(fields.name),
        "comment": _clean_text(fields.comment),
        "icon": _clean_text(icon_path),
        "exec": _clean_text(fields.exec_cmd),
        "wmClass": _clean_text(fields.wm_class),
        "desktopId": _clean_text(desktop_id),
    }
    return json.dumps(payload, ensure_ascii=False, separators=(",", ":"))


def _is_allowed_basename(basename: str, seen_apps: set[str]) -> bool:
    if basename in seen_apps:
        return False
    seen_apps.add(basename)
    if basename in WHITELIST:
        return True
    return basename not in BLACKLIST


def _collect_app_lines() -> list[str]:
    data_dirs = _data_dirs()
    icon_ctx = _build_icon_context(data_dirs)
    icon_cache: dict[str, str] = {}
    seen_apps: set[str] = set()
    out_lines: set[str] = set()
    for search_dir in _app_search_paths(data_dirs):
        for desktop_file in _walk_desktop_files(search_dir):
            basename = desktop_file.name
            if not _is_allowed_basename(basename, seen_apps):
                continue
            fields = _parse_desktop_entry(desktop_file)
            if fields is None:
                continue
            icon_path = icon_cache.get(fields.icon)
            if icon_path is None:
                icon_path = _find_icon(fields.icon, icon_ctx)
                icon_cache[fields.icon] = icon_path
            out_lines.add(_format_app_json(fields, icon_path, basename))
    return sorted(out_lines)


def _parse_cmd(argv: list[str]) -> FindAppsCommand:
    if argv and argv[0] in ("-h", "--help"):
        return HelpAppsCmd()
    return ListAppsCmd()


def run_find_apps(argv: list[str]) -> int:
    cmd = _parse_cmd(argv)
    match cmd:
        case HelpAppsCmd():
            print(USAGE)
            return 0
        case ListAppsCmd():
            for line in _collect_app_lines():
                print(line)
            return 0
        case _ as unreachable:
            assert_never(unreachable)

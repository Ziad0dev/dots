"""Installed theme, icon, cursor, and font discovery for dots-appearance."""

from __future__ import annotations

import hashlib
import json
import os
import re
from pathlib import Path

from .common import JsonValue, atomic_write_text, parse_json, run_cmd, xdg_cache_home, xdg_config_home, xdg_data_home

WANT_ICONS: tuple[str, ...] = (
    "folder",
    "user-home",
    "utilities-terminal",
    "web-browser",
    "preferences-system",
    "multimedia-video-player",
    "text-x-generic",
)
ICON_PREVIEW_RE = re.compile(r"/(" + "|".join(WANT_ICONS) + r")\.(?:svg|png)$")
HIGH_RES_RE = re.compile(r"scalable|/48|@2x|/64")
JUNK_FONT_RE = re.compile(
    r"Material|Icons|Emoji|Symbols|SignWriting|Unifont|Font Awesome"
    r"|^Noto (?:Sans|Serif|Kufi|Naskh|Nastaliq|Rashi|Music|Znamenny|Traditional|Fangsong) (?!Mono$|Display$|CJK)"
)
PICKS: dict[str, tuple[str, ...]] = {
    "font": ("Inter Variable", "Atkinson Hyperlegible Next", "Lexend", "IBM Plex Sans", "Source Sans 3", "Noto Sans"),
    "mono": (
        "JetBrainsMono Nerd Font", "Iosevka Nerd Font", "SauceCodePro Nerd Font",
        "BlexMono Nerd Font", "CommitMono Nerd Font", "Atkinson Hyperlegible Mono", "Hack Nerd Font",
    ),
    "icons": (
        "candy-icons", "Papirus-Dark", "WhiteSur-dark", "Tela-circle-dark",
        "Colloid-Dark", "Papirus-Light", "Tela-circle-light",
    ),
    "cursor": (
        "Bibata-Modern-Classic", "Bibata-Modern-Ice", "phinger-cursors-dark",
        "phinger-cursors-light", "Sweet-cursors", "catppuccin-mocha-dark-cursors",
    ),
    "gtk": ("adw-gtk3-dark", "adw-gtk3", "Sweet-Dark-v40", "catppuccin-mocha-blue-standard", "Nordic", "Dracula"),
    "kvantum": ("KvGlass#", "Sweet", "Nordic", "Dracula", "catppuccin-mocha-blue"),
}


def _xdg_data_dirs() -> list[Path]:
    raw = os.environ.get("XDG_DATA_DIRS") or "/run/current-system/sw/share"
    return [Path(p) for p in raw.split(":") if p]


def _icon_dirs() -> list[Path]:
    return [Path.home() / ".icons", xdg_data_home() / "icons", *(d / "icons" for d in _xdg_data_dirs())]


def _themes_found() -> list[tuple[str, Path]]:
    seen: set[str] = set()
    found: list[tuple[str, Path]] = []
    for base in _icon_dirs():
        if not base.is_dir():
            continue
        for entry in sorted(base.iterdir(), key=lambda p: p.name.lower()):
            if not entry.is_dir() or entry.name in seen:
                continue
            if (entry / "index.theme").is_file() or (entry / "cursors").is_dir():
                seen.add(entry.name)
                found.append((entry.name, entry))
    return sorted(found, key=lambda pair: pair[0].lower())


def _index_field(index_file: Path, key: str) -> str:
    prefix = f"{key}="
    try:
        for line in index_file.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith(prefix):
                return line[len(prefix) :].strip()
    except OSError:
        return ""
    return ""


def _scan_icon_candidates(search_dirs: list[Path], own_prefix: str) -> list[tuple[int, str, str]]:
    hits: list[tuple[int, str, str]] = []
    for root in search_dirs:
        for dirpath, _dirs, files in os.walk(root, followlinks=True):
            for fname in files:
                if not fname.endswith((".svg", ".png")):
                    continue
                full = f"{dirpath}/{fname}"
                match = ICON_PREVIEW_RE.search(full)
                if match is None:
                    continue
                score = (0 if HIGH_RES_RE.search(full) else 1) + (0 if full.startswith(own_prefix) else 2)
                hits.append((score, match.group(1), full))
    hits.sort(key=lambda item: (item[0], item[2]))
    return hits


def _read_cached_previews(cache_file: Path) -> list[str] | None:
    if not (cache_file.is_file() and cache_file.stat().st_size > 0):
        return None
    try:
        loaded = parse_json(cache_file.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    return [x for x in loaded if isinstance(x, str)] if isinstance(loaded, list) else None


def _theme_previews(theme_dir: Path) -> list[str]:
    try:
        mtime = int(theme_dir.stat().st_mtime)
    except OSError:
        mtime = 0
    key = hashlib.md5(f"{theme_dir}:{mtime}".encode(), usedforsecurity=False).hexdigest()[:16]
    cache_file = xdg_cache_home() / "dots-appearance" / f"{key}.json"
    if (cached := _read_cached_previews(cache_file)) is not None:
        return cached
    search = [theme_dir]
    inherits = _index_field(theme_dir / "index.theme", "Inherits").split(",", 1)[0].strip()
    if inherits and (theme_dir.parent / inherits).is_dir():
        search.append(theme_dir.parent / inherits)
    best: dict[str, str] = {}
    for _score, icon_name, full in _scan_icon_candidates(search, f"{theme_dir}/"):
        best.setdefault(icon_name, full)
    result = [best[name] for name in WANT_ICONS if name in best]
    atomic_write_text(cache_file, json.dumps(result, separators=(",", ":")) + "\n")
    return result


def _scan_named_subdirs(bases: list[Path], marker: str, *, is_dir: bool) -> list[str]:
    seen: set[str] = set()
    for base in bases:
        if not base.is_dir():
            continue
        for entry in base.iterdir():
            if not entry.is_dir() or entry.name in seen:
                continue
            ok = (entry / marker).is_dir() if is_dir else any(entry.glob(marker))
            if ok:
                seen.add(entry.name)
    return sorted(seen, key=str.lower)


def _fc_families(patterns: tuple[str, ...]) -> list[str]:
    seen: dict[str, str] = {}
    for pat in patterns:
        cmd = ["fc-list", pat, "--format", "%{family[0]}\n"] if pat else ["fc-list", "--format", "%{family[0]}\n"]
        res = run_cmd(cmd, check=False)
        for line in res.stdout.splitlines():
            fam = line.strip()
            if fam and not JUNK_FONT_RE.search(fam):
                seen.setdefault(fam.lower(), fam)
    return sorted(seen.values(), key=str.lower)


def _filter_picks(key: str, installed: set[str]) -> list[JsonValue]:
    return [name for name in PICKS[key] if name in installed]


def build_lists_payload() -> dict[str, JsonValue]:
    gtk = _scan_named_subdirs(
        [Path.home() / ".themes", xdg_data_home() / "themes", *(d / "themes" for d in _xdg_data_dirs())],
        "gtk-3.0",
        is_dir=True,
    )
    kvantum = _scan_named_subdirs(
        [xdg_config_home() / "Kvantum", *(d / "Kvantum" for d in _xdg_data_dirs())],
        "*.kvconfig",
        is_dir=False,
    )
    icons: list[JsonValue] = []
    icon_ids: set[str] = set()
    cursors: list[str] = []
    for name, tdir in _themes_found():
        if (tdir / "cursors").is_dir():
            cursors.append(name)
        idx = tdir / "index.theme"
        if not idx.is_file() or name in ("default", "hicolor", "locolor") or not _index_field(idx, "Directories"):
            continue
        label = _index_field(idx, "Name") or name
        icon_ids.add(name)
        icons.append({"id": name, "name": label, "previews": list[JsonValue](_theme_previews(tdir))})
    cursors_sorted = sorted(cursors, key=str.lower)
    fonts = _fc_families(("",))
    monos = _fc_families((":spacing=100", ":spacing=90"))
    return {
        "gtk": list[JsonValue](gtk),
        "kvantum": list[JsonValue](kvantum),
        "icons": icons,
        "cursors": list[JsonValue](cursors_sorted),
        "fonts": list[JsonValue](fonts),
        "monos": list[JsonValue](monos),
        "picks": {
            "font": _filter_picks("font", set(fonts)),
            "mono": _filter_picks("mono", set(monos)),
            "icons": _filter_picks("icons", icon_ids),
            "cursor": _filter_picks("cursor", set(cursors_sorted)),
            "gtk": _filter_picks("gtk", set(gtk)),
            "kvantum": _filter_picks("kvantum", set(kvantum)),
        },
    }

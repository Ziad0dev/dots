"""Palette parsing, color math, style.conf validation, and theme discovery for themectl."""

from __future__ import annotations

import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path

from .common import die, dots_dir, xdg_data_home, xdg_state_home

PALETTE_KEYS: tuple[str, ...] = (
    "background", "foreground", "cursor", "accent", "selection_foreground", "selection_background",
    "color0", "color1", "color2", "color3", "color4", "color5", "color6", "color7",
    "color8", "color9", "color10", "color11", "color12", "color13", "color14", "color15",
    "bg", "fg",
    "base00", "base01", "base02", "base03", "base04", "base05", "base06", "base07",
    "base08", "base09", "base0A", "base0B", "base0C", "base0D", "base0E", "base0F",
    "red", "green", "yellow", "blue", "magenta", "cyan", "pink",
)
PALETTE_ALLOWED: frozenset[str] = frozenset((*PALETTE_KEYS, "border"))
DERIVED_KEYS: tuple[str, ...] = ("dim", "muted", "surface", "accent_dim", "accent_container")
STYLE_INT: frozenset[str] = frozenset({
    "gaps_in", "gaps_out", "gaps_workspaces", "border_size", "rounding",
    "shadow_range", "shadow_power", "blur_size", "blur_passes",
})
STYLE_FLOAT: frozenset[str] = frozenset({"rounding_power", "active_opacity", "inactive_opacity", "dim_strength"})
STYLE_BOOL: frozenset[str] = frozenset({"shadow", "blur", "dim_inactive"})
STYLE_COLOR: frozenset[str] = frozenset({"shadow_color"})

NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")
HEX6_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
PALETTE_LINE_RE = re.compile(r'^\s*([A-Za-z0-9_]+)="(#[0-9a-fA-F]{6})"\s*(?:#.*)?$')
STYLE_LINE_RE = re.compile(r"^\s*([A-Za-z_]+)\s*=\s*([^\s]+)(?:\s+#.*)?\s*$")
INT_RE = re.compile(r"^[0-9]{1,3}$")
FLOAT_RE = re.compile(r"^[0-9]{1,2}(?:\.[0-9]{1,3})?$")
RGBA_RE = re.compile(r"^#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?$")
WP_EXTS: tuple[str, ...] = ("jpg", "jpeg", "png", "webp")
INTRO_EXTS: tuple[str, ...] = ("mp4", "webm", "mkv", "mov", "m4v")


@dataclass(frozen=True, slots=True)
class ThemePaths:
    dots: Path
    themes: Path
    templates: Path
    state: Path
    current: Path
    auto: Path


def load_paths() -> ThemePaths:
    root = dots_dir()
    themes = root / "config" / "themes"
    state = xdg_state_home() / "dots" / "theme"
    return ThemePaths(
        dots=root,
        themes=themes,
        templates=themes / "_templates",
        state=state,
        current=state / "current",
        auto=xdg_state_home() / "dots" / "theme-auto",
    )


def scheme_of(hex_color: str) -> str:
    h = hex_color.lstrip("#")
    if len(h) >= 6 and all(c in "0123456789abcdefABCDEF" for c in h[:6]):
        luma = (int(h[0:2], 16) * 299 + int(h[2:4], 16) * 587 + int(h[4:6], 16) * 114) // 1000
        return "light" if luma > 140 else "dark"
    return "dark"


def mix(hex_a: str, hex_b: str, weight: int) -> str:
    a, b = hex_a.lstrip("#"), hex_b.lstrip("#")
    parts = [
        f"{(int(a[i : i + 2], 16) * (100 - weight) + int(b[i : i + 2], 16) * weight) // 100:02x}"
        for i in (0, 2, 4)
    ]
    return "#" + "".join(parts)


def validate_name(name: str) -> bool:
    if name in ("", ".", "..", "_templates"):
        return False
    return bool(NAME_RE.fullmatch(name))


def theme_dir(paths: ThemePaths, name: str) -> Path:
    if not validate_name(name):
        die(f"invalid theme name: {name}")
    return paths.auto if name == "auto" else (paths.themes / name)


def palette_file(paths: ThemePaths, name: str) -> Path | None:
    if not validate_name(name):
        return None
    base = theme_dir(paths, name)
    for fname in ("colors.sh", "theme.sh"):
        cand = base / fname
        if cand.is_file():
            return cand
    return None


def _check_palette_keys(parsed: dict[str, str], name: str) -> None:
    bad = [k for k in PALETTE_KEYS if not HEX6_RE.fullmatch(parsed.get(k, ""))]
    if "border" in parsed and not HEX6_RE.fullmatch(parsed["border"]):
        bad.append("border")
    if bad:
        die(f"theme '{name}' has missing or invalid colour keys: {' '.join(bad)}")


def validate_and_parse_palette(pal: Path, name: str) -> dict[str, str]:
    parsed: dict[str, str] = {}
    for line in pal.read_text(encoding="utf-8", errors="replace").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        match = PALETTE_LINE_RE.match(line)
        if match is None:
            die(f"theme '{name}' has unsafe or malformed lines in {pal} (only key=\"#rrggbb\" lines)")
        key, val = match.group(1), match.group(2)
        if key not in PALETTE_ALLOWED:
            die(f"theme '{name}' sets '{key}', which isn't a palette key ({pal})")
        parsed[key] = val
    _check_palette_keys(parsed, name)
    return parsed


def _glass_vars(background: str) -> dict[str, str]:
    glass_file = xdg_state_home() / "dots" / "hypr" / "glass"
    first = glass_file.read_text(encoding="utf-8", errors="replace").splitlines()[:1] if glass_file.is_file() else []
    if first and first[0] == "on":
        return {
            "glass_window": "0.55", "glass_view": "0.15", "glass_bar": "0.3",
            "glass_dialog": "0.7", "glass_chrome": "55%", "glass_term": "0.55",
            "glass_page": "40%", "glass_fill": "transparent", "glass_raise": "45%",
            "glass_menu": "0.4", "glass_menu_pct": "40%", "glass_hex": "80",
        }
    return {
        "glass_window": "0.85", "glass_view": "0.35", "glass_bar": "0.6",
        "glass_dialog": "0.85", "glass_chrome": "85%", "glass_term": "0.85",
        "glass_page": "100%", "glass_fill": background, "glass_raise": "100%",
        "glass_menu": "0.62", "glass_menu_pct": "62%", "glass_hex": "d9",
    }


def build_template_vars(pal_map: dict[str, str]) -> dict[str, str]:
    bg, fg, acc = pal_map["background"], pal_map["foreground"], pal_map["accent"]
    vals = dict(pal_map)
    vals["dim"] = mix(fg, bg, 35)
    vals["muted"] = mix(fg, bg, 60)
    vals["surface"] = mix(bg, fg, 8)
    vals["accent_dim"] = mix(acc, bg, 25)
    vals["accent_container"] = mix(acc, bg, 72)
    c0 = pal_map["color0"].lstrip("#")
    if "border" in pal_map:
        bd = pal_map["border"].lstrip("#")
        vals["border_colors"] = f'"rgb({c0})", "rgb({bd})", "rgb({c0})"'
    else:
        c1 = pal_map["color1"].lstrip("#")
        vals["border_colors"] = f'"rgb({c0})", "rgb({c1})"'
    for k in (*PALETTE_KEYS, *DERIVED_KEYS):
        h = vals[k].lstrip("#")
        vals[f"{k}_hex"] = h
        r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
        vals[f"{k}_rgb"] = f"{r} {g} {b}"
        vals[f"{k}_rgb_csv"] = f"{r}, {g}, {b}"
    scheme = scheme_of(bg)
    vals["scheme"] = scheme
    vals["is_dark"] = "true" if scheme == "dark" else "false"
    vals.update(_glass_vars(bg))
    return vals


def style_check(key: str, val: str) -> bool:
    if key in STYLE_INT:
        return bool(INT_RE.fullmatch(val))
    if key in STYLE_FLOAT:
        return bool(FLOAT_RE.fullmatch(val))
    if key in STYLE_BOOL:
        return val in ("on", "off")
    return bool(RGBA_RE.fullmatch(val)) if key in STYLE_COLOR else False


def style_read(style_path: Path, *, strict: bool = False) -> list[tuple[str, str]]:
    if not style_path.is_file():
        return []
    rows: list[tuple[str, str]] = []
    for raw in style_path.read_text(encoding="utf-8", errors="replace").splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        match = STYLE_LINE_RE.match(raw)
        ok = match is not None and style_check(match.group(1), match.group(2))
        if not ok or match is None:
            if strict:
                die(f"bad line in {style_path}: {stripped}")
            print(f"themectl: warning: skipping {stripped} in {style_path}", file=sys.stderr)
            continue
        rows.append((match.group(1), match.group(2)))
    return rows


def list_themes(paths: ThemePaths) -> list[str]:
    names: list[str] = []
    if paths.themes.is_dir():
        for entry in sorted(paths.themes.iterdir(), key=lambda p: p.name):
            if entry.is_dir() and entry.name != "_templates" and palette_file(paths, entry.name) is not None:
                names.append(entry.name)
    names.append("auto")
    return names


def current_theme(paths: ThemePaths) -> str:
    if paths.current.is_file():
        text = paths.current.read_text(encoding="utf-8", errors="replace").strip()
        if text:
            return text
    themes = list_themes(paths)
    return themes[0] if themes else "auto"


def theme_wallpaper(paths: ThemePaths, name: str) -> Path | None:
    tdir = theme_dir(paths, name)
    override_base = xdg_data_home() / "dots" / "wallpapers" / name
    candidates = [
        *(Path(f"{override_base}.{ext}") for ext in WP_EXTS),
        *(tdir / f"wallpaper.{ext}" for ext in WP_EXTS),
    ]
    return next((p for p in candidates if p.is_file()), None)


def theme_intro(paths: ThemePaths, name: str) -> Path | None:
    bases = (theme_dir(paths, name) / "intro", xdg_data_home() / "dots" / "intros" / name)
    for base in bases:
        for ext in INTRO_EXTS:
            cand = Path(f"{base}.{ext}")
            if cand.is_file():
                return cand.resolve()
    return None


def relink(target: Path, link_path: Path) -> None:
    if not link_path.is_symlink() and link_path.exists():
        import shutil
        if link_path.is_dir():
            shutil.rmtree(link_path)
        else:
            link_path.unlink()
    link_path.parent.mkdir(parents=True, exist_ok=True)
    if link_path.is_symlink():
        link_path.unlink()
    os.symlink(str(target), link_path)

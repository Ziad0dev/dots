"""App-specific compat hooks, matugen auto palette generation, and live app reloads for themectl."""

from __future__ import annotations

import contextlib
import json
import os
import re
import shutil
import signal
from pathlib import Path

from .common import JsonValue, atomic_write_text, die, parse_json, run_cmd, which, xdg_config_home, xdg_data_home
from .themectl_palette import ThemePaths, relink, scheme_of

SCHEME_CSS_RE = re.compile(r"^\s*--dots-color-scheme:\s*([a-z]+);", re.MULTILINE)
MOZ_DOC_RE = re.compile(r'domain\("[^"]+"\)|url-prefix\("https?://[^"]+"\)')
EDITOR_BG_RE = re.compile(r'^\s*"editor\.background":\s*"#([0-9a-fA-F]{6})"', re.MULTILINE)
HEX6_LINE_RE = re.compile(r'^[A-Za-z0-9_]+="#[0-9a-fA-F]{6}"$')

MATUGEN_MAP: tuple[tuple[str, str, str], ...] = (
    ("background", "colors", "surface"), ("foreground", "colors", "on_surface"),
    ("cursor", "colors", "primary"), ("accent", "colors", "primary"),
    ("selection_foreground", "colors", "on_primary_container"),
    ("selection_background", "colors", "primary_container"),
    ("color0", "colors", "surface_container"), ("color1", "colors", "error"),
    ("color2", "base16", "base0b"), ("color3", "base16", "base0a"),
    ("color4", "base16", "base0d"), ("color5", "base16", "base0e"),
    ("color6", "base16", "base0c"), ("color7", "colors", "on_surface_variant"),
    ("color8", "colors", "outline"), ("color9", "colors", "error"),
    ("color10", "base16", "base0b"), ("color11", "base16", "base0a"),
    ("color12", "base16", "base0d"), ("color13", "base16", "base0e"),
    ("color14", "base16", "base0c"), ("color15", "colors", "on_surface"),
    ("bg", "colors", "surface"), ("fg", "colors", "on_surface"),
    ("base00", "colors", "surface"), ("base01", "colors", "surface_container_low"),
    ("base02", "colors", "surface_container_high"), ("base03", "colors", "outline_variant"),
    ("base04", "colors", "on_surface_variant"), ("base05", "colors", "on_surface"),
    ("base06", "colors", "on_primary_container"), ("base07", "colors", "inverse_surface"),
    ("base08", "base16", "base08"), ("base09", "base16", "base09"),
    ("base0A", "base16", "base0a"), ("base0B", "base16", "base0b"),
    ("base0C", "base16", "base0c"), ("base0D", "base16", "base0d"),
    ("base0E", "base16", "base0e"), ("base0F", "base16", "base0f"),
    ("red", "colors", "error"), ("green", "base16", "base0b"),
    ("yellow", "base16", "base0a"), ("blue", "base16", "base0d"),
    ("magenta", "base16", "base0e"), ("cyan", "base16", "base0c"),
    ("pink", "colors", "tertiary"),
)


def calibre_compat(paths: ThemePaths) -> None:
    out = paths.state / "calibre.json"
    cfg = xdg_config_home() / "calibre" / "gui.json"
    if not out.is_file() or (which("calibre") is None and not cfg.parent.is_dir()):
        return
    if which("pgrep") is not None and run_cmd(["pgrep", "-f", r"calibre-parallel|bin/\.?calibre($| )"], check=False).code == 0:
        return
    cfg.parent.mkdir(parents=True, exist_ok=True)
    backup = Path(f"{cfg}.dots-backup")
    if cfg.is_file() and not backup.exists():
        with contextlib.suppress(OSError):
            shutil.copy2(cfg, backup)
    try:
        pal = parse_json(out.read_text(encoding="utf-8"))
        gui = parse_json(cfg.read_text(encoding="utf-8")) if (cfg.is_file() and cfg.stat().st_size > 0) else {}
    except (OSError, json.JSONDecodeError):
        return
    if not isinstance(gui, dict):
        gui = {}
    dark_pals = gui.get("dark_palettes")
    merged = dict(dark_pals) if isinstance(dark_pals, dict) else {}
    merged["dots"] = pal
    gui["color_palette"] = "dark"
    gui["dark_palette_name"] = "dots"
    gui["dark_palettes"] = merged
    atomic_write_text(cfg, json.dumps(gui, indent=2) + "\n")


def _strip_gtk3_only(css: str) -> str:
    out: list[str] = []
    skip = False
    for line in css.splitlines():
        if "gtk3-only:begin" in line:
            skip = True
        if not skip:
            out.append(line)
        if "gtk3-only:end" in line:
            skip = False
    return "\n".join(out) + ("\n" if css.endswith("\n") else "")


def gtk_compat(paths: ThemePaths) -> None:
    zen_css = paths.state / "zen-palette.css"
    if zen_css.is_file() and which("dconf") is not None:
        m = SCHEME_CSS_RE.search(zen_css.read_text(encoding="utf-8", errors="replace"))
        if m:
            run_cmd(["dconf", "write", "/org/gnome/desktop/interface/color-scheme", f"'prefer-{m.group(1)}'"], check=False)
    out = paths.state / "gtk.css"
    if not out.is_file():
        return
    text = out.read_text(encoding="utf-8", errors="replace")
    cfg = xdg_config_home()
    atomic_write_text(cfg / "gtk-3.0" / "gtk.css", text)
    atomic_write_text(cfg / "gtk-4.0" / "gtk.css", _strip_gtk3_only(text))


def _collect_moz_docs(css_files: list[Path]) -> list[str]:
    docs: set[str] = set()
    for fpath in css_files:
        for line in fpath.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.lstrip().startswith("@-moz-document"):
                docs.update(MOZ_DOC_RE.findall(line))
    return sorted(docs)


def zen_compat(paths: ThemePaths) -> None:
    sites_dir = paths.dots / "config" / "zen" / "sites"
    if not sites_dir.is_dir():
        return
    css_files = sorted(p for p in sites_dir.glob("*.css") if p.is_file())
    docs = _collect_moz_docs(css_files)
    chunks: list[str] = []
    glass_css = paths.state / "zen-glass.css"
    if glass_css.is_file():
        chunks.append(glass_css.read_text(encoding="utf-8", errors="replace"))
    if docs:
        chunks.append(f"@-moz-document {', '.join(docs)} {{\n  html {{ background-color: var(--dots-page, var(--dots-background)) !important; }}\n}}\n\n")
    chunks.extend(f.read_text(encoding="utf-8", errors="replace") for f in css_files)
    atomic_write_text(paths.state / "zen-sites.css", "".join(chunks))


def vscode_compat(paths: ThemePaths) -> None:
    out = paths.state / "vscode-theme.json"
    ext_root = Path.home() / ".vscode-oss"
    if not out.is_file() or (which("codium") is None and not ext_root.is_dir()):
        return
    text = out.read_text(encoding="utf-8", errors="replace")
    m = EDITOR_BG_RE.search(text)
    is_light = m is not None and scheme_of(m.group(1)) == "light"
    ui_theme, theme_type = ("vs", "light") if is_light else ("vs-dark", "dark")
    updated = re.sub(r'^  "type": "[a-z]*"', f'  "type": "{theme_type}"', text, count=1, flags=re.MULTILINE)
    atomic_write_text(out, updated)
    ext = ext_root / "extensions" / "dots.dots-theme-1.0.0"
    pkg_json = {
        "name": "dots-theme", "displayName": "Dots", "publisher": "dots", "version": "1.0.0",
        "engines": {"vscode": "^1.60.0"}, "categories": ["Themes"],
        "contributes": {"themes": [{"label": "Dots", "uiTheme": ui_theme, "path": "./themes/dots.json"}]},
    }
    atomic_write_text(ext / "package.json", json.dumps(pkg_json, indent=2) + "\n")
    relink(out, ext / "themes" / "dots.json")
    settings = xdg_config_home() / "VSCodium" / "User" / "settings.json"
    try:
        data = parse_json(settings.read_text(encoding="utf-8")) if (settings.is_file() and settings.stat().st_size > 0) else {}
    except (OSError, json.JSONDecodeError):
        return
    if isinstance(data, dict) and "workbench.colorTheme" not in data:
        data["workbench.colorTheme"] = "Dots"
        atomic_write_text(settings, json.dumps(data, indent=2) + "\n")


def _extract_matugen_color(root: JsonValue, section: str, key: str) -> str:
    if not isinstance(root, dict):
        return ""
    sec = root.get(section)
    entry = sec.get(key) if isinstance(sec, dict) else None
    default = entry.get("default") if isinstance(entry, dict) else None
    color = default.get("color") if isinstance(default, dict) else None
    return color[:7] if isinstance(color, str) else ""


def _resolve_auto_sample(wp_arg: str) -> str:
    wp = wp_arg
    if not wp and which("dots-current-wallpaper") is not None:
        wp = run_cmd(["dots-current-wallpaper"], check=False).stdout.strip()
    if not wp or not Path(wp).is_file():
        die("auto: no wallpaper to sample")
    still_helper = Path(os.environ.get("DOTS_SHELL_PATH") or (Path.home() / ".config" / "quickshell" / "rise")) / "ext" / "scripts" / "wallpaper-still"
    if still_helper.is_file() and os.access(still_helper, os.X_OK):
        sres = run_cmd([str(still_helper), wp], check=False)
        if sres.code == 0 and sres.stdout.strip():
            return sres.stdout.strip().splitlines()[0]
    return wp


def gen_auto(paths: ThemePaths, wp_arg: str) -> None:
    wp = _resolve_auto_sample(wp_arg)
    res = run_cmd(["matugen", "image", wp, "--json", "hex", "--dry-run", "--source-color-index", "0", "--mode", "dark"], check=False)
    if res.code != 0:
        die(f"auto: matugen failed on {wp}")
    try:
        parsed = parse_json(res.stdout)
    except json.JSONDecodeError:
        die("auto: matugen output was not valid JSON")
    lines = [f'{k}="{_extract_matugen_color(parsed, sec, mk)}"' for k, sec, mk in MATUGEN_MAP]
    if len(lines) != 47 or any(not HEX6_LINE_RE.fullmatch(ln) for ln in lines):
        die("auto: matugen output was missing colours")
    atomic_write_text(paths.auto / "colors.sh", "\n".join(lines) + "\n")


def _reload_ghostty() -> None:
    res = run_cmd(["ps", "-u", str(os.getuid()), "-o", "pid=,etimes=,comm="], check=False)
    for line in res.stdout.splitlines():
        parts = line.split(None, 2)
        if len(parts) == 3 and "ghostty" in parts[2] and parts[0].isdigit() and parts[1].isdigit() and int(parts[1]) >= 3:
            with contextlib.suppress(OSError):
                os.kill(int(parts[0]), signal.SIGUSR2)


def _bump_gtk_and_links() -> None:
    if which("dconf") is not None:
        key = "/org/gnome/desktop/interface/gtk-theme"
        cur = run_cmd(["dconf", "read", key], check=False).stdout.strip()
        if cur:
            run_cmd(["dconf", "write", key, "''"], check=False)
            run_cmd(["dconf", "write", key, cur], check=False)
    links = [
        xdg_config_home() / "Vencord" / "themes" / "dots.css",
        xdg_data_home() / "discord-phoenix" / "sunbird" / "themes" / "dots.theme.css",
        *Path.home().glob("Documents/*/.obsidian/snippets/dots-theme.css"),
    ]
    for link in links:
        if link.is_symlink():
            with contextlib.suppress(OSError):
                os.utime(link, None, follow_symlinks=False)


def reload_apps(paths: ThemePaths) -> None:
    _reload_ghostty()
    _bump_gtk_and_links()
    for prog, cmd in (
        ("qs", ["qs", "-c", "rise", "ipc", "call", "theme", "reload"]),
        ("pkill", ["pkill", "-USR2", "-x", "btop"]),
        ("hyprctl", ["hyprctl", "reload"]),
        ("systemctl", ["systemctl", "--user", "try-restart", "swayosd.service"]),
    ):
        if which(prog) is not None:
            run_cmd(cmd, check=False)
    if which("tmux") is not None and run_cmd(["tmux", "info"], check=False).code == 0:
        run_cmd(["tmux", "source-file", "-q", str(paths.state / "tmux.conf")], check=False)

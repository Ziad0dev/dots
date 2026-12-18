"""Template rendering and core desktop compat writers for themectl."""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import re
import shutil
import sys
import time
from pathlib import Path

from .common import atomic_write_text, die, run_cmd, which, xdg_config_home, xdg_state_home
from .themectl_palette import (
    ThemePaths,
    build_template_vars,
    palette_file,
    relink,
    style_read,
    theme_dir,
    theme_wallpaper,
    validate_and_parse_palette,
)

TOKEN_RE = re.compile(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}")
KDE_SKIP_RE = re.compile(r"^\[(?:Colors:[A-Za-z]+(?:\]\[[A-Za-z]+)?|WM)\]$")
GENERAL_STYLE_KEYS: frozenset[str] = frozenset({"gaps_in", "gaps_out", "gaps_workspaces", "border_size"})
DECO_STYLE_KEYS: frozenset[str] = frozenset({
    "rounding", "rounding_power", "active_opacity", "inactive_opacity", "dim_inactive", "dim_strength",
})


def _render_one_template(tpl: Path, state: Path, variables: dict[str, str]) -> None:
    out = state / tpl.name.removesuffix(".in")
    raw = tpl.read_text(encoding="utf-8", errors="replace")
    rendered = TOKEN_RE.sub(lambda m: variables.get(m.group(1), m.group(0)), raw)
    atomic_write_text(out, rendered)
    leftovers = TOKEN_RE.findall(rendered)
    if leftovers:
        print(f"themectl: warning: unsubstituted tokens remain in {out}", file=sys.stderr)
        for tok in leftovers[:5]:
            print(f"  ${{{tok}}}", file=sys.stderr)


def render_all(paths: ThemePaths, name: str) -> None:
    pal = palette_file(paths, name)
    if pal is None:
        die(f"no colors.sh or theme.sh in theme '{name}'")
    variables = build_template_vars(validate_and_parse_palette(pal, name))
    paths.state.mkdir(parents=True, exist_ok=True)
    if not paths.templates.is_dir():
        return
    for tpl in sorted(paths.templates.glob("*.in")):
        if tpl.is_file():
            _render_one_template(tpl, paths.state, variables)


def _format_style_entry(key: str, val: str, buckets: dict[str, list[str]]) -> None:
    v = "true" if val == "on" else ("false" if val == "off" else val)
    if key in GENERAL_STYLE_KEYS:
        buckets["general"].append(f" {key} = {v},")
    elif key in DECO_STYLE_KEYS:
        buckets["deco"].append(f" {key} = {v},")
    elif key == "shadow_color":
        col = v.lstrip("#")
        col = f"{col}ff" if len(col) == 6 else col
        buckets["shadow"].append(f' color = "rgba({col})",')
    else:
        sub_map = {
            "shadow": ("shadow", "enabled"), "shadow_range": ("shadow", "range"),
            "shadow_power": ("shadow", "render_power"), "blur": ("blur", "enabled"),
            "blur_size": ("blur", "size"), "blur_passes": ("blur", "passes"),
        }
        if key in sub_map:
            bname, field = sub_map[key]
            buckets[bname].append(f" {field} = {v},")


def render_style(paths: ThemePaths, name: str) -> None:
    tdir = theme_dir(paths, name)
    buckets: dict[str, list[str]] = {"general": [], "deco": [], "shadow": [], "blur": []}
    for k, v in style_read(tdir / "style.conf"):
        _format_style_entry(k, v, buckets)
    if buckets["shadow"]:
        buckets["deco"].append(f" shadow = {{{''.join(buckets['shadow'])} }},")
    if buckets["blur"]:
        buckets["deco"].append(f" blur = {{{''.join(buckets['blur'])} }},")
    general_str, deco_str = "".join(buckets["general"]), "".join(buckets["deco"])
    lines = [f"-- rendered by themectl from {name}/style.conf; edit that, not this"]
    if general_str or deco_str:
        lines.append(f"hl.config({{ general = {{{general_str} }}, decoration = {{{deco_str} }} }})")
    atomic_write_text(paths.state / "hypr-style.lua", "\n".join(lines) + "\n")


def _current_wallpaper_cmd() -> Path | None:
    if which("dots-current-wallpaper") is None:
        return None
    res = run_cmd(["dots-current-wallpaper"], check=False)
    out = res.stdout.strip()
    return Path(out) if (res.code == 0 and out) else None


def shell_compat(paths: ThemePaths, current: str, *, keep_wallpaper: bool) -> None:
    pal = palette_file(paths, current)
    if pal is None:
        return
    root = xdg_state_home() / "dots" / "shell" / "current"
    theme_sub = root / "theme"
    theme_sub.mkdir(parents=True, exist_ok=True)
    atomic_write_text(root / "theme.name", f"{current}\n")
    relink(pal, theme_sub / "colors.sh")
    relink(Path.home() / "Pictures" / "wallpapers", theme_sub / "backgrounds")
    tdir = theme_dir(paths, current)
    for pname in ("preview.png", "preview.jpg"):
        if (tdir / pname).is_file():
            relink(tdir / pname, theme_sub / "preview.png")
            break
    wp = None if keep_wallpaper else theme_wallpaper(paths, current)
    if wp is None:
        wp = _current_wallpaper_cmd()
    if wp is not None:
        relink(wp, root / "background")


def greeter_compat(paths: ThemePaths, name: str) -> None:
    greeter = Path("/var/lib/dots-theme")
    if not os.access(greeter, os.W_OK):
        return
    pal = palette_file(paths, name)
    if pal is None:
        return
    pal_map = validate_and_parse_palette(pal, name)
    lock_path = xdg_state_home() / "dots" / "greeter.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with lock_path.open("a+", encoding="utf-8") as fh:
        deadline = time.monotonic() + 30.0
        while True:
            try:
                fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    return
                time.sleep(0.05)
        wp = f"file://{greeter}/wallpaper.jpg" if (greeter / "wallpaper.jpg").is_file() else ""
        payload = {
            "background": pal_map["background"], "foreground": pal_map["foreground"],
            "accent": pal_map["accent"], "error": pal_map["red"], "warn": pal_map["yellow"],
            "wallpaper": wp,
        }
        atomic_write_text(greeter / "greeter.json", json.dumps(payload, separators=(",", ":")) + "\n")


def _parse_kv_overrides(path: Path) -> tuple[list[str], dict[str, dict[str, str]]]:
    order: list[str] = []
    sections: dict[str, dict[str, str]] = {}
    cur = ""
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("[") and line.endswith("]"):
            cur = line
            if cur not in sections:
                order.append(cur)
                sections[cur] = {}
        elif cur and line and line[0] not in "#;" and "=" in line:
            k = line.split("=", 1)[0]
            sections[cur][k] = line
    return order, sections


def _flush_kv_section(
    cur: str,
    ov: dict[str, dict[str, str]],
    done: set[tuple[str, str]],
    emitted: set[str],
    result: list[str],
) -> None:
    if cur in ov:
        result.extend(v for k, v in ov[cur].items() if (cur, k) not in done)
        emitted.add(cur)


def _merge_kvantum(base_lines: list[str], order: list[str], ov: dict[str, dict[str, str]]) -> list[str]:
    emitted: set[str] = set()
    done: set[tuple[str, str]] = set()
    result: list[str] = []
    cur = ""
    for line in base_lines:
        if line.startswith("[") and line.endswith("]"):
            _flush_kv_section(cur, ov, done, emitted, result)
            cur = line
            result.append(line)
        elif line and line[0] not in "#;" and "=" in line and cur in ov and (k := line.split("=", 1)[0]) in ov[cur]:
            result.append(ov[cur][k])
            done.add((cur, k))
        else:
            result.append(line)
    _flush_kv_section(cur, ov, done, emitted, result)
    for sec in order:
        if sec not in emitted:
            result.extend(["", sec, *ov[sec].values()])
    return result


def kvantum_compat(paths: ThemePaths) -> None:
    out = paths.state / "kvantum.kvconfig"
    base = xdg_config_home() / "Kvantum" / "KvGlass" / "KvGlass.kvconfig"
    if not (out.is_file() and base.is_file()):
        return
    order, ov = _parse_kv_overrides(out)
    base_lines = base.read_text(encoding="utf-8", errors="replace").splitlines()
    full = paths.state / "kvantum-full.kvconfig"
    atomic_write_text(full, "\n".join(_merge_kvantum(base_lines, order, ov)) + "\n")
    kdir = xdg_config_home() / "Kvantum" / "KvGlass#"
    kdir.mkdir(parents=True, exist_ok=True)
    relink(full, kdir / "KvGlass#.kvconfig")
    relink(base.with_suffix(".svg"), kdir / "KvGlass#.svg")


def _filter_kde_lines(cfg: Path) -> str:
    if not cfg.is_file():
        return ""
    kept: list[str] = []
    skip = False
    for line in cfg.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("["):
            skip = bool(KDE_SKIP_RE.match(line))
        if not skip:
            kept.append(line)
    return re.sub(r"\n{3,}", "\n\n", "\n".join(kept))


def kde_compat(paths: ThemePaths) -> None:
    out = paths.state / "kdeglobals"
    cfg = xdg_config_home() / "kdeglobals"
    if not out.is_file() or cfg.is_symlink():
        return
    cfg.parent.mkdir(parents=True, exist_ok=True)
    backup = Path(f"{cfg}.dots-backup")
    if cfg.is_file() and not backup.exists():
        with contextlib.suppress(OSError):
            shutil.copy2(cfg, backup)
    atomic_write_text(cfg, f"{_filter_kde_lines(cfg)}\n\n{out.read_text(encoding='utf-8', errors='replace')}")


def qtct_compat(paths: ThemePaths) -> None:
    out = paths.state / "qtct.conf"
    if not out.is_file():
        return
    text = out.read_text(encoding="utf-8", errors="replace")
    for ver in ("5", "6"):
        atomic_write_text(xdg_config_home() / f"qt{ver}ct" / "colors" / "dots.conf", text)

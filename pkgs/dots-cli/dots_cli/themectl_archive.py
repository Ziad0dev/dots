"""Theme bundle export, verified import, and live desktop save for themectl."""

from __future__ import annotations

import json
import os
import re
import shutil
import tarfile
import tempfile
from pathlib import Path

from .common import JsonValue, atomic_write_text, die, parse_json, run_cmd, which
from .themectl_palette import (
    ThemePaths,
    current_theme,
    palette_file,
    style_check,
    style_read,
    theme_dir,
    validate_and_parse_palette,
    validate_name,
)

BUNDLE_FILES: frozenset[str] = frozenset({
    "colors.sh", "look.conf", "style.conf",
    "wallpaper.jpg", "wallpaper.jpeg", "wallpaper.png", "wallpaper.webp",
    "preview.png", "preview.jpg",
})
LOOK_LINE_RE = re.compile(r"^\s*(?:#.*)?$|^[a-z_]+=[A-Za-z0-9 ._+#-]*$")
MAX_BUNDLE_BYTES = 64 * 1024 * 1024
HYPR_STYLE_OPTS: tuple[tuple[str, str], ...] = (
    ("general:gaps_in", "gaps_in"), ("general:gaps_out", "gaps_out"),
    ("general:border_size", "border_size"), ("decoration:rounding", "rounding"),
    ("decoration:rounding_power", "rounding_power"), ("decoration:active_opacity", "active_opacity"),
    ("decoration:inactive_opacity", "inactive_opacity"), ("decoration:shadow:enabled", "shadow"),
    ("decoration:shadow:range", "shadow_range"), ("decoration:blur:enabled", "blur"),
    ("decoration:blur:size", "blur_size"), ("decoration:blur:passes", "blur_passes"),
)


def _write_tar_bundle(tdir: Path, files: list[str], dest: Path) -> None:
    tmp = Path(f"{dest}.tmp")
    try:
        with tarfile.open(tmp, "w:gz") as tf:
            for fname in files:
                info = tf.gettarinfo(str(tdir / fname), arcname=fname)
                info.uid = info.gid = 0
                info.uname = info.gname = ""
                with (tdir / fname).open("rb") as fh:
                    tf.addfile(info, fh)
        os.replace(tmp, dest)
    except (OSError, tarfile.TarError):
        tmp.unlink(missing_ok=True)
        die("export: tar failed")


def cmd_export(paths: ThemePaths, name: str, out_arg: str) -> int:
    if not name or not validate_name(name):
        die("usage: themectl export <name> [file.tar.gz]" if not name else f"export: invalid theme name: {name}")
    if name == "auto":
        die("export: auto has no files of its own; save it first (themectl save <name>)")
    tdir = theme_dir(paths, name)
    if not tdir.is_dir():
        die(f"no such theme: {name}")
    files = [f for f in sorted(BUNDLE_FILES) if (tdir / f).is_file()]
    if not files:
        die(f"export: theme '{name}' has no bundleable files")
    dest = Path(out_arg) if out_arg else (Path.cwd() / f"{name}.dots-theme.tar.gz")
    _write_tar_bundle(tdir, files, dest)
    print(dest)
    return 0


def _check_tar_members(members: list[tarfile.TarInfo]) -> None:
    total = 0
    for m in members:
        clean = m.name.removeprefix("./")
        if clean not in BUNDLE_FILES:
            die(f"import: unexpected member '{m.name}'")
        if not m.isfile():
            die("import: bundle holds something other than plain files")
        total += m.size
        if total > MAX_BUNDLE_BYTES:
            die("import: bundle is over 64 MiB")


def _validate_and_extract_bundle(archive: Path, tmp_dir: Path) -> None:
    try:
        with tarfile.open(archive, "r:gz") as tf:
            members = tf.getmembers()
            _check_tar_members(members)
            for m in members:
                clean = m.name.removeprefix("./")
                src = tf.extractfile(m)
                if src is None:
                    die("import: extract failed")
                target = tmp_dir / clean
                target.write_bytes(src.read())
                os.chmod(target, 0o644)
    except (OSError, tarfile.TarError):
        die("import: not a readable .tar.gz")


def _validate_imported_tree(tmp_dir: Path, name: str) -> None:
    if not (tmp_dir / "colors.sh").is_file():
        die("import: bundle has no colors.sh")
    validate_and_parse_palette(tmp_dir / "colors.sh", name)
    style_read(tmp_dir / "style.conf", strict=True)
    look_f = tmp_dir / "look.conf"
    if look_f.is_file() and any(
        not LOOK_LINE_RE.match(ln) for ln in look_f.read_text(encoding="utf-8", errors="replace").splitlines()
    ):
        die("import: look.conf has unexpected lines")


def cmd_import(paths: ThemePaths, file_arg: str, name_arg: str) -> int:
    archive = Path(file_arg)
    if not file_arg or not archive.is_file():
        die("usage: themectl import <file.tar.gz> [name]")
    name = name_arg or archive.name.removesuffix(".dots-theme.tar.gz").removesuffix(".tar.gz")
    if not validate_name(name) or name == "auto":
        die("import: 'auto' is reserved" if name == "auto" else f"import: invalid theme name: {name}")
    dest = paths.themes / name
    if not os.access(paths.themes, os.W_OK) or dest.exists():
        die(f"import: theme '{name}' already exists; pass another name" if dest.exists() else f"{paths.themes} is read-only (dots.liveConfig off?)")
    stage = Path(f"{dest}.tmp")
    with tempfile.TemporaryDirectory() as tmp_raw:
        tmp_dir = Path(tmp_raw)
        _validate_and_extract_bundle(archive, tmp_dir)
        _validate_imported_tree(tmp_dir, name)
        shutil.rmtree(stage, ignore_errors=True)
        shutil.copytree(tmp_dir, stage)
        os.chmod(stage, 0o755)
        os.replace(stage, dest)
    print(f"imported {name} (git add config/themes/{name} to keep it)")
    return 0


def _extract_hypr_raw(obj: dict[str, JsonValue]) -> str:
    for field in ("css", "custom"):
        if isinstance((v := obj.get(field)), str):
            return v.split()[0] if v.split() else ""
    if isinstance((b := obj.get("bool")), bool):
        return "1" if b else "0"
    for field in ("int", "float"):
        val = obj.get(field)
        if isinstance(val, int | float) and not isinstance(val, bool):
            return str(val)
    return ""


def _format_style_opt(raw: str, style_key: str) -> str:
    if style_key in ("shadow", "blur"):
        return "on" if raw == "1" else "off"
    if style_key in ("rounding_power", "active_opacity", "inactive_opacity"):
        return f"{float(raw):.2f}"
    return raw


def _hypr_opt_value(opt_name: str, style_key: str) -> str:
    res = run_cmd(["hyprctl", "-j", "getoption", opt_name], check=False)
    if res.code != 0:
        return ""
    try:
        obj = parse_json(res.stdout)
    except json.JSONDecodeError:
        return ""
    raw = _extract_hypr_raw(obj) if isinstance(obj, dict) else ""
    return _format_style_opt(raw, style_key) if raw else ""


def _write_saved_style(stage: Path) -> None:
    if which("hyprctl") is None:
        return
    lines = ["# saved from the live desktop by themectl save"]
    for hopt, skey in HYPR_STYLE_OPTS:
        val = _hypr_opt_value(hopt, skey)
        if val and style_check(skey, val):
            lines.append(f"{skey}={val}")
    atomic_write_text(stage / "style.conf", "\n".join(lines) + "\n")


def _populate_saved_theme(paths: ThemePaths, cur: str, src: Path, stage: Path) -> None:
    shutil.copyfile(src, stage / "colors.sh")
    cur_look = theme_dir(paths, cur) / "look.conf"
    if cur_look.is_file():
        shutil.copyfile(cur_look, stage / "look.conf")
    if which("dots-current-wallpaper") is not None:
        wp = Path(run_cmd(["dots-current-wallpaper"], check=False).stdout.strip())
        ext = wp.suffix.lstrip(".").lower()
        if wp.is_file() and ext in ("jpg", "jpeg", "png", "webp"):
            shutil.copyfile(wp.resolve(), stage / f"wallpaper.{ext}")
    _write_saved_style(stage)


def cmd_save(paths: ThemePaths, name: str) -> int:
    if not name or not validate_name(name) or name == "auto":
        die("usage: themectl save <name>" if not name else ("save: 'auto' is reserved" if name == "auto" else f"invalid theme name: {name}"))
    dest = paths.themes / name
    if not os.access(paths.themes, os.W_OK) or dest.exists():
        die(f"save: theme '{name}' already exists" if dest.exists() else f"{paths.themes} is read-only (dots.liveConfig off?)")
    cur = current_theme(paths)
    src = palette_file(paths, cur)
    if src is None:
        die("save: current theme has no palette")
    stage = Path(f"{dest}.tmp")
    shutil.rmtree(stage, ignore_errors=True)
    stage.mkdir(parents=True, exist_ok=True)
    try:
        _populate_saved_theme(paths, cur, src, stage)
        os.replace(stage, dest)
    except BaseException:
        shutil.rmtree(stage, ignore_errors=True)
        raise
    print(f"saved {name} (git add config/themes/{name} to keep it)")
    return 0

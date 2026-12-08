"""Lua probe runner, Hyprland IPC queries, and bind listing."""

from __future__ import annotations

import contextlib
import os
import subprocess
from pathlib import Path

from keybinds_tool.describe import describe
from keybinds_tool.lua_scan import Source, assign_sections, file_default_title, parse_keys
from keybinds_tool.models import (
    HYPR_DIR,
    NO_HYPRCTL,
    PROBE,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    parse_json_value,
)


def run_probe(config_dir: Path | str) -> JsonObj:
    """Run keybinds-probe.lua against config_dir and return its JSON output."""
    try:
        p = subprocess.run(
            ["lua", str(PROBE), str(config_dir), str(Path(config_dir) / "hyprland.lua")],
            capture_output=True,
            text=True,
            timeout=8,
            errors="replace",
            check=False,
        )
    except FileNotFoundError:
        return {"ok": False, "error": "lua is not installed", "binds": []}
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": "reading the config timed out", "binds": []}
    try:
        loaded = parse_json_value(p.stdout)
    except ValueError:
        msg = (p.stderr or p.stdout or "the probe failed").strip()[-600:]
        return {"ok": False, "error": msg, "binds": []}
    data = as_dict(loaded)
    if not isinstance(data.get("binds"), list):
        data["binds"] = []  # an empty Lua table encodes as {}
    return data


def hyprctl(*args: str, timeout: int = 4) -> str | None:
    """Invoke hyprctl if running inside Hyprland and not disabled for tests."""
    if NO_HYPRCTL or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return None
    try:
        p = subprocess.run(
            ["hyprctl", *args],
            capture_output=True,
            text=True,
            timeout=timeout,
            errors="replace",
            check=False,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired):
        return None
    return p.stdout if p.returncode == 0 else None


def live_binds() -> list[JsonValue] | None:
    """Return currently active binds from `hyprctl binds -j`, or None."""
    text = hyprctl("binds", "-j")
    if text is None:
        return None
    try:
        raw = parse_json_value(text)
    except ValueError:
        return None
    if not isinstance(raw, list):
        return None
    out: list[JsonValue] = []
    for item in raw:
        b = as_dict(item)
        out.append(
            {
                "modmask": b.get("modmask", 0),
                "key": b.get("key", ""),
                "submap": b.get("submap", ""),
            }
        )
    return out


def config_files(config_dir: Path | str) -> list[str]:
    """Return every .lua file relative to config_dir, skipping dotfiles."""
    root = Path(config_dir)
    return sorted(
        p.relative_to(root).as_posix()
        for p in root.rglob("*.lua")
        if p.is_file() and not any(part.startswith(".") for part in p.relative_to(root).parts)
    )


def load_sources(config_dir: Path | str) -> dict[str, Source]:
    """Load and scan all Lua config files in config_dir."""
    sources: dict[str, Source] = {}
    for name in config_files(config_dir):
        with contextlib.suppress(OSError, UnicodeDecodeError):
            sources[name] = Source(name, (Path(config_dir) / name).read_text(encoding="utf-8"))
    return sources


def _attach_source_info(
    bind: JsonObj,
    src: Source | None,
    titles: dict[str, list[str]],
    calls: list[int],
    site_pos: tuple[int, int],
) -> None:
    if src is None or not calls:
        return
    site_len, k = site_pos
    call = src.calls[calls[k] if site_len == len(calls) else calls[0]]
    raw_args: JsonObj = {
        "keys": src.arg_text(call, 0),
        "dsp": src.arg_text(call, 1),
        "opts": src.arg_text(call, 2),
    }
    bind["raw"] = call.raw
    bind["endLine"] = call.end_line
    bind["rawArgs"] = raw_args
    bind["section"] = titles[src.name][src.calls.index(call)]
    bind["editable"] = site_len == len(calls) and len(call.args) in (2, 3)


def _build_bind_record(
    rec: JsonObj,
    site_len: int,
    k: int,
    sources: dict[str, Source],
    titles: dict[str, list[str]],
) -> JsonObj:
    name = as_str(rec.get("file"))
    line = as_int(rec.get("line"))
    src = sources.get(name)
    calls = [i for i, c in enumerate(src.calls) if c.line == line] if src else []
    mods, key, modmask = parse_keys(as_str(rec.get("keys")))
    opts = as_dict(rec.get("opts"))
    dsp = as_dict(rec.get("dsp")) or {"path": "<nil>", "args": []}
    if not isinstance(dsp.get("args"), list):
        dsp["args"] = []
    description = opts.get("description") or opts.get("desc") or ""
    mods_json: list[JsonValue] = list(mods)
    bind: JsonObj = {
        "file": name,
        "line": line,
        "endLine": line,
        "keys": as_str(rec.get("keys")),
        "mods": mods_json,
        "key": key,
        "modmask": modmask,
        "submap": as_str(rec.get("submap")),
        "dsp": dsp,
        "opts": {o: v for o, v in opts.items() if o not in ("description", "desc")},
        "description": description,
        "raw": "",
        "rawArgs": {"keys": None, "dsp": None, "opts": None},
        "editable": False,
        "generated": site_len > max(1, len(calls)),
        "groupSize": site_len,
        "groupIndex": k,
        "section": file_default_title(name or "?"),
        **describe(dsp),
    }
    _attach_source_info(bind, src, titles, calls, (site_len, k))
    if bind["submap"]:
        bind["section"] = f"Submap · {bind['submap']}"
    if bind["preset"] == "lua":
        bind["param"] = as_dict(bind["rawArgs"]).get("dsp") or ""
    bind["id"] = f"{name}:{line}" + (f"#{k}" if site_len > 1 else "")
    return bind


def collect(config_dir: Path | str) -> tuple[JsonObj, dict[str, Source], list[JsonObj]]:
    """Join the probe's bind records to the `hl.bind(` calls in source."""
    probe = run_probe(config_dir)
    sources = load_sources(config_dir)
    titles = {name: assign_sections(src) for name, src in sources.items()}
    raw_binds = [as_dict(r) for r in as_list(probe.get("binds"))]
    sites: dict[tuple[str, int], int] = {}
    for rec in raw_binds:
        key = (as_str(rec.get("file")), as_int(rec.get("line")))
        sites[key] = sites.get(key, 0) + 1

    binds: list[JsonObj] = []
    seen: dict[tuple[str, int], int] = {}
    for rec in raw_binds:
        key = (as_str(rec.get("file")), as_int(rec.get("line")))
        k = seen.get(key, 0)
        seen[key] = k + 1
        binds.append(_build_bind_record(rec, sites[key], k, sources, titles))
    return probe, sources, binds


def _sections_for_file(mine: list[JsonObj]) -> list[JsonValue]:
    sections: dict[str, JsonObj] = {}
    order: list[str] = []
    for b in mine:
        sec_name = as_str(b.get("section"))
        s = sections.get(sec_name)
        if s is None:
            new_sec: JsonObj = {"title": sec_name, "count": 0, "anchorLine": 0, "anchorRaw": ""}
            sections[sec_name] = new_sec
            s = new_sec
            order.append(sec_name)
        s["count"] = as_int(s.get("count")) + 1
        if b.get("editable") and not b.get("submap"):
            s["anchorLine"] = as_int(b.get("line"))
            s["anchorRaw"] = as_str(b.get("raw"))
    return [sections[t] for t in order if as_int(sections[t].get("anchorLine"))]


def file_info(sources: dict[str, Source], binds: list[JsonObj]) -> list[JsonValue]:
    """Summarize files and editable sections for the UI."""
    files: list[JsonObj] = []
    for name, src in sources.items():
        mine = [b for b in binds if b.get("file") == name]
        if not mine:
            continue
        files.append(
            {
                "name": name,
                "path": str(HYPR_DIR / name),
                "mainMod": src.main_mod_var(),
                "sections": _sections_for_file(mine),
            }
        )
    files.sort(key=lambda f: (f["name"] != "hyprland.lua", as_str(f["name"])))
    return list(files)


def list_binds() -> JsonObj:
    """Return the full JSON payload for `keybinds.py list`."""
    if not (HYPR_DIR / "hyprland.lua").exists():
        return {"ok": False, "error": "no-lua-config", "dir": str(HYPR_DIR), "binds": [], "files": []}
    probe, sources, binds = collect(HYPR_DIR)
    live = live_binds()
    errors = hyprctl("configerrors")
    binds_json: list[JsonValue] = list(binds)
    return {
        "ok": True,
        "dir": str(HYPR_DIR),
        "probeError": "" if probe.get("ok") else str(probe.get("error", "")),
        "strict": bool(probe.get("strict")),
        "files": file_info(sources, binds),
        "binds": binds_json,
        "live": live or [],
        "liveOk": live is not None,
        "configErrors": (errors or "").strip(),
    }

"""Disk status reporting for offline-sync."""

from __future__ import annotations

import json
import os
import shutil
from datetime import UTC, datetime
from pathlib import Path

from offline_sync.common import (
    DATED,
    GIB,
    JsonDict,
    JsonValue,
    as_bool,
    as_dict,
    as_int,
    as_str,
    get_dict,
    get_list,
    load_json,
    log,
    write_atomic,
)
from offline_sync.library import complete_zims


def _enabled_dir(config: JsonDict, section: str) -> Path | None:
    sec = get_dict(config, section)
    raw = as_str(sec.get("dir"))
    return Path(raw) if as_bool(sec.get("enable")) and raw else None


def _is_finished(path: Path) -> bool:
    return (
        path.is_file()
        and path.suffix not in (".aria2", ".part")
        and not path.with_name(path.name + ".aria2").exists()
    )


def _library_status(config: JsonDict) -> tuple[list[JsonDict], set[Path], set[str]]:
    kiwix = get_dict(config, "kiwix")
    enabled = as_bool(kiwix.get("enable"))
    lib_str = as_str(kiwix.get("library"))
    books = [as_dict(b) for b in get_list(kiwix, "books")]
    wanted: set[str] = {as_str(b.get("book")) for b in books} if enabled else set()
    if not (enabled and lib_str):
        return [], set(), wanted
    directories = {Path(lib_str).parent} | {Path(as_str(b.get("dir"))) for b in books}
    entries: list[JsonDict] = []
    for directory in sorted(directories):
        for zim in complete_zims(directory):
            match = DATED.match(zim.name)
            entries.append({
                "book": match["book"] if match else zim.stem,
                "release": match["date"] if match else "",
                "bytes": zim.stat().st_size,
                "dir": str(directory),
            })
    return entries, directories, wanted


def _disks_status(directories: set[Path], maps_dir: Path | None) -> JsonDict:
    disks: JsonDict = {}
    disk_dirs: set[Path] = set(directories)
    if maps_dir is not None:
        disk_dirs.add(maps_dir)
    for directory in sorted(disk_dirs):
        if directory.is_dir():
            usage = shutil.disk_usage(directory)
            disks[str(directory)] = {"free": usage.free, "total": usage.total}
    return disks


def status(config: JsonDict) -> JsonDict:
    library, directories, wanted = _library_status(config)
    have = {as_str(entry.get("book")) for entry in library}
    maps_dir = _enabled_dir(config, "maps")
    maps_meta = maps_dir / "planet.json" if maps_dir else None
    docs_dir = _enabled_dir(config, "docs")
    apps_dir = _enabled_dir(config, "apps")
    nav_dir = _enabled_dir(config, "navigation")
    nav_info: JsonValue = (
        {
            "regions": get_list(get_dict(config, "navigation"), "regions"),
            "routing": (nav_dir / "valhalla" / "valhalla.json").exists(),
            "search": (nav_dir / "photon" / "photon_data").exists(),
        }
        if nav_dir
        else None
    )
    return {
        "updated": datetime.now(UTC).isoformat(timespec="seconds"),
        "library": list(library),
        "missing": list(sorted(wanted - have)),
        "maps": load_json(maps_meta.read_text(encoding="utf-8")) if maps_meta and maps_meta.exists() else None,
        "docs": sum(1 for p in docs_dir.rglob("*") if _is_finished(p)) if docs_dir and docs_dir.is_dir() else 0,
        "apps": list(sorted(p.name for p in apps_dir.glob("*.apk") if _is_finished(p)))
        if apps_dir and apps_dir.is_dir()
        else [],
        "navigation": nav_info,
        "disks": _disks_status(directories, maps_dir),
    }


def write_status(config: JsonDict) -> None:
    state = Path(as_str(config.get("stateDir")))
    if state.is_dir() and os.access(state, os.W_OK):
        write_atomic(state / "status.json", json.dumps(status(config), indent=1))


def print_status(config: JsonDict) -> None:
    report = status(config)
    for raw in get_list(report, "library"):
        entry = as_dict(raw)
        log(f"{as_int(entry.get('bytes')) / GIB:8.1f} GiB  {as_str(entry.get('book'))}  {as_str(entry.get('release'))}")
    for book in get_list(report, "missing"):
        log(f"     missing  {as_str(book)}")
    maps_val = report.get("maps")
    map_key = as_str(as_dict(maps_val).get("key")) if isinstance(maps_val, dict) else "not downloaded"
    apps = [as_str(a) for a in get_list(report, "apps")]
    log(f"map: {map_key}")
    log(f"documents: {as_int(report.get('docs'))}; apps: {', '.join(apps) or 'none'}")

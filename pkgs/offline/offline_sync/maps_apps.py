"""Protomaps planet map, documents, and Android phone apps synchronization."""

from __future__ import annotations

import json
import os
import re
import subprocess
from datetime import UTC, datetime
from pathlib import Path

from offline_sync.common import (
    BUILDS,
    FDROID,
    GIB,
    NET_ERRORS,
    PLANET,
    JsonDict,
    aria2,
    as_dict,
    as_int,
    as_list,
    as_str,
    download,
    fetch,
    file_hash,
    forget,
    free_space,
    get_dict,
    get_list,
    load_json,
    load_manifest,
    log,
    write_atomic,
)


def build_date(key: str) -> datetime:
    return datetime.strptime(key[:8], "%Y%m%d").replace(tzinfo=UTC)


def _fetch_latest_map_build() -> tuple[JsonDict, str, str] | None:
    try:
        builds = [as_dict(b) for b in as_list(load_json(fetch(BUILDS).decode("utf-8")))]
        latest = max(builds, key=lambda b: as_str(b.get("key")))
    except NET_ERRORS as error:
        log(f"! planet map: builds lookup failed ({error}); keeping what is on disk")
        return None
    key = as_str(latest.get("key"))
    b3sum = as_str(latest.get("b3sum"))
    if not re.fullmatch(r"\d{8}\.pmtiles", key) or not re.fullmatch(r"[0-9a-f]{64}", b3sum):
        log(f"! planet map: unexpected build metadata ({key!r}); keeping what is on disk")
        return None
    return latest, key, b3sum


def _clean_stale_maps(directory: Path, key: str) -> None:
    for stale in directory.glob("*.pmtiles"):
        if stale.name not in ("planet.pmtiles", key):
            stale.unlink()
            (directory / (stale.name + ".aria2")).unlink(missing_ok=True)


def _map_is_fresh(current: Path, meta: JsonDict, key: str, refresh_days: int) -> bool:
    meta_key = as_str(meta.get("key"))
    if not (current.exists() and meta_key):
        return False
    behind = (build_date(key) - build_date(meta_key)).days
    if behind < refresh_days:
        log(f"= planet map {meta_key} ({behind} days behind the newest build)")
        return True
    return False


def _download_and_verify_map(directory: Path, latest: JsonDict, key: str, b3sum: str, limit: str) -> Path | None:
    size = as_int(latest.get("size"))
    partial = directory / key
    have = partial.stat().st_size if partial.exists() else 0
    if free_space(directory) < size - have + 2 * GIB:
        log(f"! planet map: needs {size / GIB:.0f} GiB, {directory} is too full; skipped")
        return None
    log(f"↓ planet map {key} ({size / GIB:.0f} GiB) → {directory}")
    if not aria2(PLANET.format(key=key), directory, limit):
        log("! planet map: download failed; it resumes on the next run")
        return None
    log("  verifying (BLAKE3)")
    digest = subprocess.run(
        ["b3sum", "--no-names", str(partial)], capture_output=True, text=True, check=True
    ).stdout.strip()
    if digest != b3sum:
        log("! planet map: checksum mismatch, deleted; the next run downloads it again")
        partial.unlink()
        return None
    return partial


def sync_maps(config: JsonDict) -> None:
    maps = get_dict(config, "maps")
    directory = Path(as_str(maps.get("dir")))
    directory.mkdir(parents=True, exist_ok=True)
    current = directory / "planet.pmtiles"
    meta_path = directory / "planet.json"
    meta = as_dict(load_json(meta_path.read_text(encoding="utf-8"))) if meta_path.exists() else {}

    found = _fetch_latest_map_build()
    if found is None:
        return
    latest, key, b3sum = found
    if _map_is_fresh(current, meta, key, as_int(maps.get("refreshDays"))):
        return
    _clean_stale_maps(directory, key)
    partial = _download_and_verify_map(directory, latest, key, b3sum, as_str(config.get("downloadLimit")))
    if partial is None:
        return
    os.replace(partial, current)
    summary = {k: latest.get(k) for k in ("key", "version", "size", "b3sum")}
    write_atomic(meta_path, json.dumps(summary))
    log(f"✓ planet map {key}")


def sync_docs(config: JsonDict) -> None:
    docs = get_dict(config, "docs")
    root = Path(as_str(docs.get("dir")))
    manifest_path = Path(as_str(config.get("stateDir"))) / "docs-manifest.json"
    manifest = load_manifest(manifest_path)
    keep: dict[str, str] = {}
    for path, raw_url in sorted(get_dict(docs, "files").items()):
        url = as_str(raw_url)
        target = root / path
        is_new = not target.exists()
        if is_new:
            log(f"↓ {path}")
        if not download(url, target, as_str(config.get("downloadLimit")), newer=True):
            log(f"! {path}: download failed; it is tried again on the next run")
        elif is_new:
            log(f"✓ {path}")
        keep[path] = path
    forget(manifest, keep, root)
    write_atomic(manifest_path, json.dumps(keep, indent=1, sort_keys=True))


def app_name(package: JsonDict, fallback: str) -> str:
    names = get_dict(get_dict(package, "metadata"), "name")
    name = as_str(names.get("en-US")) or fallback
    # "CoMaps - Hike, Bike, Drive Offline" -> "CoMaps"
    return re.split(r" - |・|: | \| ", name)[0].strip().replace("/", "-")


def _best_fdroid_build(pkg_data: JsonDict, abi: str) -> JsonDict | None:
    versions = get_dict(pkg_data, "versions")
    builds: list[JsonDict] = []
    for raw in versions.values():
        ver = as_dict(raw)
        native = get_list(get_dict(ver, "manifest"), "nativecode")
        if not native or abi in native:
            builds.append(ver)
    if not builds:
        return None
    return max(builds, key=lambda v: as_int(get_dict(v, "manifest").get("versionCode")))


def _try_reuse_apk_partial(partial: Path, target: Path, expected_sha256: str) -> bool:
    if not partial.exists() or partial.with_name(partial.name + ".aria2").exists():
        return False
    if file_hash(partial, "sha256") == expected_sha256:
        os.replace(partial, target)
        log(f"✓ {target.name}")
        return True
    partial.unlink()
    return False


def _fetch_fdroid_apk(
    package: str, filename: str, file_info: JsonDict, root: Path, limit: str
) -> bool:
    partial = root / (filename + ".part")
    expected_sha256 = as_str(file_info.get("sha256"))
    if _try_reuse_apk_partial(partial, root / filename, expected_sha256):
        return True
    log(f"↓ {filename} ({as_int(file_info.get('size')) / 2**20:.0f} MiB)")
    if not download(FDROID + as_str(file_info.get("name")), partial, limit, sha256=expected_sha256):
        log(f"! {package}: download failed; it resumes on the next run")
        return False
    os.replace(partial, root / filename)
    log(f"✓ {filename}")
    return True


def _sync_one_fdroid(
    package: str, index: JsonDict | None, apps: JsonDict, manifest: dict[str, str], limit: str
) -> str | None:
    root = Path(as_str(apps.get("dir")))
    if index is None or package not in index:
        if index is not None:
            log(f"! {package}: not in F-Droid (renamed or removed?)")
        return manifest.get(package)
    pkg_data = as_dict(index[package])
    abi = as_str(apps.get("abi"))
    best = _best_fdroid_build(pkg_data, abi)
    if best is None:
        log(f"! {package}: no build for {abi}")
        return None
    ver_name = as_str(get_dict(best, "manifest").get("versionName"))
    filename = f"{app_name(pkg_data, package)} {ver_name}.apk".replace("/", "-")
    if manifest.get(package) == filename and (root / filename).exists():
        return filename
    ok = _fetch_fdroid_apk(package, filename, get_dict(best, "file"), root, limit)
    return filename if ok else manifest.get(package)


def _load_fdroid_index(fdroid_list: list[str]) -> JsonDict | None:
    if not fdroid_list:
        return None
    try:
        raw_idx = load_json(fetch(f"{FDROID}/index-v2.json", max_bytes=128 << 20).decode("utf-8"))
        return get_dict(as_dict(raw_idx), "packages")
    except NET_ERRORS as error:
        log(f"! F-Droid index: {error}; keeping the apps already on disk")
        return None


def sync_apps(config: JsonDict) -> None:
    apps = get_dict(config, "apps")
    root = Path(as_str(apps.get("dir")))
    limit = as_str(config.get("downloadLimit"))
    manifest_path = Path(as_str(config.get("stateDir"))) / "apps-manifest.json"
    manifest = load_manifest(manifest_path)
    keep: dict[str, str] = {}
    fdroid_list = [as_str(p) for p in get_list(apps, "fdroid")]
    index = _load_fdroid_index(fdroid_list)
    for package in fdroid_list:
        kept = _sync_one_fdroid(package, index, apps, manifest, limit)
        if kept is not None:
            keep[package] = kept
    for filename, raw_url in sorted(get_dict(apps, "direct").items()):
        if not download(as_str(raw_url), root / filename, limit, newer=True):
            log(f"! {filename}: download failed; it is tried again on the next run")
        keep["direct:" + filename] = filename
    forget(manifest, keep, root)
    write_atomic(manifest_path, json.dumps(keep, indent=1, sort_keys=True))

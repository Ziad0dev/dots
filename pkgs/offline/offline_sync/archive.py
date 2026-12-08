"""Offline Nix binary cache and git bundle archive."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

from offline_sync.common import (
    JsonDict,
    as_dict,
    as_str,
    get_dict,
    get_list,
    load_json,
    log,
)


def system_roots() -> list[str]:
    """The running system and the two newest generations (to roll back to)."""
    profiles = Path("/nix/var/nix/profiles")
    generations = sorted(
        profiles.glob("system-*-link"),
        key=lambda p: int(p.name.split("-")[1]),
    )[-2:]
    roots = {os.path.realpath("/run/current-system")}
    roots.update(os.path.realpath(g) for g in generations)
    return sorted(roots)


def store_hash(path: str) -> str:
    return Path(path).name.split("-", 1)[0]


def _collect_flake_hashes(flake: str) -> set[str]:
    out = subprocess.run(
        ["nix", "flake", "archive", "--json", "--dry-run", flake],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    live: set[str] = set()
    stack: list[JsonDict] = [as_dict(load_json(out))]
    while stack:
        node = stack.pop()
        path = as_str(node.get("path"))
        if path:
            live.add(store_hash(path))
        stack.extend(as_dict(v) for v in get_dict(node, "inputs").values())
    return live


def _narinfo_urls(narinfo: Path) -> set[str]:
    return {
        line[5:].strip()
        for line in narinfo.read_text(encoding="utf-8").splitlines()
        if line.startswith("URL: ")
    }


def _prune_nar_dir(nar_dir: Path, referenced: set[str]) -> None:
    if not nar_dir.is_dir():
        return
    for nar in nar_dir.iterdir():
        if f"nar/{nar.name}" not in referenced:
            nar.unlink()


def prune_cache(cache: Path, live: set[str]) -> None:
    """Drop what no kept generation or flake input refers to any more."""
    removed = 0
    referenced: set[str] = set()
    for narinfo in cache.glob("*.narinfo"):
        if narinfo.stem not in live:
            narinfo.unlink()
            removed += 1
        else:
            referenced.update(_narinfo_urls(narinfo))
    _prune_nar_dir(cache / "nar", referenced)
    if removed:
        log(f"  pruned {removed} path(s) no generation needs any more")


def _sync_nix_cache(cache: Path, flake_dir: str) -> None:
    cache.mkdir(parents=True, exist_ok=True)
    url = f"file://{cache}?compression=zstd&parallel-compression=true"
    roots = system_roots()
    log(f"↓ nix cache: {len(roots)} system generation(s) → {cache}")
    subprocess.run(["nix", "copy", "--to", url, *roots], check=True)
    closure = subprocess.run(
        ["nix", "path-info", "--recursive", *roots],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.split()
    live = {store_hash(p) for p in closure}
    if flake_dir:
        flake = f"git+file://{flake_dir}"
        log(f"↓ nix cache: every input of {flake_dir}")
        subprocess.run(["nix", "flake", "archive", "--to", url, flake], check=True)
        live.update(_collect_flake_hashes(flake))
    prune_cache(cache, live)


def sync_archive(config: JsonDict) -> None:
    archive = get_dict(config, "archive")
    for raw_dir in get_list(archive, "modelDirs"):
        Path(as_str(raw_dir)).mkdir(parents=True, exist_ok=True)
    cache_dir = as_str(archive.get("cacheDir"))
    flake_dir = as_str(archive.get("flake"))
    if cache_dir:
        _sync_nix_cache(Path(cache_dir), flake_dir)
    bundle_str = as_str(archive.get("bundle"))
    if flake_dir and bundle_str:
        bundle = Path(bundle_str)
        bundle.parent.mkdir(parents=True, exist_ok=True)
        tmp = bundle.with_name(bundle.name + ".tmp")
        subprocess.run(["git", "-C", flake_dir, "bundle", "create", str(tmp), "--all"], check=True)
        os.replace(tmp, bundle)
        log(f"✓ {bundle}")

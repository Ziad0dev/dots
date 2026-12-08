"""CLI entrypoint for offline-sync."""

from __future__ import annotations

import os
import sys
from collections.abc import Callable
from pathlib import Path

from offline_sync.archive import sync_archive
from offline_sync.common import JsonDict, as_bool, as_dict, get_dict, load_json
from offline_sync.library import ensure_library, sync_library, write_shelf
from offline_sync.maps_apps import sync_apps, sync_docs, sync_maps
from offline_sync.navigation import sync_navigation
from offline_sync.status import print_status, write_status

USAGE = """offline-sync: keep the offline library, the planet map and the archive current.

    offline-sync library   newest release of every configured Kiwix book
    offline-sync maps      the Protomaps planet basemap
    offline-sync docs      the documents (brochures, books as PDFs)
    offline-sync apps      Android apps for phones (F-Droid and direct APKs)
    offline-sync navigation  OpenStreetMap extracts, then the routing tiles
                           and the place index built from them
    offline-sync all       docs, apps, navigation, library, then maps
    offline-sync archive   this system and its flake inputs into the offline
                           Nix cache, and a git bundle of the flake
    offline-sync status    what is on disk
    offline-sync prepare   an empty library.xml, if there is none yet

Configuration comes from the JSON file in $OFFLINE_CONFIG (written by the
NixOS module). Every download resumes where it stopped and is verified
(SHA-256 from Kiwix's metalinks, BLAKE3 for the map), so a run can be
interrupted at any point and simply started again.
"""

SYNC_COMMANDS = frozenset({"library", "maps", "docs", "apps", "navigation", "all", "archive"})
ALL_COMMANDS = SYNC_COMMANDS | {"status", "prepare"}


def _sync_library_with_status(config: JsonDict) -> None:
    sync_library(config, write_status)


def _run_sync(command: str, config: JsonDict) -> None:
    steps: tuple[tuple[str, str, Callable[[JsonDict], None]], ...] = (
        ("docs", "docs", sync_docs),
        ("apps", "apps", sync_apps),
        ("navigation", "navigation", sync_navigation),
        ("library", "kiwix", _sync_library_with_status),
        ("maps", "maps", sync_maps),
    )
    try:
        for step_cmd, section, fn in steps:
            if command in (step_cmd, "all") and as_bool(get_dict(config, section).get("enable")):
                fn(config)
        if command == "archive":
            sync_archive(config)
    finally:
        write_status(config)


def _dispatch_command(command: str, config: JsonDict) -> int:
    if command == "status":
        print_status(config)
    elif command == "prepare":
        if as_bool(get_dict(config, "kiwix").get("enable")):
            ensure_library(config)
            write_shelf(config)
    else:
        _run_sync(command, config)
    return 0


def main(argv: list[str]) -> int:
    command = argv[1] if len(argv) > 1 else "all"
    if command in ("-h", "--help"):
        print(USAGE)
        return 0
    if command not in ALL_COMMANDS:
        print(USAGE, file=sys.stderr)
        return 2
    config = as_dict(load_json(Path(os.environ["OFFLINE_CONFIG"]).read_text(encoding="utf-8")))
    return _dispatch_command(command, config)

"""CLI entrypoint for lkml-tracker."""

from __future__ import annotations

import argparse

import lkml
from tracker_app.server import serve
from tracker_app.sources import Sources

DESCRIPTION = """Local dashboard tracking Linux kernel and Nix development.

    python3 tracker.py                      # http://127.0.0.1:8080
    python3 tracker.py --port 9000 --lkml-pages 5
    GITHUB_TOKEN=... python3 tracker.py     # higher GitHub API rate limit
"""


def main() -> None:
    parser = argparse.ArgumentParser(
        description=DESCRIPTION, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--lkml-list", default="lkml", help="lore list for the LKML views")
    parser.add_argument(
        "--lkml-pages",
        type=int,
        default=3,
        help=f"pages of {lkml.PAGE_SIZE} lore messages to backfill at start",
    )
    args = parser.parse_args()
    serve(args.host, args.port, Sources(args.lkml_list, args.lkml_pages))

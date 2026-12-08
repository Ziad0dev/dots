"""CLI parser and main orchestration for album-doctor."""

from __future__ import annotations

import argparse
import socket
import subprocess
import sys
from collections.abc import Callable
from pathlib import Path

from album_doctor.maintain import consolidate, dedupe, organize
from album_doctor.merge import merge
from album_doctor.models import (
    AlbumSummary,
    Diagnosis,
    FetchConfig,
    MergeConfig,
    is_loose,
    library_lock,
)
from album_doctor.diagnose import diagnose
from album_doctor.scanner import group, scan, summarise
from album_doctor.soulseek import fetch, fetch_album, launch, require_daemon, wait_all
from album_doctor.ytdl import have_ytdlp, ytmusic_album


def build_parser() -> argparse.ArgumentParser:
    """Build the album-doctor CLI argument parser."""
    ap = argparse.ArgumentParser(description="find and fill gaps in album directories")
    ap.add_argument("--library", type=Path, default=Path("/mnt/media/music"))
    ap.add_argument("--staging", type=Path, default=Path("/mnt/media/slsk"))
    ap.add_argument("--filter", default="", help="only albums whose path matches this")
    ap.add_argument("--exclude", action="append", default=[], help="skip albums whose path matches")
    ap.add_argument("--no-musicbrainz", action="store_true", help="trust tags only")
    ap.add_argument("--min-have", type=int, default=1, help="ignore folders with fewer tracks")
    ap.add_argument("--mixed-threshold", type=int, default=4, help="a folder holding this many albums is a playlist, not an album")
    ap.add_argument("--include-mixed", action="store_true", help="scan playlist folders too")
    ap.add_argument("--fetch", action="store_true", help="search soulseek for what is missing")
    ap.add_argument("--go", action="store_true", help="actually do it; implies --fetch")
    ap.add_argument("--merge", action="store_true", help="merge staging in after fetching")
    ap.add_argument("--organize", action="store_true", help="file tracks from unorganized folders into artist/album folders")
    ap.add_argument("--dedupe", action="store_true", help="remove duplicate recordings within each album folder")
    ap.add_argument("--consolidate", action="store_true", help="merge duplicate folders of the same album into one")
    ap.add_argument("--merge-only", action="store_true", help="only move staging into the library; download nothing")
    ap.add_argument("--ytdl", nargs="?", const="opus", default="", metavar="FORMAT", help="fall back to yt-dlp for tracks soulseek cannot supply")
    ap.add_argument("--ytmusic", action="store_true", help="fetch missing tracks from the official YouTube Music album instead of soulseek")
    ap.add_argument("--ytdl-max", type=int, default=3, metavar="N", help="only use yt-dlp for albums missing N or fewer tracks")
    ap.add_argument("--max-expected", type=int, default=40, metavar="N", help="skip releases longer than N tracks (box sets)")
    ap.add_argument("--transfer-timeout", type=int, default=600, help="seconds to wait for each file transfer")
    ap.add_argument("--max-gap", type=int, default=0, metavar="N", help="only albums missing N or fewer tracks (0 = no limit)")
    ap.add_argument("--whole-below", type=float, default=0.5, help="below this fraction of an album, grab a whole folder instead")
    ap.add_argument("--prune", action="store_true", help="delete duplicate staging files")
    return ap


def _run_merge(args: argparse.Namespace, execute: bool, use_mb: bool) -> int:
    cfg = MergeConfig(
        library=args.library,
        staging=args.staging,
        execute=execute,
        prune=bool(args.prune),
        use_mb=use_mb,
        mixed=int(args.mixed_threshold),
        max_expected=int(args.max_expected),
    )
    if execute:
        with library_lock():
            return merge(cfg)
    return merge(cfg)


def _with_opt_lock(locked: bool, fn: Callable[[], int]) -> int:
    if locked:
        with library_lock():
            return fn()
    return fn()


def _dispatch_maintenance(args: argparse.Namespace, use_mb: bool) -> int | None:
    if args.organize:
        rc: int | None = _with_opt_lock(
            bool(args.go),
            lambda: organize(args.library, bool(args.go), int(args.mixed_threshold), str(args.filter)),
        )
    elif args.dedupe:
        rc = _with_opt_lock(
            bool(args.go),
            lambda: dedupe(args.library, args.staging, bool(args.go), bool(args.prune)),
        )
    elif args.consolidate:
        rc = _with_opt_lock(
            bool(args.go),
            lambda: consolidate(args.library, bool(args.go), bool(args.prune), int(args.mixed_threshold)),
        )
    elif args.merge_only or (args.merge and not (args.go or args.fetch)):
        rc = _run_merge(args, bool(args.merge_only), use_mb)
    else:
        rc = None
    return rc


def _matches_filters(info: AlbumSummary, args: argparse.Namespace) -> bool:
    if any(x.lower() in str(d).lower() for x in args.exclude for d in info.dirs):
        return False
    if args.filter and not any(str(args.filter).lower() in str(d).lower() for d in info.dirs):
        return False
    return info.count >= int(args.min_have)


def _fetch_incomplete(
    info: AlbumSummary, report: Diagnosis, args: argparse.Namespace, ytdl: str
) -> int:
    cfg = FetchConfig(args.staging, bool(args.go), int(args.transfer_timeout), ytdl, int(args.ytdl_max))
    ratio = info.count / max(report.expected, 1)
    try:
        if args.ytmusic:
            return ytmusic_album(info, report, args.staging, bool(args.go), launch)
        if ratio < float(args.whole_below):
            return fetch_album(info, report, cfg)
        return fetch(info, report, cfg)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as err:
        print(f"    error {type(err).__name__}: {err}", file=sys.stderr)
        return 0


def _handle_incomplete(
    info: AlbumSummary, report: Diagnosis, args: argparse.Namespace, ytdl: str
) -> int:
    print(f"{info.artist} - {info.album}  [{info.count}/{report.expected}, {report.source}]")
    if info.dirs:
        extra = f" (+{len(info.dirs) - 1} more)" if len(info.dirs) > 1 else ""
        print(f"    {next(iter(info.dirs))}{extra}")
    if not args.fetch:
        for want in report.missing:
            print(f"    {want.disc}-{want.track:02d}  {want.title or '?'}")
        return 0
    return _fetch_incomplete(info, report, args, ytdl)


def _prepare_fetch_env(args: argparse.Namespace) -> str:
    if args.go:
        args.fetch = True
    ytdl = str(args.ytdl)
    if ytdl and not have_ytdlp():
        print("yt-dlp not on PATH; continuing without the fallback", file=sys.stderr)
        ytdl = ""
    if args.ytmusic and not have_ytdlp():
        sys.exit("yt-dlp not on PATH")
    if args.fetch and not args.ytmusic:
        require_daemon()
    return ytdl


def _scan_incomplete(args: argparse.Namespace, use_mb: bool, ytdl: str) -> tuple[int, int]:
    albums = group(scan(args.library, verbose=True, skip=(args.library / "playlists",)), int(args.mixed_threshold))
    if not albums:
        sys.exit(f"no audio found under {args.library}")
    incomplete, queued = 0, 0
    for key in sorted(albums, key=str):
        if is_loose(key) and not args.include_mixed:
            continue
        info = summarise(albums[key])
        if not _matches_filters(info, args):
            continue
        report = diagnose(info, use_mb, int(args.max_expected))
        if not report or (args.max_gap and len(report.missing) > int(args.max_gap)):
            continue
        incomplete += 1
        queued += _handle_incomplete(info, report, args, ytdl)
    return incomplete, queued


def main() -> int:
    """Parse arguments and execute album-doctor."""
    socket.setdefaulttimeout(30)
    args = build_parser().parse_args()
    use_mb = not args.no_musicbrainz
    if (rc := _dispatch_maintenance(args, use_mb)) is not None:
        return rc
    ytdl = _prepare_fetch_env(args)
    incomplete, queued = _scan_incomplete(args, use_mb, ytdl)
    if args.go:
        wait_all()
    verb = "downloaded" if args.go else "findable"
    print(f"\n{incomplete} incomplete album(s)" + (f", {queued} {verb}" if args.fetch else ""))
    if args.merge:
        print("\n--- merging ---")
        _run_merge(args, bool(args.go), use_mb)
    return 0

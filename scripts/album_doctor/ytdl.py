"""yt-dlp / YouTube Music fallback downloaders."""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
import time
import urllib.parse
from collections.abc import Callable
from pathlib import Path

from album_doctor.deps import retag_album, tag_file
from album_doctor.models import (
    AlbumSummary,
    Diagnosis,
    ExpectedTrack,
    JsonObj,
    as_dict,
    as_list,
    as_str,
    credited,
    mentions,
    mentions_artist,
    norm,
    parse_json,
    safe_name,
)

type LaunchFn = Callable[[str, list[str], str, str | None, Callable[[], None] | None], None]


def have_ytdlp() -> bool:
    """Return True if yt-dlp is available on PATH."""
    return shutil.which("yt-dlp") is not None


def ytdlp_json(url: str, timeout: int = 180) -> JsonObj | None:
    """Fetch flat-playlist JSON metadata from yt-dlp for an HTTPS URL."""
    if not url.startswith("https://"):
        return None
    try:
        r = subprocess.run(
            ["yt-dlp", "--flat-playlist", "-J", "--no-warnings", "--", url],
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return as_dict(parse_json(r.stdout)) if r.returncode == 0 else None
    except (subprocess.TimeoutExpired, json.JSONDecodeError):
        return None


def _same_title(a: str, b: str) -> bool:
    return bool(a and b) and (a == b or f" {a} " in f" {b} " or f" {b} " in f" {a} ")


def _who(d: JsonObj) -> str:
    parts: list[str] = []
    for k in ("artist", "artists", "creator", "uploader", "channel"):
        v = d.get(k)
        if isinstance(v, list):
            parts.append(" ".join(str(x) for x in v))
        else:
            parts.append(str(v or ""))
    return " ".join(parts)


def _match_ytm_album(
    found: JsonObj, info: AlbumSummary, expected: list[str], artist: str
) -> tuple[JsonObj, str, list[JsonObj]] | None:
    for raw_e in as_list(found.get("entries"))[:5]:
        e = as_dict(raw_e)
        cand = as_str(e.get("url")) or as_str(e.get("webpage_url"))
        listing = ytdlp_json(cand) if cand else None
        entries = [as_dict(x) for x in as_list(listing.get("entries"))] if listing else []
        if not listing or not entries:
            continue
        names = [norm(as_str(t.get("title"))) for t in entries]
        if expected:
            hits = sum(any(_same_title(x, n) for n in names) for x in expected)
            ok = hits >= max(1, round(len(expected) * 0.5))
        else:
            l_title = as_str(listing.get("title"))
            ok = mentions(info.album, l_title) and (
                not artist or mentions_artist(artist, _who(listing) + " " + l_title)
            )
        if ok:
            return listing, cand, entries
    return None


def _pick_ytm_indices(tracks: list[JsonObj], report: Diagnosis, titles: list[str]) -> list[int]:
    numbers = {t.track for t in report.missing}
    picks: list[int] = []
    for i, e in enumerate(tracks, start=1):
        n = norm(as_str(e.get("title")))
        if titles:
            if n and any(_same_title(w, n) for w in titles):
                picks.append(i)
        elif i in numbers:
            picks.append(i)
    return picks


def _queue_ytm_download(
    info: AlbumSummary, url: str, picks: list[int], dest: Path, launch_fn: LaunchFn
) -> None:
    target = dest / safe_name(info.artist) / safe_name(info.album)
    target.mkdir(parents=True, exist_ok=True)
    since = time.time() - 1
    cmd = [
        "yt-dlp", "--quiet", "--no-warnings", "--embed-metadata",
        "-x", "--audio-format", "opus", "--audio-quality", "0",
        "--playlist-items", ",".join(map(str, picks)),
        "-o", str(target / "%(playlist_index)02d - %(title)s.%(ext)s"),
        "--", url,
    ]
    launch_fn("yt", cmd, f"ytm {info.album}", None, lambda: retag_album(target, since, info.artist, info.album))


def ytmusic_album(
    info: AlbumSummary,
    report: Diagnosis,
    dest: Path,
    execute: bool,
    launch_fn: LaunchFn,
) -> int:
    """Fetch missing tracks from the official YouTube Music album."""
    artist = credited(info.artist)
    query = " ".join(f"{artist} {info.album}".split())
    search_url = "https://music.youtube.com/search?q=" + urllib.parse.quote(query) + "#albums"
    found = ytdlp_json(search_url)
    if not found:
        print("    ytm-miss search failed")
        return 0
    titles = [norm(t.title) for t in report.missing if t.title]
    expected = [t for t in titles + sorted(info.titles) if t]
    matched = _match_ytm_album(found, info, expected, artist)
    if not matched:
        print("    ytm-miss no matching album")
        return 0
    choice, url, tracks = matched
    picks = _pick_ytm_indices(tracks, report, titles)
    if not picks:
        print(f"    ytm-miss none of the missing tracks on {choice.get('title')}")
        return 0
    print(f"    {'ytm ' if execute else 'ytm?'} {len(picks)}/{len(report.missing)} <- {choice.get('title')}")
    if execute:
        _queue_ytm_download(info, url, picks, dest, launch_fn)
    return len(picks)


def _run_ytdl_track(target: Path, query: str, fmt: str, title: str) -> Path | None:
    cmd = [
        "yt-dlp", "--no-playlist", "--quiet", "--no-warnings",
        "--no-simulate", "--print", "after_move:filepath",
        "--match-filter", "duration < 1800",
        "-x", "--audio-format", fmt, "--audio-quality", "0",
        "-o", str(target / "%(id)s.%(ext)s"),
        "--", f"ytsearch1:{query}",
    ]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=600, check=False)
    except subprocess.TimeoutExpired:
        print(f"    yt-timeout {title}")
        return None
    out = [ln.strip() for ln in r.stdout.splitlines() if ln.strip()]
    got = Path(out[-1]) if r.returncode == 0 and out else None
    if got is None or not got.exists():
        print(f"    yt-miss {title}")
        return None
    return got


def _rename_yt_file(got: Path, want: ExpectedTrack) -> None:
    stem = safe_name(want.title)
    if want.track:
        stem = f"{want.disc}-{want.track:02d} - {stem}" if want.disc > 1 else f"{want.track:02d} - {stem}"
    final = got.with_name(stem + got.suffix)
    if final != got and not final.exists():
        got.rename(final)


def ytdl_one(info: AlbumSummary, want: ExpectedTrack, dest: Path, execute: bool, fmt: str) -> int:
    """Download a single missing track via yt-dlp ytsearch1."""
    title = want.title
    if not title:
        return 0
    if not execute:
        print(f"    yt?  {title}")
        return 1
    target = dest / safe_name(info.artist) / safe_name(info.album)
    try:
        target.mkdir(parents=True, exist_ok=True)
    except OSError as err:
        print(f"    error {err}", file=sys.stderr)
        return 0
    query = " ".join(f"{credited(info.artist)} {info.album} {title}".split())
    got = _run_ytdl_track(target, query, fmt, title)
    if got is not None:
        tagged = tag_file(got, info.artist, info.album, title, want.track)
        _rename_yt_file(got, want)
        print(f"    yt   {title}" + ("" if tagged else "  (untagged)"))
    return 1 if got is not None else 0

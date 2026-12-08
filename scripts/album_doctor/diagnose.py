"""MusicBrainz release lookup and missing-track diagnosis."""

from __future__ import annotations

import contextlib
import json
import re
import sys
from collections.abc import Callable

from album_doctor.deps import load_mb
from album_doctor.models import (
    CACHE,
    AlbumSummary,
    Diagnosis,
    ExpectedTrack,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    norm,
    parse_json,
    write_json_atomic,
)


def cached(key: str, fn: Callable[[], JsonValue]) -> JsonValue:
    """Return fn()'s JSON result, cached permanently on disk by key."""
    CACHE.mkdir(parents=True, exist_ok=True)
    f = CACHE / (re.sub(r"[^A-Za-z0-9]+", "_", key)[:180] + ".json")
    if f.exists():
        with contextlib.suppress(OSError, json.JSONDecodeError):
            return parse_json(f.read_text(encoding="utf-8"))
    val = fn()
    if val is not None:
        write_json_atomic(f, val)
    return val


def _parse_medium_tracks(medium: JsonObj, disc_fallback: int) -> list[JsonValue]:
    out: list[JsonValue] = []
    disc = int(str(medium.get("position", disc_fallback)))
    for raw_t in as_list(medium.get("track-list")):
        t = as_dict(raw_t)
        try:
            pos = int(str(t["position"]))
        except (KeyError, TypeError, ValueError):
            continue
        title = as_str(as_dict(t.get("recording")).get("title")) or as_str(t.get("title"))
        out.append({"disc": disc, "track": pos, "title": title})
    return out


def release_tracklist(mbid: str) -> list[ExpectedTrack] | None:
    """Fetch and cache the tracklist for a MusicBrainz release ID."""
    mb = load_mb()

    def fetch_it() -> JsonValue:
        try:
            r = mb.get_release_by_id(mbid, includes=["recordings", "media"])
        except (mb.MusicBrainzError, OSError, ValueError) as err:
            print(f"    mb lookup failed for {mbid}: {err}", file=sys.stderr)
            return None
        media = [as_dict(m) for m in as_list(as_dict(r.get("release")).get("medium-list"))]
        out: list[JsonValue] = [
            item for d, medium in enumerate(media, start=1) for item in _parse_medium_tracks(medium, d)
        ]
        return out or None

    raw = cached("rel-" + mbid, fetch_it)
    if not isinstance(raw, list):
        return None
    return [
        ExpectedTrack(
            disc=as_int(as_dict(t).get("disc"), 1),
            track=as_int(as_dict(t).get("track")),
            title=as_str(as_dict(t).get("title")),
        )
        for t in raw
    ]


def _best_release_id(releases: list[JsonValue], album: str, seen: int) -> str | None:
    best: tuple[tuple[bool, int, int], str] | None = None
    want = norm(album)
    for raw_r in releases:
        r = as_dict(raw_r)
        if norm(as_str(r.get("title"))) != want:
            continue
        count = sum(as_int(as_dict(m).get("track-count")) for m in as_list(r.get("medium-list")))
        if count < max(2, seen // 2):
            continue
        score = (count == seen, -abs(count - seen), int(as_str(r.get("ext:score"), "0")))
        if best is None or score > best[0]:
            best = (score, as_str(r.get("id")))
    return best[1] if best else None


def find_release(artist: str, album: str, seen: int) -> str | None:
    """Search MusicBrainz for the best-matching release MBID."""
    mb = load_mb()

    def fetch_it() -> JsonValue:
        try:
            res = mb.search_releases(artist=artist, release=album, limit=8, strict=False)
        except (mb.MusicBrainzError, OSError, ValueError):
            return None
        return _best_release_id(as_list(res.get("release-list")), album, seen)

    found = cached(f"search-{norm(artist)}-{norm(album)}-{seen}", fetch_it)
    return found if isinstance(found, str) and found else None


def by_title(info: AlbumSummary, expected: list[ExpectedTrack]) -> list[ExpectedTrack]:
    """Return expected tracks missing by normalized title."""
    return [t for t in expected if norm(t.title) not in info.titles]


def by_position(info: AlbumSummary, expected: list[ExpectedTrack]) -> list[ExpectedTrack]:
    """Return expected tracks missing by (disc, track) or flat position."""
    discs = {t.disc for t in expected}
    if len(discs) > 1 and len({d for d, _ in info.pos}) == 1:
        return [t for i, t in enumerate(expected, start=1) if i not in info.flat]
    return [t for t in expected if (t.disc, t.track) not in info.pos]


def _diagnose_mb(info: AlbumSummary, expected: list[ExpectedTrack], max_expected: int) -> Diagnosis | None:
    if info.count >= len(expected) or len(expected) > max_expected:
        return None
    titles = [norm(t.title) for t in expected]
    usable = all(titles) and len(set(titles)) == len(titles)
    reliable = usable and info.titled >= info.count * 0.8
    missing = by_title(info, expected) if reliable else by_position(info, expected)
    if not missing:
        return None
    return Diagnosis(
        source="musicbrainz" if reliable else "musicbrainz/pos",
        expected=len(expected),
        missing=tuple(missing),
    )


def diagnose(info: AlbumSummary, use_mb: bool, max_expected: int = 40) -> Diagnosis | None:
    """Determine which tracks are missing from an album via MusicBrainz or tag totals."""
    if not info.album:
        return None
    mbid = info.mbid or (find_release(info.artist, info.album, info.count) if use_mb else None)
    expected = release_tracklist(mbid) if mbid else None
    if expected:
        return _diagnose_mb(info, expected, max_expected)
    total = info.total
    if not total or not 2 <= total <= 30 or info.count >= total or info.count * 3 < total:
        return None
    missing = tuple(ExpectedTrack(1, n, "") for n in range(1, total + 1) if n not in info.flat)
    return Diagnosis("tags", total, missing) if missing else None

"""Typed MusicBrainz wrapper and artist/release-group lookups."""

from __future__ import annotations

import functools
import importlib
import json
import sys
import time
from typing import Protocol, cast

from music_scout.common import (
    CACHE,
    JsonObj,
    JsonValue,
    as_dict,
    as_float,
    as_int,
    as_list,
    as_str,
    cached,
    norm,
    parse_json,
    save,
)


class MusicBrainzError(Exception):
    """Runtime exception type exposed by musicbrainzngs."""


class MusicBrainzModule(Protocol):
    """Subset of musicbrainzngs used by music-scout."""

    MusicBrainzError: type[MusicBrainzError]

    def set_useragent(self, app: str, version: str, contact: str | None = None) -> None: ...

    def browse_release_groups(
        self,
        artist: str = "",
        release_type: list[str] | None = None,
        limit: int | None = None,
        offset: int | None = None,
    ) -> JsonObj: ...

    def search_artists(
        self,
        query: str = "",
        limit: int | None = None,
        artist: str = "",
    ) -> JsonObj: ...


@functools.lru_cache(maxsize=1)
def load_mb() -> MusicBrainzModule:
    """Lazily import and configure musicbrainzngs."""
    mod = cast(MusicBrainzModule, importlib.import_module("musicbrainzngs"))
    mod.set_useragent("music-scout", "1.0", "https://github.com/Ziad0dev/dots")
    return mod


def release_groups(mbid: str) -> list[JsonValue]:
    """Fetch all album/EP release groups for an artist MBID."""
    mb = load_mb()
    out: list[JsonValue] = []
    offset = 0
    while True:
        page = mb.browse_release_groups(
            artist=mbid, release_type=["album", "ep"], limit=100, offset=offset
        )
        got = [as_dict(item) for item in as_list(page.get("release-group-list"))]
        out.extend(
            {
                "id": as_str(g.get("id")),
                "title": as_str(g.get("title")),
                "date": as_str(g.get("first-release-date")),
                "type": as_str(g.get("primary-type")),
                "secondary": as_list(g.get("secondary-type-list")),
            }
            for g in got
        )
        offset += len(got)
        if not got or offset >= as_int(page.get("release-group-count")):
            return out


def _load_artist_meta() -> dict[str, JsonObj]:
    f = CACHE / "artist-meta.json"
    try:
        raw = as_dict(parse_json(f.read_text(encoding="utf-8")))
    except (OSError, ValueError):
        return {}
    return {k: as_dict(v) for k, v in raw.items()}


def departed(mbids: list[str]) -> set[str]:
    """Return MBIDs of individual people who have died."""
    mb = load_mb()
    f = CACHE / "artist-meta.json"
    meta = _load_artist_meta()
    now = time.time()
    todo = [m for m in mbids if now - as_float(meta.get(m, {}).get("at")) > 90 * 86400]
    for i in range(0, len(todo), 40):
        batch = todo[i : i + 40]
        try:
            res = mb.search_artists(query="arid:(" + " OR ".join(batch) + ")", limit=100)
            hits = [as_dict(a) for a in as_list(res.get("artist-list"))]
        except mb.MusicBrainzError as err:
            print(f"artist lookup: {err}", file=sys.stderr)
            continue
        for m in batch:
            meta[m] = {"at": now, "dead": False}
        for a in hits:
            life = as_dict(a.get("life-span"))
            meta[as_str(a.get("id"))] = {
                "at": now,
                "dead": a.get("type") == "Person" and life.get("ended") == "true",
            }
        save(f, json.dumps(meta))
    return {m for m in mbids if bool(meta.get(m, {}).get("dead"))}


def resolve(name: str, track_artists: dict[str, str]) -> str:
    """Resolve an artist name to a MusicBrainz ID via library or MB search."""
    mbid = track_artists.get(norm(name))
    if mbid:
        return mbid
    mb = load_mb()

    def search() -> JsonValue:
        hits = [as_dict(a) for a in as_list(mb.search_artists(artist=name, limit=1).get("artist-list"))]
        if hits and int(as_str(hits[0].get("ext:score"), "0")) >= 90:
            return as_str(hits[0].get("id"))
        return ""

    return as_str(cached("artist:" + norm(name), 30 * 86400, search))

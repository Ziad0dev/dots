"""Spotify export ingestion for extended streaming history and account data."""

from __future__ import annotations

import argparse
import datetime
import json
import re
import sys
import urllib.parse
import zipfile
from pathlib import Path

from music_scout.common import (
    NOT_MINE,
    PLAYS,
    SAVED,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    edition,
    norm,
    parse_json,
    primary,
    save,
    song,
)


def export_json(src: str | Path, pattern: str) -> list[JsonValue]:
    """Parse JSON files matching pattern inside a Spotify export zip or directory."""
    path = Path(src)
    if path.is_dir():
        return [
            parse_json(f.read_bytes())
            for f in sorted(path.rglob("*.json"))
            if re.search(pattern, f.as_posix())
        ]
    with zipfile.ZipFile(path) as z:
        return [parse_json(z.read(n)) for n in sorted(z.namelist()) if re.search(pattern, n)]


def _accumulate_history(
    rows: list[JsonObj], year_ago: str, recent: str
) -> tuple[
    dict[str, list[JsonValue]],
    dict[tuple[str, str], list[JsonValue]],
    dict[tuple[str, str], list[JsonValue]],
]:
    artists: dict[str, list[JsonValue]] = {}
    albums: dict[tuple[str, str], list[JsonValue]] = {}
    tracks: dict[tuple[str, str], list[JsonValue]] = {}
    for r in rows:
        ts = as_str(r.get("ts"))
        gain = 4 if ts >= year_ago else 1
        name = as_str(r.get("master_metadata_album_artist_name"))
        a = artists.setdefault(norm(name), [name, 0, 0])
        a[1] = as_int(a[1]) + gain
        a[2] = as_int(a[2]) + 1
        album = as_str(r.get("master_metadata_album_album_name"))
        if album:
            b = albums.setdefault((norm(name), edition(album)), [name, album, 0, 0])
            b[2] = as_int(b[2]) + gain
            b[3] = as_int(b[3]) + 1
            if len(album) < len(as_str(b[1])):
                b[1] = album
        title = as_str(r.get("master_metadata_track_name"))
        t = tracks.setdefault((primary(name), song(title)), [name, title, album, 0, "", 0, {}])
        t[3] = as_int(t[3]) + 1
        t[4] = max(as_str(t[4]), ts)
        t[5] = as_int(t[5]) + int(ts >= recent)
        years = as_dict(t[6])
        yr = ts[:4]
        years[yr] = as_int(years.get(yr)) + 1
    return artists, albums, tracks


def read_history(rows: list[JsonObj], src: str) -> None:
    """Summarize Spotify extended streaming history into plays.json."""
    filtered = [
        r
        for r in rows
        if r.get("master_metadata_track_name")
        and r.get("master_metadata_album_artist_name")
        and as_int(r.get("ms_played")) >= 30000
    ]
    if not filtered:
        print(f"no plays of 30 seconds or more in the streaming history in {src}", file=sys.stderr)
        return
    newest = max(as_str(r.get("ts")) for r in filtered)
    year_ago = str(int(newest[:4]) - 1) + newest[4:]
    recent = (datetime.datetime.fromisoformat(newest) - datetime.timedelta(days=90)).strftime(
        "%Y-%m-%dT%H:%M:%SZ"
    )
    artists, albums, tracks = _accumulate_history(filtered, year_ago, recent)
    albums_list = [b for b in albums.values() if as_int(b[3]) >= 5]
    albums_list.sort(key=lambda b: as_int(b[2]), reverse=True)
    tracks_list = [t for t in tracks.values() if as_int(t[3]) >= 2]
    tracks_list.sort(key=lambda t: as_int(t[3]), reverse=True)
    albums_sorted: list[JsonValue] = list(albums_list)
    tracks_sorted: list[JsonValue] = list(tracks_list)
    payload: JsonObj = {
        "through": newest,
        "artists": {k: v for k, v in artists.items() if as_int(v[2]) >= 3},
        "albums": albums_sorted,
        "tracks": tracks_sorted,
    }
    save(PLAYS, json.dumps(payload, ensure_ascii=False))
    print(
        f"{len(filtered)} plays of {len(artists)} artists through {newest[:10]} -> {PLAYS}",
        file=sys.stderr,
    )


class _TrackTable:
    def __init__(self) -> None:
        self.table: list[list[str]] = []
        self.index: dict[tuple[str, str, str], int] = {}

    def ref(self, artist: str, title: str, album: str) -> int:
        key = (primary(artist), song(title), edition(album))
        if key not in self.index:
            self.index[key] = len(self.table)
            self.table.append([artist, title, album])
        return self.index[key]

    def item_ref(self, item: JsonObj) -> int | None:
        track = as_dict(item.get("track"))
        if track:
            return self.ref(
                as_str(track.get("artistName")),
                as_str(track.get("trackName")),
                as_str(track.get("albumName")),
            )
        parts = as_str(as_dict(item.get("localTrack")).get("uri")).split(":")
        if len(parts) >= 5 and parts[4]:
            a, b, t = (urllib.parse.unquote_plus(p) for p in parts[2:5])
            return self.ref(a, t, b)
        return None


def _merge_playlist_versions(tbl: _TrackTable, versions: list[JsonObj]) -> list[JsonValue]:
    versions.sort(key=lambda p: as_str(p.get("lastModifiedDate")), reverse=True)
    seen: set[int] = set()
    refs: list[JsonValue] = []
    for p in versions:
        for item in as_list(p.get("items")):
            r = tbl.item_ref(as_dict(item))
            if r is not None and r not in seen:
                seen.add(r)
                refs.append(r)
    return refs


def read_account(lists: list[JsonObj], lib: JsonObj) -> None:
    """Summarize Spotify playlists, liked songs, and saved albums into spotify-library.json."""
    tbl = _TrackTable()
    groups: dict[str, list[JsonObj]] = {}
    for p in lists:
        name = re.sub(r"\s*\(\d+\)$", "", as_str(p.get("name")).strip()) or "Untitled"
        if not NOT_MINE.search(name):
            groups.setdefault(name, []).append(p)
    out: list[JsonObj] = []
    for name, versions in groups.items():
        refs = _merge_playlist_versions(tbl, versions)
        if refs:
            out.append(
                {
                    "name": name,
                    "modified": as_str(versions[0].get("lastModifiedDate")),
                    "tracks": refs,
                }
            )
    out.sort(key=lambda p: as_str(p.get("modified")), reverse=True)
    liked = [
        tbl.ref(as_str(t.get("artist")), as_str(t.get("track")), as_str(t.get("album")))
        for t in (as_dict(x) for x in as_list(lib.get("tracks")))
    ]
    albums = [
        [as_str(a.get("artist")), as_str(a.get("album"))]
        for a in (as_dict(x) for x in as_list(lib.get("albums")))
    ]
    save(
        SAVED,
        json.dumps(
            {"tracks": tbl.table, "liked": liked, "albums": albums, "playlists": out},
            ensure_ascii=False,
        ),
    )
    print(
        f"{len(out)} playlists, {len(liked)} liked songs, {len(albums)} saved albums -> {SAVED}",
        file=sys.stderr,
    )


def _ingest_export(
    src: str,
    history: dict[tuple[JsonValue, JsonValue, JsonValue], JsonObj],
    lists: list[JsonObj],
) -> JsonObj:
    for part in export_json(src, r"Streaming_History_Audio_[^/]*\.json$"):
        for raw_r in as_list(part):
            r = as_dict(raw_r)
            key = (
                r.get("ts"),
                r.get("spotify_track_uri") or r.get("master_metadata_track_name"),
                r.get("ms_played"),
            )
            history[key] = r
    for part in export_json(src, r"(?:^|/)Playlist\d+\.json$"):
        lists.extend(as_dict(p) for p in as_list(as_dict(part).get("playlists")))
    lib: JsonObj = {}
    for raw_lib in export_json(src, r"(?:^|/)YourLibrary\.json$"):
        lib = as_dict(raw_lib)
    return lib


def cmd_spotify(args: argparse.Namespace) -> int:
    """Ingest one or more Spotify export zip files or unpacked folders."""
    exports: list[str] = [str(x) for x in args.export]
    history: dict[tuple[JsonValue, JsonValue, JsonValue], JsonObj] = {}
    lists: list[JsonObj] = []
    lib: JsonObj = {}
    for src in exports:
        if found_lib := _ingest_export(src, history, lists):
            lib = found_lib
    if not (history or lists or lib):
        sys.exit(
            "no Streaming_History_Audio_*.json, Playlist*.json or YourLibrary.json in "
            + ", ".join(exports)
        )
    if history:
        read_history(list(history.values()), ", ".join(exports))
    if lists or lib:
        read_account(lists, lib)
    return 0

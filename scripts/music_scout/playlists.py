"""Local shelf matching, M3U8 playlist generation, and mixes."""

from __future__ import annotations

import argparse
import contextlib
import datetime
import fcntl
import os
import re
import sqlite3
import sys
from collections.abc import Iterable
from pathlib import Path

from music_scout.common import (
    CACHE,
    FORMATS,
    JF_TOKEN,
    LIBRARY,
    PLAYLISTS,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    edition,
    lead,
    music_dir,
    norm,
    plays,
    primary,
    save,
    saved,
    song,
)
from music_scout.jellyfin import ShelfTrack, jellyfin_sync
from music_scout.listenbrainz import recent_listens


class Shelf:
    """Index of library files by (artist, recording)."""

    def __init__(self) -> None:
        if not LIBRARY.exists():
            sys.exit(f"no beets library at {LIBRARY}")
        root = music_dir()
        db = sqlite3.connect(f"file:{LIBRARY}?mode=ro", uri=True)
        self.by: dict[tuple[str, str], list[ShelfTrack]] = {}
        self.joint: dict[tuple[str, str], list[ShelfTrack]] = {}
        query = "select path, artist, albumartist, title, album, length, format from items"
        for path, artist, albumartist, title, album, length, fmt in db.execute(query):
            p = Path(os.fsdecode(path))
            row = ShelfTrack(
                edition_key=edition(str(album or "")),
                format_rank=FORMATS.get(str(fmt or ""), 4),
                path=str(p if p.is_absolute() else root / p),
                artist=str(artist or ""),
                title=str(title or ""),
                length=round(float(length or 0)),
            )
            names = {
                norm(row.artist),
                primary(row.artist),
                norm(str(albumartist or "")),
                primary(str(albumartist or "")),
            }
            for a in names - {""}:
                self.by.setdefault((a, song(row.title)), []).append(row)
            for a in {lead(row.artist), lead(str(albumartist or ""))} - names - {""}:
                self.joint.setdefault((a, song(row.title)), []).append(row)

    def find(self, artist: str, title: str, album: str = "") -> ShelfTrack | None:
        """Find the best matching file for a track, preferring same album and lossless."""
        ed = edition(album)
        s_title = song(title)
        rows = (
            self.by.get((norm(artist), s_title))
            or self.by.get((primary(artist), s_title))
            or [r for r in self.joint.get((lead(artist), s_title), []) if r.edition_key == ed]
        )
        if not rows:
            return None
        return min(rows, key=lambda r: (r.edition_key != ed, r.format_rank))

    def pick(self, tracks: Iterable[list[JsonValue]], limit: int | None = None) -> list[ShelfTrack]:
        """Resolve an ordered sequence of track rows to unique library files."""
        out: list[ShelfTrack] = []
        seen: set[str] = set()
        for t in tracks:
            if len(t) < 2:
                continue
            r = self.find(as_str(t[0]), as_str(t[1]), as_str(t[2]) if len(t) > 2 else "")
            if r and r.path not in seen:
                seen.add(r.path)
                out.append(r)
                if limit and len(out) >= limit:
                    break
        return out


def m3u_name(name: str, taken: set[str]) -> str:
    """Return a unique, filesystem-safe .m3u8 filename."""
    base = re.sub(r'[\x00-\x1f"*/:<>?\\|]', "_", name).strip(" .")[:120] or "Untitled"
    candidate, n = base, 1
    while candidate.casefold() in taken:
        n += 1
        candidate = f"{base} {n}"
    taken.add(candidate.casefold())
    return candidate + ".m3u8"


def write_m3u(f: Path, title: str, rows: list[ShelfTrack]) -> bool:
    """Write an M3U8 playlist if its contents changed; return True if modified."""

    def clean(s: str) -> str:
        return s.replace("\r", " ").replace("\n", " ")

    lines = ["#EXTM3U", f"#PLAYLIST:{clean(title)}"]
    lines.extend(
        f"#EXTINF:{r.length or -1},{clean(r.artist)} - {clean(r.title)}\n{clean(r.path)}"
        for r in rows
    )
    text = "\n".join(lines) + "\n"
    with contextlib.suppress(OSError):
        if f.read_text(encoding="utf-8") == text:
            return False
    save(f, text)
    return True


def _yearly_mixes(shelf: Shelf, tracks: list[list[JsonValue]]) -> dict[str, list[ShelfTrack]]:
    out: dict[str, list[ShelfTrack]] = {}
    years = sorted({y for t in tracks if len(t) > 6 for y in as_dict(t[6])}, reverse=True)
    for year in years:
        ranked = sorted(
            (t for t in tracks if len(t) > 6 and as_int(as_dict(t[6]).get(year)) >= 2),
            key=lambda t: as_int(as_dict(t[6]).get(year)),
            reverse=True,
        )
        out[f"Top 50 · {year}"] = shelf.pick(ranked, 50)
    return out


def mixes(shelf: Shelf, history: JsonObj, lib: JsonObj) -> dict[str, list[ShelfTrack]]:
    """Build automatic mixes from Spotify history, liked songs, and recent listens."""
    out: dict[str, list[ShelfTrack]] = {}
    lib_tracks = [as_list(t) for t in as_list(lib.get("tracks"))]
    liked = [as_int(i) for i in as_list(lib.get("liked"))]
    if liked:
        out["Liked Songs"] = shelf.pick(lib_tracks[i] for i in liked)
    tracks = [as_list(t) for t in as_list(history.get("tracks"))]
    if tracks:
        out["Top 100"] = shelf.pick(tracks, 100)
        out.update(_yearly_mixes(shelf, tracks))
    recent_raw = recent_listens(90)
    recent: list[list[JsonValue]] = (
        [as_list(r) for r in recent_raw]
        if recent_raw is not None
        else [[*t[:3], t[5]] for t in tracks if len(t) > 5 and as_int(t[5])]
    )
    out["On Repeat"] = shelf.pick(
        sorted((t for t in recent if len(t) > 3 and as_int(t[3]) >= 2), key=lambda t: as_int(t[3]), reverse=True),
        50,
    )
    if tracks:
        lately = {(primary(as_str(t[0])), song(as_str(t[1]))) for t in recent if len(t) >= 2}
        year_ago = (datetime.datetime.now(datetime.UTC) - datetime.timedelta(days=365)).strftime(
            "%Y-%m-%dT%H:%M:%SZ"
        )
        out["Forgotten Favourites"] = shelf.pick(
            (
                t
                for t in tracks
                if len(t) >= 5
                and as_int(t[3]) >= 10
                and as_str(t[4]) < year_ago
                and (primary(as_str(t[0])), song(as_str(t[1]))) not in lately
            ),
            100,
        )
    return out


def _prune_stale_m3u(written: dict[Path, set[str]]) -> None:
    for d, names in written.items():
        for f in d.glob("*.m3u8") if d.is_dir() else ():
            if f.stem.casefold() not in names:
                f.unlink()


def _write_playlist_tree(
    shelf: Shelf,
    history: JsonObj,
    lib: JsonObj,
    out_dir: Path,
    min_tracks: int,
) -> tuple[dict[Path, set[str]], int, int, int, list[tuple[str, str, list[ShelfTrack]]]]:
    lib_tracks = [as_list(t) for t in as_list(lib.get("tracks"))]
    spotify_lists = (
        (
            as_str(as_dict(p).get("name")),
            shelf.pick(lib_tracks[as_int(i)] for i in as_list(as_dict(p).get("tracks"))),
        )
        for p in as_list(lib.get("playlists"))
    )
    written: dict[Path, set[str]] = {}
    changed, waiting, total_tracks = 0, 0, 0
    synced: list[tuple[str, str, list[ShelfTrack]]] = []
    for folder, lists in (("Mixes", mixes(shelf, history, lib).items()), ("Spotify", spotify_lists)):
        taken = written.setdefault(out_dir / folder, set())
        for title, rows in lists:
            if len(rows) < min_tracks:
                waiting += int(folder == "Spotify")
                continue
            f = out_dir / folder / m3u_name(title, taken)
            changed += int(write_m3u(f, title, rows))
            total_tracks += len(rows)
            synced.append((f"{folder}/{f.stem}", title, rows))
    _prune_stale_m3u(written)
    return written, changed, waiting, total_tracks, synced


def cmd_playlists(args: argparse.Namespace) -> int:
    """Write Spotify playlists and mixes as .m3u8 files and optionally sync to Jellyfin."""
    history, lib = plays(), saved()
    if not (as_list(history.get("tracks")) or as_list(lib.get("playlists")) or as_list(lib.get("liked"))):
        if args.quiet:
            return 0
        sys.exit(
            "no Spotify data yet: music-scout spotify my_spotify_data.zip "
            "(the streaming history and/or the account data)"
        )
    lock_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or CACHE)
    lock_dir.mkdir(parents=True, exist_ok=True)
    with (lock_dir / "music-scout-playlists.lock").open("w", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        out_dir = Path(str(args.out)) if args.out else PLAYLISTS
        written, changed, waiting, tracks, synced = _write_playlist_tree(
            Shelf(), history, lib, out_dir, int(args.min)
        )
        count = sum(len(n) for n in written.values())
        if not args.quiet or changed:
            print(
                f"{count} playlists ({changed} changed, {tracks} tracks) in {out_dir}; "
                f"{waiting} Spotify playlists have fewer than {args.min} tracks in the library yet",
                file=sys.stderr,
            )
        if JF_TOKEN.exists() and not args.no_jellyfin:
            try:
                jellyfin_sync(synced, str(args.jellyfin_user), bool(args.quiet))
            except (OSError, ValueError, KeyError) as err:
                print(f"Jellyfin: {err}", file=sys.stderr)
                return 1
    return 0

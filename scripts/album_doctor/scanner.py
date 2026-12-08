"""Library scanning, SQLite tag index, grouping, and album summaries."""

from __future__ import annotations

import json
import os
import sqlite3
import sys
from collections import defaultdict
from pathlib import Path

from album_doctor.deps import read_track
from album_doctor.models import (
    AUDIO,
    CACHE,
    LOSSLESS,
    AlbumKey,
    AlbumSummary,
    JsonObj,
    TrackInfo,
    as_dict,
    as_float,
    as_int,
    as_str,
    norm,
    parse_json,
)


def open_index() -> sqlite3.Connection:
    """Open (or create) the SQLite tag cache."""
    CACHE.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(CACHE / "index.sqlite")
    db.execute(
        "CREATE TABLE IF NOT EXISTS files "
        "(path TEXT PRIMARY KEY, mtime REAL, size INTEGER, tags TEXT)"
    )
    return db


def _track_from_cache(path: Path, raw: str) -> TrackInfo | None:
    try:
        d = as_dict(parse_json(raw))
    except json.JSONDecodeError:
        return None
    if "length" not in d:
        return None
    raw_track, raw_total = d.get("track"), d.get("total")
    return TrackInfo(
        path=path,
        length=as_float(d.get("length")),
        album=as_str(d.get("album")),
        artist=as_str(d.get("artist")),
        title=as_str(d.get("title")),
        track=as_int(raw_track) if raw_track is not None else None,
        total=as_int(raw_total) if raw_total is not None else None,
        disc=as_int(d.get("disc"), 1) or 1,
        mbid=as_str(d.get("mbid")),
    )


def _track_to_json(tr: TrackInfo) -> str:
    payload: JsonObj = {
        "length": tr.length,
        "album": tr.album,
        "artist": tr.artist,
        "title": tr.title,
        "track": tr.track,
        "total": tr.total,
        "disc": tr.disc,
        "mbid": tr.mbid,
    }
    return json.dumps(payload)


def _scan_file(
    f: Path,
    known: dict[str, tuple[str, float, int, str]],
    db: sqlite3.Connection,
) -> tuple[TrackInfo | None, bool]:
    try:
        st = f.stat()
    except OSError:
        return None, False
    key = str(f)
    row = known.get(key)
    if row and row[1] == st.st_mtime and row[2] == st.st_size:
        cached_tr = _track_from_cache(f, row[3])
        if cached_tr is not None:
            return cached_tr, False
    tr = read_track(f)
    if tr is None:
        return None, False
    db.execute(
        "INSERT OR REPLACE INTO files VALUES (?,?,?,?)",
        (key, st.st_mtime, st.st_size, _track_to_json(tr)),
    )
    return tr, True


def _audio_files(root: Path, skip_set: set[str]) -> list[Path]:
    found: list[Path] = []
    for dirpath, dirnames, files in os.walk(root):
        dirnames[:] = [d for d in dirnames if str(Path(dirpath) / d) not in skip_set]
        for name in files:
            f = Path(dirpath) / name
            if f.suffix.lower() in AUDIO:
                found.append(f)
    return found


def _prune_gone_files(
    db: sqlite3.Connection,
    known: dict[str, tuple[str, float, int, str]],
    seen: set[str],
    root: Path,
) -> int:
    gone = [k for k in known if k not in seen and Path(k).is_relative_to(root)]
    for k in gone:
        db.execute("DELETE FROM files WHERE path = ?", (k,))
    db.commit()
    return len(gone)


def scan(
    root: Path,
    db: sqlite3.Connection | None = None,
    verbose: bool = False,
    skip: tuple[Path, ...] = (),
) -> list[TrackInfo]:
    """Walk root and return TrackInfo for every audio file, using the SQLite cache."""
    db = db or open_index()
    root_path = Path(root)
    known: dict[str, tuple[str, float, int, str]] = {
        str(r[0]): (str(r[0]), float(r[1]), int(r[2]), str(r[3]))
        for r in db.execute("SELECT path, mtime, size, tags FROM files")
    }
    out: list[TrackInfo] = []
    fresh = 0
    seen: set[str] = set()
    for f in _audio_files(root_path, {str(Path(s)) for s in skip}):
        seen.add(str(f))
        tr, was_fresh = _scan_file(f, known, db)
        if tr is not None:
            out.append(tr)
        if was_fresh:
            fresh += 1
            if fresh % 200 == 0:
                db.commit()
    n_gone = _prune_gone_files(db, known, seen, root_path)
    if verbose:
        print(f"{len(out)} tracks ({fresh} re-read, {n_gone} gone)", file=sys.stderr)
    return out


def group(tracks: list[TrackInfo], mixed: int = 4) -> dict[AlbumKey, list[TrackInfo]]:
    """Group tracks into albums, separating mixed/playlist directories."""
    per_dir: dict[Path, list[TrackInfo]] = defaultdict(list)
    for t in tracks:
        per_dir[t.path.parent].append(t)
    albums: dict[AlbumKey, list[TrackInfo]] = defaultdict(list)
    for d, items in per_dir.items():
        ids: set[AlbumKey] = {t.mbid or (norm(t.artist), norm(t.album)) for t in items}
        ids.discard(("", ""))
        if len(ids) >= mixed:
            for t in items:
                albums[("loose", str(d), norm(t.album) or t.path.stem)].append(t)
            continue
        ident: AlbumKey = next(iter(ids)) if len(ids) == 1 else ("dir", str(d))
        albums[ident].extend(items)
    return albums


def _most_common_str(values: list[str]) -> str:
    counts: dict[str, int] = defaultdict(int)
    for v in values:
        if v:
            counts[v] += 1
    return max(counts, key=lambda k: counts[k]) if counts else ""


def _most_common_int(values: list[int | None]) -> int | None:
    counts: dict[int, int] = defaultdict(int)
    for v in values:
        if v:
            counts[v] += 1
    return max(counts, key=lambda k: counts[k]) if counts else None


def summarise(tracks: list[TrackInfo]) -> AlbumSummary:
    """Build an AlbumSummary from a group of tracks."""
    exts = {t.path.suffix.lower() for t in tracks}
    titled = [t for t in tracks if t.title]
    return AlbumSummary(
        album=_most_common_str([t.album for t in tracks]),
        artist=_most_common_str([t.artist for t in tracks]),
        mbid=_most_common_str([t.mbid for t in tracks]),
        dirs=tuple(sorted({t.path.parent for t in tracks})),
        count=len(tracks),
        titles=frozenset(norm(t.title) for t in titled),
        titled=len(titled),
        pos=frozenset((t.disc, t.track) for t in tracks if t.track),
        flat=frozenset(t.track for t in tracks if t.track),
        total=_most_common_int([t.total for t in tracks]),
        lossless=bool(exts & LOSSLESS),
        ext=min(exts).lstrip(".") if exts else "flac",
    )

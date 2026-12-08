"""Lazy typed wrappers for musicbrainzngs and mutagen."""

from __future__ import annotations

import contextlib
import functools
import importlib
import re
from collections.abc import Mapping
from pathlib import Path
from typing import Protocol, cast

from album_doctor.models import AUDIO, UUID, JsonObj, TrackInfo


class MusicBrainzError(Exception):
    """Runtime exception raised by musicbrainzngs."""


class MusicBrainzModule(Protocol):
    """Subset of musicbrainzngs used by album-doctor."""

    MusicBrainzError: type[MusicBrainzError]

    def set_useragent(self, app: str, version: str, contact: str | None = None) -> None: ...

    def get_release_by_id(
        self, release_id: str, includes: list[str] | None = None
    ) -> JsonObj: ...

    def search_releases(
        self,
        artist: str = "",
        release: str = "",
        limit: int | None = None,
        strict: bool = False,
    ) -> JsonObj: ...


class MutagenError(Exception):
    """Runtime exception raised by mutagen."""


class MutagenInfo(Protocol):
    """Subset of mutagen StreamInfo."""

    length: float


class MutagenFile(Protocol):
    """Subset of mutagen FileType."""

    tags: Mapping[str, object] | None
    info: MutagenInfo | None

    def add_tags(self) -> None: ...

    def __setitem__(self, key: str, value: object) -> None: ...

    def save(self) -> None: ...


class MutagenModule(Protocol):
    """Subset of top-level mutagen module."""

    MutagenError: type[MutagenError]

    def File(self, filename: Path | str, *, easy: bool = False) -> MutagenFile | None: ...


@functools.lru_cache(maxsize=1)
def load_mb() -> MusicBrainzModule:
    """Lazily import and configure musicbrainzngs."""
    mod = cast(MusicBrainzModule, importlib.import_module("musicbrainzngs"))
    mod.set_useragent("album-doctor", "1.0", "https://github.com/Ziad0dev/dots")
    return mod


@functools.lru_cache(maxsize=1)
def load_mutagen() -> MutagenModule:
    """Lazily import mutagen."""
    return cast(MutagenModule, importlib.import_module("mutagen"))


def _first(tags: Mapping[str, object], *keys: str) -> str:
    for k in keys:
        v = tags.get(k)
        if v:
            if isinstance(v, list):
                items = cast(list[object], v)
                return str(items[0]) if items else ""
            return str(v)
    return ""


def _parse_pos(raw: str) -> int | None:
    if not raw:
        return None
    m = re.match(r"\s*(\d+)", raw)
    return int(m.group(1)) if m else None


def _parse_total(raw: str) -> int | None:
    m = re.search(r"/\s*(\d+)", raw)
    return int(m.group(1)) if m else None


def read_track(path: Path) -> TrackInfo | None:
    """Read tags and duration from an audio file via mutagen."""
    mut = load_mutagen()
    try:
        f = mut.File(path, easy=True)
    except (mut.MutagenError, OSError, ValueError):
        return None
    if f is None:
        return None
    t = f.tags or {}
    num = _first(t, "tracknumber")
    try:
        length = round(float(f.info.length), 1) if f.info is not None else 0.0
    except (AttributeError, TypeError, ValueError):
        length = 0.0
    raw_mbid = _first(t, "musicbrainz_albumid")
    return TrackInfo(
        path=path,
        length=length,
        album=_first(t, "album"),
        artist=_first(t, "albumartist", "artist"),
        title=_first(t, "title"),
        track=_parse_pos(num) or _parse_pos(path.stem),
        total=_parse_total(num) or _parse_pos(_first(t, "tracktotal", "totaltracks")),
        disc=_parse_pos(_first(t, "discnumber")) or 1,
        mbid=raw_mbid if UUID.match(raw_mbid) else "",
    )


def _set_tag(f: MutagenFile, mut: MutagenModule, key: str, val: str) -> None:
    try:
        f[key] = [val]
    except (mut.MutagenError, KeyError, TypeError, ValueError):
        with contextlib.suppress(mut.MutagenError, KeyError, TypeError, ValueError):
            f[key] = val


def _open_mutagen_file(path: Path, mut: MutagenModule) -> MutagenFile | None:
    try:
        return mut.File(path, easy=True)
    except (mut.MutagenError, OSError, ValueError):
        return None


def tag_file(path: Path, artist: str, album: str, title: str, track: int | None) -> bool:
    """Write basic tags onto a downloaded audio file."""
    mut = load_mutagen()
    f = _open_mutagen_file(path, mut)
    if f is None:
        return False
    if f.tags is None:
        with contextlib.suppress(mut.MutagenError, ValueError):
            f.add_tags()
    fields = (
        ("artist", artist),
        ("albumartist", artist),
        ("album", album),
        ("title", title),
        ("tracknumber", str(track) if track else ""),
    )
    for key, val in fields:
        if val:
            _set_tag(f, mut, key, val)
    try:
        f.save()
    except (mut.MutagenError, OSError, ValueError):
        return False
    return True


def _retag_one(f: Path, mut: MutagenModule, since: float, artist: str, album: str) -> None:
    with contextlib.suppress(mut.MutagenError, OSError, ValueError, KeyError):
        if f.stat().st_mtime < since:
            return
        m = mut.File(f, easy=True)
        if m is None:
            return
        if m.tags is None:
            m.add_tags()
        m["album"] = [album]
        if artist:
            m["albumartist"] = [artist]
        m.save()


def retag_album(target: Path, since: float, artist: str, album: str) -> None:
    """Tag newly downloaded audio files in target with album and albumartist."""
    mut = load_mutagen()
    for f in target.iterdir():
        if f.suffix.lower() in AUDIO:
            _retag_one(f, mut, since, artist, album)

#!/usr/bin/env python3
"""Exit 0 when every file given is audio with artist and album tags, 1 otherwise.

With --one-album, exit 0 when every file carries the same album instead.
"""

from __future__ import annotations

import importlib
import sys
from collections.abc import Mapping
from typing import Protocol, cast

ALBUM: tuple[str, ...] = ("album", "TALB", "WM/AlbumTitle", "\xa9alb")
ARTIST: tuple[str, ...] = ("artist", "albumartist", "TPE1", "TPE2", "Author", "WM/AlbumArtist", "\xa9ART", "aART")
ALBUMARTIST: tuple[str, ...] = ("albumartist", "TPE2", "WM/AlbumArtist", "aART")


class _AudioFile(Protocol):
    tags: Mapping[str, object] | None


class _MutagenMod(Protocol):
    def File(self, path: str, *, easy: bool = False) -> _AudioFile | None: ...
    MutagenError: type[Exception]


_mutagen = cast(_MutagenMod, importlib.import_module("mutagen"))


def values(tags: Mapping[str, object], key: str) -> list[object]:
    try:
        v = tags[key]
    except (KeyError, ValueError, TypeError):
        return []
    text: object = getattr(v, "text", v)
    return list(cast(list[object], text)) if isinstance(text, list) else [text]


def first(tags: Mapping[str, object], keys: tuple[str, ...]) -> str:
    for k in keys:
        for v in values(tags, k):
            if text := str(v).strip():
                return text
    return ""


def read_tags(path: str) -> Mapping[str, object] | None:
    try:
        f = _mutagen.File(path, easy=True)
    except (OSError, ValueError, TypeError, _mutagen.MutagenError):
        return None
    return f.tags if (f is not None and f.tags) else None


def tagged(path: str) -> bool:
    tags = read_tags(path)
    return tags is not None and bool(first(tags, ALBUM)) and bool(first(tags, ARTIST))


def album(path: str) -> tuple[str, str]:
    """(album artist, album), case-folded; the artist is '' when untagged."""
    tags = read_tags(path)
    if tags is None:
        return ("", "")
    return (first(tags, ALBUMARTIST).casefold(), first(tags, ALBUM).casefold())


def main(args: list[str]) -> int:
    if args[:1] == ["--one-album"]:
        keys = {album(p) for p in args[1:]}
        if any(not name for _, name in keys):
            return 1
        if all(artist for artist, _ in keys):
            return 0 if len(keys) == 1 else 1
        return 0 if len({name for _, name in keys}) == 1 else 1
    bad = [p for p in args if not tagged(p)]
    for p in bad:
        print(f"no artist/album tags: {p}", file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

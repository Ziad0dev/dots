"""Constants, frozen dataclasses, text matching, and filesystem helpers."""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import re
import shutil
import sys
import unicodedata
from collections.abc import Generator
from dataclasses import dataclass
from pathlib import Path
from typing import cast

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type JsonObj = dict[str, JsonValue]
type AlbumKey = str | tuple[str, ...]

UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", re.I)
AUDIO = frozenset(
    {
        ".flac",
        ".mp3",
        ".m4a",
        ".ogg",
        ".opus",
        ".wav",
        ".wv",
        ".aiff",
        ".aif",
        ".aac",
        ".ape",
        ".alac",
        ".mp4",
        ".m4b",
        ".wma",
    }
)
LOSSLESS = frozenset({".flac", ".wav", ".wv", ".aiff", ".aif", ".ape", ".alac"})
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "album-doctor"
VARIOUS = frozenset({"various artists", "various", "va", "soundtrack"})
SEARCH_GAP = float(os.environ.get("ALBUM_DOCTOR_SEARCH_GAP", "4"))
STOP = frozenset(
    {
        "the",
        "and",
        "vol",
        "disc",
        "edition",
        "deluxe",
        "remaster",
        "remastered",
        "version",
        "flac",
        "mp3",
        "web",
    }
)
LEAD = re.compile(r"^[\s\-_.\[\(]*(?:[a-dA-D]?\d{1,3}|[a-dA-D])[\s\-_.\)\]]+")
PARALLEL: dict[str, int] = {
    "slsk": int(os.environ.get("ALBUM_DOCTOR_PARALLEL", "10")),
    "yt": int(os.environ.get("ALBUM_DOCTOR_YT_PARALLEL", "3")),
}


@dataclass(frozen=True, slots=True)
class TrackInfo:
    """Normalized metadata for one audio file."""

    path: Path
    length: float
    album: str
    artist: str
    title: str
    track: int | None
    total: int | None
    disc: int
    mbid: str


@dataclass(frozen=True, slots=True)
class AlbumSummary:
    """Aggregate metadata for a grouped album."""

    album: str
    artist: str
    mbid: str
    dirs: tuple[Path, ...]
    count: int
    titles: frozenset[str]
    titled: int
    pos: frozenset[tuple[int, int]]
    flat: frozenset[int]
    total: int | None
    lossless: bool
    ext: str


@dataclass(frozen=True, slots=True)
class ExpectedTrack:
    """One expected track from MusicBrainz or tag totals."""

    disc: int
    track: int
    title: str


@dataclass(frozen=True, slots=True)
class Diagnosis:
    """Missing-track diagnosis for an incomplete album."""

    source: str
    expected: int
    missing: tuple[ExpectedTrack, ...]


@dataclass(frozen=True, slots=True)
class FetchConfig:
    """Options for fetching missing tracks/albums."""

    dest: Path
    execute: bool
    timeout: int = 600
    ytdl: str = ""
    ytdl_max: int = 3


@dataclass(frozen=True, slots=True)
class MergeConfig:
    """Options for merging staging downloads into the library."""

    library: Path
    staging: Path
    execute: bool
    prune: bool
    use_mb: bool = True
    mixed: int = 4
    max_expected: int = 40


def parse_json(raw: str | bytes) -> JsonValue:
    """Parse JSON into a typed JsonValue."""
    return cast(JsonValue, json.loads(raw))


def as_dict(val: JsonValue) -> JsonObj:
    """Narrow JsonValue to dict or empty dict."""
    return val if isinstance(val, dict) else {}


def as_list(val: JsonValue) -> list[JsonValue]:
    """Narrow JsonValue to list or empty list."""
    return val if isinstance(val, list) else []


def as_str(val: JsonValue, default: str = "") -> str:
    """Narrow JsonValue to str."""
    return val if isinstance(val, str) else default


def as_int(val: JsonValue, default: int = 0) -> int:
    """Narrow JsonValue to int (rejecting bool)."""
    return val if isinstance(val, int) and not isinstance(val, bool) else default


def as_float(val: JsonValue, default: float = 0.0) -> float:
    """Narrow JsonValue to float (rejecting bool)."""
    if isinstance(val, int | float) and not isinstance(val, bool):
        return float(val)
    return default


def norm(s: str | None) -> str:
    """Normalize text for fuzzy title/artist matching, stripping parentheticals."""
    folded = unicodedata.normalize("NFKD", s or "").casefold()
    stripped = re.sub(r"\(.*?\)|\[.*?\]", " ", folded)
    return re.sub(r"[^a-z0-9]+", " ", stripped).strip()


def variant(s: str | None) -> str:
    """Normalize text while keeping parenthetical content."""
    folded = unicodedata.normalize("NFKD", s or "").casefold()
    return re.sub(r"[^a-z0-9]+", " ", folded).strip()


def stem_key(path: Path) -> str:
    """Normalize filename stem after stripping leading track numbers."""
    return variant(LEAD.sub(" ", path.stem))


def mentions(name: str, text: str) -> bool:
    """Return True if text contains at least 60% of significant words in name."""
    ws = [w for w in norm(name).split() if len(w) > 2 and w not in STOP]
    if not ws:
        return True
    have = set(norm(text).split())
    return sum(w in have for w in ws) >= max(1, round(len(ws) * 0.6))


def credited(artist: str) -> str:
    """Return empty string for Various Artists placeholders."""
    return "" if norm(artist) in VARIOUS else artist


def generic(album: str) -> bool:
    """Return True if album title has at most one significant word."""
    return len([w for w in norm(album).split() if len(w) > 2 and w not in STOP]) <= 1


def mentions_artist(artist: str, text: str) -> bool:
    """Return True if text mentions artist (or surname for multi-word names)."""
    if mentions(artist, text):
        return True
    ws = [w for w in norm(artist).split() if len(w) > 3 and w not in STOP]
    return len(ws) >= 2 and ws[-1] in set(norm(text).split())


def plausible(path: str, artist: str, album: str) -> tuple[bool, bool, bool]:
    """Check whether a remote path plausibly matches artist and album."""
    by_artist = bool(artist) and mentions_artist(artist, path)
    by_album = mentions(album, path)
    if artist and generic(album):
        return by_artist, by_artist, by_album
    return by_artist or by_album, by_artist, by_album


def is_loose(key: AlbumKey) -> bool:
    """Return True if key represents a loose/mixed-folder track group."""
    return isinstance(key, tuple) and bool(key) and key[0] == "loose"


def safe_name(name: str) -> str:
    """Sanitize a string for use as a filesystem directory or file name."""
    cleaned = re.sub(r'[:*?"<>|\\/\x00-\x1f]', " ", name or "")
    cleaned = re.sub(r"\s+", " ", cleaned).strip(" .")
    return cleaned[:180] or "Unknown"


def free_path(p: Path) -> Path:
    """Return p, or the first non-existing 'name (n).ext' variant."""
    if not p.exists():
        return p
    n = 2
    while True:
        q = p.with_name(f"{p.stem} ({n}){p.suffix}")
        if not q.exists():
            return q
        n += 1


def file_size(path: Path) -> int:
    """Return file size in bytes, or 0 on OSError."""
    try:
        return path.stat().st_size
    except OSError:
        return 0


def quality(t: TrackInfo) -> tuple[bool, int]:
    """Rank track quality: lossless first, then largest file size."""
    return (t.path.suffix.lower() in LOSSLESS, file_size(t.path))


def write_json_atomic(path: Path, data: JsonValue) -> None:
    """Atomically write JSON to path."""
    CACHE.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(f".tmp.{os.getpid()}")
    try:
        tmp.write_text(json.dumps(data), encoding="utf-8")
        os.replace(tmp, path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise


def move_file(src: Path, dest: Path) -> bool:
    """Move src to dest (rename with shutil.move fallback), logging OSError."""
    try:
        src.rename(dest)
        return True
    except OSError:
        try:
            shutil.move(str(src), str(dest))
            return True
        except OSError as err:
            print(f"    error {err}", file=sys.stderr)
            return False


@contextlib.contextmanager
def library_lock() -> Generator[None]:
    """Acquire the shared slsk-import exclusive lock."""
    base = Path(
        os.environ.get("XDG_RUNTIME_DIR")
        or os.environ.get("XDG_STATE_HOME")
        or (Path.home() / ".local/state")
    )
    base.mkdir(parents=True, exist_ok=True)
    lock_path = base / "slsk-import.lock"
    with lock_path.open("a+", encoding="utf-8") as f:
        fcntl.flock(f.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(f.fileno(), fcntl.LOCK_UN)

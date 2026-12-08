"""Shared constants, normalization, storage, cache, and HTTP helpers."""

from __future__ import annotations

import contextlib
import hashlib
import json
import os
import re
import sqlite3
import sys
import time
import unicodedata
import urllib.request
from collections.abc import Callable
from pathlib import Path
from typing import cast

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type JsonObj = dict[str, JsonValue]

HOME = Path.home()
LIBRARY = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share")) / "beets/library.db"
CACHE = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "music-scout"
TOKEN = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "music-scout/listenbrainz-token"
LB = "https://api.listenbrainz.org/1/"
# listening history is personal and not re-derivable: kept out of the cache
PLAYS = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share")) / "music-scout/plays.json"
# playlists, liked songs and saved albums from the account data export
SAVED = PLAYS.with_name("spotify-library.json")
PLAYLISTS = Path(os.environ.get("MUSIC_SCOUT_PLAYLISTS", HOME / "Music/Playlists"))
# the same playlists on Jellyfin, for the phone: an API key (Dashboard > API
# Keys), one line; without it `playlists` only writes the files
JF_TOKEN = TOKEN.with_name("jellyfin-token")
JELLYFIN = os.environ.get("MUSIC_SCOUT_JELLYFIN", "http://127.0.0.1:8096").rstrip("/")
# which Jellyfin playlist is which of ours, so ours are updated, never anyone else's
JF_STATE = PLAYS.with_name("jellyfin-playlists.json")
UA = "music-scout/1.0 (https://github.com/Ziad0dev/dots)"
VARIOUS = "89ad4ac3-39f7-470e-963a-56509c546377"
# the session-based model ListenBrainz's own artist pages use
ALGO = (
    "session_based_days_7500_session_300_contribution_5_"
    "threshold_10_limit_100_filter_True_skip_30"
)

# Spotify credits the first artist only; beets has "A feat. B". A guest credit
# never belongs to the name; "&", "," and " x " are often part of it.
GUEST = re.compile(r"\s+(?:feat\.?|ft\.|featuring|with|vs\.?)\s+", re.I)
JOINT = re.compile(r"\s+(?:x|&)\s+|\s*[,;/]\s+", re.I)
SAME = re.compile(
    r"remaster|\bfeat\b|ft\.|featuring|\bwith\b|single version|album version"
    r"|original version|\bmono\b|\bstereo\b|bonus track|explicit|radio edit",
    re.I,
)
OTHER = re.compile(
    r"\blive\b|remix|\bmix\b|rework|\bdemo\b|acoustic|instrumental|unplugged"
    r"|session|\bcover\b|extended|\bdub\b|reprise|orchestral|a ?cappella",
    re.I,
)
TAIL = re.compile(r"\s*(?:\(([^()]*)\)|\[([^\[\]]*)\]|\s-\s+([^-]+))\s*$")
# saved copies of Spotify's own mixes: its taste, not yours
NOT_MINE = re.compile(r"(?:\sRadio|^Daily Mix \d+|^Discover Weekly|^Release Radar)$", re.I)
# lossless first, when the library has a recording more than once
FORMATS: dict[str, int] = {
    "FLAC": 0,
    "ALAC": 0,
    "AIFF": 1,
    "WAVE": 1,
    "Opus": 2,
    "OGG": 2,
    "AAC": 3,
    "MP3": 3,
}


def parse_json(raw: str | bytes) -> JsonValue:
    """Parse JSON text or bytes into a typed JsonValue."""
    return cast(JsonValue, json.loads(raw))


def as_dict(val: JsonValue) -> JsonObj:
    """Narrow a JsonValue to a dict, or return an empty dict."""
    return val if isinstance(val, dict) else {}


def as_list(val: JsonValue) -> list[JsonValue]:
    """Narrow a JsonValue to a list, or return an empty list."""
    return val if isinstance(val, list) else []


def as_str(val: JsonValue, default: str = "") -> str:
    """Narrow a JsonValue to str, falling back to default."""
    return val if isinstance(val, str) else default


def as_int(val: JsonValue, default: int = 0) -> int:
    """Narrow a JsonValue to int (rejecting bool), falling back to default."""
    return val if isinstance(val, int) and not isinstance(val, bool) else default


def as_float(val: JsonValue, default: float = 0.0) -> float:
    """Narrow a JsonValue to float (rejecting bool), falling back to default."""
    if isinstance(val, int | float) and not isinstance(val, bool):
        return float(val)
    return default


def norm(s: str | None) -> str:
    """Normalize a string to lowercase alphanumeric ASCII/Unicode."""
    folded = unicodedata.normalize("NFKD", s or "").casefold()
    return "".join(c for c in folded if c.isalnum())


def edition(album: str | None) -> str:
    """'OK Computer (Deluxe) [Remastered]' and 'OK Computer' are one album."""
    return norm(re.sub(r"\s*[\(\[].*?[\)\]]", "", album or "")) or norm(album)


def primary(artist: str | None) -> str:
    """'A feat. B': A."""
    return norm(GUEST.split(artist or "", maxsplit=1)[0]) or norm(artist)


def lead(artist: str | None) -> str:
    """'A & B', 'A, B', 'A x B': A. Wrong for some band names; see JOINT."""
    return norm(JOINT.split(GUEST.split(artist or "", maxsplit=1)[0], maxsplit=1)[0]) or norm(
        artist
    )


def song(title: str | None) -> str:
    """Strip edition/remaster/featuring suffixes without conflating live/remix."""
    t = title or ""
    while m := TAIL.search(t):
        part = next(g for g in m.groups() if g is not None)
        if not SAME.search(part) or OTHER.search(part):
            break
        t = t[: m.start()]
    return norm(t) or norm(title)


def plays() -> JsonObj:
    """Return stored Spotify streaming history, or an empty structure."""
    if not PLAYS.exists():
        return {"artists": {}, "albums": [], "tracks": []}
    return as_dict(parse_json(PLAYS.read_text(encoding="utf-8")))


def saved() -> JsonObj:
    """Return stored Spotify account library data, or an empty structure."""
    if not SAVED.exists():
        return {"tracks": [], "liked": [], "albums": [], "playlists": []}
    return as_dict(parse_json(SAVED.read_text(encoding="utf-8")))


def save(f: Path, text: str) -> None:
    """Write text atomically to f."""
    f.parent.mkdir(parents=True, exist_ok=True)
    tmp = f.with_name(f"{f.name}.{os.getpid()}.tmp")
    try:
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, f)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise


def cached(key: str, ttl: int, fn: Callable[[], JsonValue]) -> JsonValue:
    """Return fn()'s JSON-able result, cached for ttl seconds."""
    f = CACHE / (hashlib.sha256(key.encode()).hexdigest()[:32] + ".json")
    if f.exists() and time.time() - f.stat().st_mtime < ttl:
        with contextlib.suppress(ValueError, OSError):
            return parse_json(f.read_text(encoding="utf-8"))
    out = fn()
    save(f, json.dumps(out))
    return out


def print_last(f: Path) -> int:
    """Print cached JSON output from the previous run."""
    print(f.read_text(encoding="utf-8") if f.exists() else "[]")
    return 0


def library() -> tuple[dict[str, str], set[str], dict[str, str]]:
    """Read (artists, owned release-group ids, track_artists) from beets DB."""
    if not LIBRARY.exists():
        sys.exit(f"no beets library at {LIBRARY}")
    db = sqlite3.connect(f"file:{LIBRARY}?mode=ro", uri=True)
    artists: dict[str, str] = {}
    groups: set[str] = set()
    for name, mbid, rg in db.execute(
        "select albumartist, mb_albumartistid, mb_releasegroupid from albums"
    ):
        if rg:
            groups.add(str(rg))
        if mbid and mbid != VARIOUS:
            artists.setdefault(str(mbid), str(name))
    track_artists = {
        norm(str(n)): str(m)
        for n, m in db.execute(
            "select artist, mb_artistid from items where mb_artistid != '' group by artist"
        )
    }
    return artists, groups, track_artists


def music_dir() -> Path:
    """Return beets' `directory` setting, defaulting to ~/Music."""
    with contextlib.suppress(OSError):
        conf = (
            Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "beets/config.yaml"
        ).read_text(encoding="utf-8")
        if m := re.search(r"^directory:\s*['\"]?(.+?)['\"]?\s*$", conf, re.M):
            return Path(m.group(1)).expanduser()
    return HOME / "Music"


def get_json(url: str, token: str = "") -> JsonValue:
    """Fetch and parse JSON from an HTTP(S) URL with a timeout."""
    headers = {"User-Agent": UA}
    if token:
        headers["Authorization"] = "Token " + token
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=15) as r:
        return parse_json(r.read())

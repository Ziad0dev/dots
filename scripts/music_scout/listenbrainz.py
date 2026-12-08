"""ListenBrainz API helpers and weekly playlist command."""

from __future__ import annotations

import argparse
import json
import sqlite3
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from music_scout.common import (
    ALGO,
    LB,
    LIBRARY,
    TOKEN,
    UA,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    cached,
    get_json,
    norm,
    parse_json,
    primary,
    song,
)


def lb_account(user: str = "") -> tuple[str, str]:
    """Return (username, token) for ListenBrainz."""
    token = TOKEN.read_text(encoding="utf-8").strip() if TOKEN.exists() else ""
    if not user and token:

        def whoami() -> JsonValue:
            name = as_str(as_dict(get_json(LB + "validate-token", token)).get("user_name"))
            if not name:  # raise, so a rejected token isn't remembered for a month
                raise ValueError(f"ListenBrainz rejected the token in {TOKEN}")
            return name

        try:
            user = as_str(cached("lbuser:" + token, 30 * 86400, whoami))
        except (OSError, ValueError) as err:
            print(err, file=sys.stderr)
    return user, token


def _fetch_recent_listens(user: str, token: str, days: int) -> list[JsonValue]:
    since = int(time.time()) - days * 86400
    upto = int(time.time()) + 1
    counts: dict[tuple[str, str], list[JsonValue]] = {}
    while True:  # newest first, a page at a time
        url = (
            LB
            + f"user/{urllib.parse.quote(user)}/listens?"
            + urllib.parse.urlencode({"max_ts": upto, "count": 1000})
        )
        got = [as_dict(x) for x in as_list(as_dict(as_dict(get_json(url, token)).get("payload")).get("listens"))]
        for listen in got:
            if as_int(listen.get("listened_at")) < since:
                return list(counts.values())
            m = as_dict(listen.get("track_metadata"))
            a, t = as_str(m.get("artist_name")), as_str(m.get("track_name"))
            c = counts.setdefault((primary(a), song(t)), [a, t, as_str(m.get("release_name")), 0])
            c[3] = as_int(c[3]) + 1
        nxt = as_int(got[-1].get("listened_at")) if got else upto
        if not got or nxt >= upto:
            return list(counts.values())
        upto = nxt
        time.sleep(0.2)


def recent_listens(days: int) -> list[JsonValue] | None:
    """Return [[artist, title, album, listens], ...] from ListenBrainz, or None."""
    user, token = lb_account()
    if not user:
        return None
    try:
        raw = cached(f"recent:{user}:{days}", 6 * 3600, lambda: _fetch_recent_listens(user, token, days))
        return as_list(raw)
    except (OSError, ValueError, KeyError) as err:
        print(f"ListenBrainz listens: {err}", file=sys.stderr)
        return None


def similar_to(mbid: str) -> list[JsonObj]:
    """Fetch ListenBrainz similar artists for an MBID."""
    url = "https://labs.api.listenbrainz.org/similar-artists/json?" + urllib.parse.urlencode(
        {"artist_mbids": mbid, "algorithm": ALGO}
    )

    def fetch() -> JsonValue:
        time.sleep(0.4)  # only uncached lookups pay this
        return get_json(url)

    return [as_dict(item) for item in as_list(cached("similar:" + mbid, 7 * 86400, fetch))]


def listeners(mbids: list[str]) -> dict[str, int]:
    """Return {mbid: total_user_count} from ListenBrainz popularity API."""

    def fetch() -> JsonValue:
        req = urllib.request.Request(
            "https://api.listenbrainz.org/1/popularity/artist",
            data=json.dumps({"artist_mbids": mbids}).encode(),
            headers={"User-Agent": UA, "Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=30) as r:
            rows = as_list(parse_json(r.read()))
        out: JsonObj = {}
        for row in rows:
            p = as_dict(row)
            out[as_str(p.get("artist_mbid"))] = as_int(p.get("total_user_count"))
        return out

    try:
        raw = as_dict(cached("pop:" + ",".join(sorted(mbids)), 30 * 86400, fetch))
        return {k: as_int(v) for k, v in raw.items()}
    except (OSError, ValueError, KeyError, urllib.error.URLError) as err:
        print(f"popularity: {err}", file=sys.stderr)
        return {}


def _playlist_kind(p: JsonObj) -> str:
    ext = as_dict(as_dict(p.get("extension")).get("https://musicbrainz.org/doc/jspf#playlist"))
    meta = as_dict(as_dict(ext.get("additional_metadata")).get("algorithm_metadata"))
    return as_str(meta.get("source_patch"))


def _owned_track_keys() -> set[tuple[str, str]]:
    if not LIBRARY.exists():
        return set()
    db = sqlite3.connect(f"file:{LIBRARY}?mode=ro", uri=True)
    return {(norm(str(a)), norm(str(t))) for a, t in db.execute("select artist, title from items")}


def _fetch_weekly_playlist(user: str, token: str, kind: str) -> JsonObj:
    try:
        url = LB + f"user/{urllib.parse.quote(user)}/playlists/createdfor"
        made = as_dict(cached(f"createdfor:{user}", 6 * 3600, lambda: get_json(url, token)))
    except (OSError, ValueError, KeyError) as err:
        print(err, file=sys.stderr)
        return {}
    playlists = [as_dict(as_dict(p).get("playlist")) for p in as_list(made.get("playlists"))]
    mine = sorted(
        (p for p in playlists if _playlist_kind(p) == kind),
        key=lambda p: as_str(p.get("date")),
        reverse=True,
    )
    if not mine:
        return {}
    mbid = as_str(mine[0].get("identifier")).rstrip("/").rsplit("/", 1)[-1]
    try:
        raw = cached("playlist:" + mbid, 7 * 86400, lambda: get_json(LB + "playlist/" + mbid, token))
        return as_dict(as_dict(raw).get("playlist"))
    except (OSError, ValueError, KeyError) as err:
        print(err, file=sys.stderr)
        return {}


def _weekly_tracks(full: JsonObj, have: set[tuple[str, str]]) -> list[JsonValue]:
    tracks_out: list[JsonValue] = []
    for raw_t in as_list(full.get("track")):
        t = as_dict(raw_t)
        ident = t.get("identifier", "")
        if isinstance(ident, list) and ident:
            ident = ident[0]
        creator, t_title = as_str(t.get("creator")), as_str(t.get("title"))
        tracks_out.append(
            {
                "artist": creator,
                "title": t_title,
                "album": as_str(t.get("album")),
                "mbid": str(ident).rstrip("/").rsplit("/", 1)[-1],
                "owned": (norm(creator), norm(t_title)) in have,
            }
        )
    return tracks_out


def cmd_weekly(args: argparse.Namespace) -> int:
    """Fetch this week's ListenBrainz created-for-you playlist."""
    user, token = lb_account(str(args.user))
    full = _fetch_weekly_playlist(user, token, str(args.kind)) if user else {}
    title = as_str(full.get("title"))
    tracks_out = _weekly_tracks(full, _owned_track_keys()) if user else []
    out: JsonObj = {"title": title, "tracks": tracks_out}
    if args.json:
        print(json.dumps(out, ensure_ascii=False))
        return 0
    if not user:
        sys.exit(f"no ListenBrainz user: put the user token in {TOKEN}, or pass --user")
    if not tracks_out:
        sys.exit(
            f"ListenBrainz has no {args.kind} playlist for {user} yet "
            "(they are made on Mondays, once it has enough listens)"
        )
    print(title)
    for raw_t in tracks_out:
        t = as_dict(raw_t)
        print(f"{'*' if t['owned'] else ' '} {t['artist']} - {t['title']}")
    return 0

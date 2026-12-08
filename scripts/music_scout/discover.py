"""Discovery commands: new releases, foryou recommendations, and similar artists."""

from __future__ import annotations

import argparse
import datetime
import json
import math
import sqlite3
import sys
import urllib.error

from music_scout.common import (
    CACHE,
    LIBRARY,
    JsonObj,
    as_dict,
    as_float,
    as_int,
    as_list,
    as_str,
    cached,
    library,
    norm,
    plays,
    print_last,
    save,
)
from music_scout.listenbrainz import listeners, similar_to
from music_scout.mb import departed, load_mb, release_groups, resolve


def _artist_new_releases(
    mbid: str,
    name: str,
    args: argparse.Namespace,
    window: tuple[str, str, set[str]],
) -> list[JsonObj]:
    since, upto, owned = window
    mb = load_mb()
    try:
        raw = cached("rg:" + mbid, int(args.max_age) * 3600, lambda: release_groups(mbid))
    except mb.MusicBrainzError as err:
        print(f"\n{name}: {err}", file=sys.stderr)
        return []
    found: list[JsonObj] = []
    for raw_g in as_list(raw):
        g = as_dict(raw_g)
        date = as_str(g.get("date"))
        if len(date) < 7 or not since[: len(date)] <= date <= upto:
            continue
        if as_str(g.get("id")) in owned or (as_list(g.get("secondary")) and not args.all_types):
            continue
        found.append({"artist": name, **g})
    return found


def _print_new_releases(found: list[JsonObj], since: str, n_artists: int, today_iso: str) -> None:
    for g in found:
        sec = [as_str(s) for s in as_list(g.get("secondary"))]
        kind = "/".join([as_str(g.get("type")), *sec]) or "?"
        mark = "  (upcoming)" if as_str(g.get("date")) > today_iso else ""
        print(f"{as_str(g.get('date')):<10}  {kind:<6}  {g['artist']} - {g['title']}{mark}")
    print(f"{len(found)} release(s) since {since} across {n_artists} artists", file=sys.stderr)


def _scan_new_releases(
    artists: dict[str, str], args: argparse.Namespace, window: tuple[str, str, set[str]]
) -> list[JsonObj]:
    found: list[JsonObj] = []
    for i, (mbid, name) in enumerate(sorted(artists.items(), key=lambda kv: norm(kv[1])), 1):
        if sys.stderr.isatty():
            print(f"\r\033[K{i}/{len(artists)} {name[:50]}", end="", file=sys.stderr)
        found.extend(_artist_new_releases(mbid, name, args, window))
    if sys.stderr.isatty():
        print("\r\033[K", end="", file=sys.stderr)
    found.sort(key=lambda g: as_str(g.get("date")), reverse=True)
    return found


def cmd_new(args: argparse.Namespace) -> int:
    """List recent/upcoming releases by library artists that the library lacks."""
    last = CACHE / "new.json"
    if args.last:
        return print_last(last)
    artists, owned, _ = library()
    if not args.include_dead:
        for mbid in departed(list(artists)):
            del artists[mbid]
    today = datetime.date.today()
    since = (today - datetime.timedelta(days=int(args.days))).isoformat()
    upto = (today + datetime.timedelta(days=int(args.ahead))).isoformat()
    found = _scan_new_releases(artists, args, (since, upto, owned))
    save(last, json.dumps(found, ensure_ascii=False))
    if args.json:
        print(json.dumps(found, ensure_ascii=False))
        return 0
    _print_new_releases(found, since, len(artists), today.isoformat())
    return 0


def _played_map() -> dict[str, tuple[str, float, int]]:
    raw = as_dict(plays().get("artists"))
    out: dict[str, tuple[str, float, int]] = {}
    for k, v in raw.items():
        row = as_list(v)
        if len(row) >= 3:
            out[k] = (as_str(row[0]), as_float(row[1]), as_int(row[2]))
    return out


def _build_seeds(
    artists: dict[str, str],
    track_artists: dict[str, str],
    played: dict[str, tuple[str, float, int]],
    seed_limit: int,
) -> tuple[dict[str, tuple[str, float]], set[str]]:
    names = {norm(n) for n in artists.values()} | set(track_artists)
    db = sqlite3.connect(f"file:{LIBRARY}?mode=ro", uri=True)
    albums = {
        str(m): int(c)
        for m, c in db.execute(
            "select mb_albumartistid, count(*) from albums group by mb_albumartistid"
        )
    }

    def taste(name: str) -> float:
        return math.log10(1 + played.get(norm(name), ("", 0.0, 0))[1])

    seeds: dict[str, tuple[str, float]] = {
        m: (n, albums.get(m, 1) ** 0.5 * (0.5 + taste(n))) for m, n in artists.items()
    }
    mb = load_mb()
    top_played = sorted(played.items(), key=lambda kv: -kv[1][1])[:seed_limit]
    for key, (name, _pts, _) in top_played:
        if key in names:
            continue
        try:
            mbid = resolve(name, track_artists)
        except mb.MusicBrainzError:
            continue
        if mbid and mbid not in seeds:
            seeds[mbid] = (name, taste(name))
    names |= {k for k, v in played.items() if v[2] >= 10}
    return seeds, names


def _fetch_seed_similar(mbid: str, name: str) -> list[JsonObj]:
    try:
        return similar_to(mbid)[:15]
    except (OSError, ValueError, KeyError, urllib.error.URLError) as err:
        print(f"\n{name}: {err}", file=sys.stderr)
        return []


def _score_neighbours(
    seeds: dict[str, tuple[str, float]], names: set[str]
) -> tuple[dict[str, float], dict[str, list[tuple[float, str]]], dict[str, str]]:
    score: dict[str, float] = {}
    why: dict[str, list[tuple[float, str]]] = {}
    label: dict[str, str] = {}
    for i, (mbid, (name, weight)) in enumerate(seeds.items(), 1):
        if sys.stderr.isatty():
            print(f"\r\033[K{i}/{len(seeds)} {name[:50]}", end="", file=sys.stderr)
        sim = _fetch_seed_similar(mbid, name)
        top = max((as_float(a.get("score")) for a in sim), default=0.0) or 1.0
        for a in sim:
            m, a_name = as_str(a.get("artist_mbid")), as_str(a.get("name"))
            if m in seeds or norm(a_name) in names:
                continue
            part = weight * as_float(a.get("score")) / top
            score[m] = score.get(m, 0.0) + part
            why.setdefault(m, []).append((part, name))
            label[m] = a_name
    if sys.stderr.isatty():
        print("\r\033[K", end="", file=sys.stderr)
    return score, why, label


def cmd_foryou(args: argparse.Namespace) -> int:
    """Rank unowned artists by resemblance to the library and Spotify plays."""
    last = CACHE / "foryou.json"
    if args.last:
        return print_last(last)
    artists, _, track_artists = library()
    seeds, names = _build_seeds(artists, track_artists, _played_map(), int(args.seeds))
    score, why, label = _score_neighbours(seeds, names)
    ranked = sorted((m for m in score if len(why[m]) >= 2), key=lambda m: score[m], reverse=True)[
        :400
    ]
    heard = listeners(ranked)
    if heard:
        for m in ranked:
            score[m] /= max(heard.get(m, 0), 50) ** 0.5
        ranked.sort(key=lambda m: score[m], reverse=True)
    ranked = ranked[: int(args.limit)]
    out: list[JsonObj] = [
        {
            "name": label[m],
            "mbid": m,
            "score": round(score[m], 4),
            "because": [n for _, n in sorted(why[m], reverse=True)[:3]],
        }
        for m in ranked
    ]
    save(last, json.dumps(out, ensure_ascii=False))
    if args.json:
        print(json.dumps(out, ensure_ascii=False))
        return 0
    for a in out:
        because = [as_str(x) for x in as_list(a.get("because"))]
        print(f"{as_str(a.get('name')):<32}  like {', '.join(because)}")
    return 0


def _similar_rows(
    mbid: str,
    artists: dict[str, str],
    track_artists: dict[str, str],
    args: argparse.Namespace,
) -> list[JsonObj]:
    if not mbid:
        return []
    names = {norm(n) for n in artists.values()} | set(track_artists)
    out: list[JsonObj] = []
    for a in similar_to(mbid):
        a_mbid, a_name = as_str(a.get("artist_mbid")), as_str(a.get("name"))
        owned = a_mbid in artists or norm(a_name) in names
        if args.new_only and owned:
            continue
        out.append({"name": a_name, "mbid": a_mbid, "score": a.get("score"), "owned": owned})
    return out[: int(args.limit)]


def cmd_similar(args: argparse.Namespace) -> int:
    """List artists similar to the given artist, marking owned ones."""
    artists, _, track_artists = library()
    mbid = resolve(str(args.artist), track_artists)
    out = _similar_rows(mbid, artists, track_artists, args)
    if args.json:
        print(json.dumps({"artist": args.artist, "mbid": mbid, "similar": out}, ensure_ascii=False))
        return 0
    if not mbid:
        sys.exit(f"couldn't identify {args.artist!r} on MusicBrainz")
    for a in out:
        print(f"{'*' if a['owned'] else ' '} {a['name']}")
    print("* = in your library", file=sys.stderr)
    return 0

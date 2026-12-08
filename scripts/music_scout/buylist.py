"""Missing Spotify albums ranking and HTML buylist page."""

from __future__ import annotations

import argparse
import html
import json
import sqlite3
import subprocess
import sys
import urllib.parse
from pathlib import Path

from music_scout.common import (
    CACHE,
    LIBRARY,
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
    plays,
    save,
    saved,
)

PAGE = """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Albums to buy</title>
<style>
:root { color-scheme: light dark; --bg: #f6f5f2; --ink: #1c1b19; --dim: #77736b; --line: #dedbd3; --link: #a3322a; }
@media (prefers-color-scheme: dark) { :root { --bg: #131211; --ink: #e9e6df; --dim: #8d8980; --line: #2b2926; --link: #e0705f; } }
body { background: var(--bg); color: var(--ink); font: 14px/1.45 ui-monospace, "JetBrains Mono", monospace; margin: 0; padding: 32px 16px; }
main { max-width: 860px; margin: 0 auto; }
h1 { font-size: 15px; letter-spacing: .15em; text-transform: uppercase; margin: 0 0 4px; }
p { color: var(--dim); margin: 0 0 24px; }
table { width: 100%; border-collapse: collapse; }
td { padding: 7px 8px; border-top: 1px solid var(--line); vertical-align: baseline; }
td.n { color: var(--dim); text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
td.l { white-space: nowrap; text-align: right; }
small { color: var(--dim); display: block; }
a { color: var(--link); text-decoration: none; margin-left: 12px; } a:hover { text-decoration: underline; }
tr.done td { opacity: .35; } tr.done b { text-decoration: line-through; }
input { accent-color: var(--link); }
</style><main>
<h1>Albums to buy</h1>
<p>__COUNT__ albums from Spotify that aren't in the library: played at least __MIN__ times, saved, or with three or more liked songs. The ones you played, liked and saved most come first. Tick one off once it's bought; ticks are remembered in this browser.</p>
<table>__ROWS__</table></main>
<script>
for (const box of document.querySelectorAll("input")) {
  const key = "bought:" + box.dataset.k, row = box.closest("tr");
  try { box.checked = localStorage.getItem(key) === "1"; } catch (e) {}
  row.classList.toggle("done", box.checked);
  box.addEventListener("change", () => {
    row.classList.toggle("done", box.checked);
    try { box.checked ? localStorage.setItem(key, "1") : localStorage.removeItem(key); } catch (e) {}
  });
}
</script></html>
"""


def stores(artist: str, album: str) -> dict[str, str]:
    """Return Bandcamp and Qobuz search links for an album."""
    q = urllib.parse.quote_plus(f"{artist} {album}")
    return {
        "bandcamp": f"https://bandcamp.com/search?q={q}&item_type=a",
        "qobuz": f"https://www.qobuz.com/se-en/search?q={q}",
    }


def why(w: JsonObj) -> str:
    """Format reason string like '420 plays · 6 liked · saved'."""
    parts = (
        f"{w['plays']} plays" if as_int(w.get("plays")) else "",
        f"{w['liked']} liked" if as_int(w.get("liked")) else "",
        "saved" if w.get("saved") else "",
    )
    return " · ".join(s for s in parts if s)


def _want_entry(want: dict[tuple[str, str], JsonObj], artist: str, album: str) -> JsonObj:
    return want.setdefault(
        (norm(artist), edition(album)),
        {"artist": artist, "album": album, "plays": 0, "liked": 0, "saved": False, "listed": 0, "score": 0},
    )


def _add_track_counts(
    want: dict[tuple[str, str], JsonObj],
    tracks: list[list[JsonValue]],
    indices: list[int],
    field: str,
) -> None:
    for idx in indices:
        t = tracks[idx]
        if len(t) >= 3 and as_str(t[2]):
            e = _want_entry(want, as_str(t[0]), as_str(t[2]))
            e[field] = as_int(e[field]) + 1


def _collect_wanted_albums() -> dict[tuple[str, str], JsonObj]:
    want: dict[tuple[str, str], JsonObj] = {}
    for raw_b in as_list(plays().get("albums")):
        b = as_list(raw_b)
        if len(b) >= 4:
            e = _want_entry(want, as_str(b[0]), as_str(b[1]))
            e["score"], e["plays"] = as_int(b[2]), as_int(b[3])
    lib = saved()
    tracks = [as_list(t) for t in as_list(lib.get("tracks"))]
    _add_track_counts(want, tracks, [as_int(i) for i in as_list(lib.get("liked"))], "liked")
    for raw_a in as_list(lib.get("albums")):
        a = as_list(raw_a)
        if len(a) >= 2 and as_str(a[1]):
            _want_entry(want, as_str(a[0]), as_str(a[1]))["saved"] = True
    listed = sorted(
        {as_int(i) for p in as_list(lib.get("playlists")) for i in as_list(as_dict(p).get("tracks"))}
    )
    _add_track_counts(want, tracks, listed, "listed")
    return want


def missing(limit: int, min_plays: int = 0) -> list[JsonObj]:
    """Return unowned Spotify albums ranked by plays, likes, and saves."""
    if not LIBRARY.exists():
        sys.exit(f"no beets library at {LIBRARY}")
    db = sqlite3.connect(f"file:{LIBRARY}?mode=ro", uri=True)
    owned = {
        (norm(str(a)), edition(str(b)))
        for a, b in db.execute(
            "select albumartist, album from albums union select artist, album from items"
        )
    }
    out: list[JsonObj] = []
    for key, w in _collect_wanted_albums().items():
        n_plays = as_int(w.get("plays"))
        played = n_plays > 0 and n_plays >= min_plays
        if key in owned or not (played or w.get("saved") or as_int(w.get("liked")) >= 3):
            continue
        bonus = (
            25 * min(as_int(w.get("liked")), 12)
            + 80 * int(bool(w.get("saved")))
            + 3 * min(as_int(w.get("listed")), 20)
        )
        w["score"] = as_int(w.get("score")) + bonus
        artist, album = as_str(w.get("artist")), as_str(w.get("album"))
        out.append({**w, "why": why(w), **stores(artist, album)})
    out.sort(key=lambda w: as_int(w.get("score")), reverse=True)
    return out[:limit]


def cmd_missing(args: argparse.Namespace) -> int:
    """Print missing Spotify albums as JSON or plain text."""
    out = missing(int(args.limit), int(args.min_plays))
    if args.json:
        print(json.dumps(out, ensure_ascii=False))
        return 0
    if not (PLAYS.exists() or SAVED.exists()):
        sys.exit("no Spotify data yet: music-scout spotify my_spotify_data.zip")
    for g in out:
        print(f"{g['artist']} - {g['album']}  ({g['why']})")
    return 0


def cmd_buylist(args: argparse.Namespace) -> int:
    """Render missing Spotify albums as a self-contained HTML checklist."""
    if not (PLAYS.exists() or SAVED.exists()):
        sys.exit("no Spotify data yet: music-scout spotify my_spotify_data.zip")
    e = html.escape
    rows = "".join(
        f'<tr><td><input type="checkbox" data-k="{e(norm(as_str(g["artist"])) + "/" + edition(as_str(g["album"])))}"></td>'
        f'<td class="n">{e(as_str(g["why"]))}</td>'
        f'<td><b>{e(as_str(g["album"]))}</b><small>{e(as_str(g["artist"]))}</small></td>'
        f'<td class="l"><a href="{e(as_str(g["bandcamp"]))}">Bandcamp</a><a href="{e(as_str(g["qobuz"]))}">Qobuz</a></td></tr>'
        for g in missing(100000, int(args.min_plays))
    )
    out = Path(str(args.out)) if args.out else CACHE / "buylist.html"
    page = (
        PAGE.replace("__COUNT__", str(rows.count("<tr>")))
        .replace("__MIN__", str(args.min_plays))
        .replace("__ROWS__", rows)
    )
    save(out, page)
    print(out)
    if not args.no_open:
        subprocess.Popen(
            ["xdg-open", str(out)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    return 0

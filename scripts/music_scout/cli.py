"""CLI entry point for music-scout."""

from __future__ import annotations

import argparse
from collections.abc import Callable
from typing import Protocol

from music_scout.buylist import cmd_buylist, cmd_missing
from music_scout.common import JF_TOKEN, PLAYLISTS
from music_scout.discover import cmd_foryou, cmd_new, cmd_similar
from music_scout.listenbrainz import cmd_weekly
from music_scout.playlists import cmd_playlists
from music_scout.spotify import cmd_spotify

DOC = """Discovery helpers on top of the beets library.

  music-scout new [--days N]     releases by artists in the library that it lacks
  music-scout similar ARTIST     artists like ARTIST (ListenBrainz), owned ones marked
  music-scout foryou             artists the library lacks, ranked by how many
                                 library artists they resemble
  music-scout spotify ZIP...     read Spotify exports: the "extended streaming
                                 history" (plays; foryou then weighs artists by them)
                                 and/or the account data (playlists, liked songs,
                                 saved albums)
  music-scout playlists          the Spotify playlists, liked songs and mixes made
                                 from the plays, as .m3u8 files of the tracks the
                                 library has; rerun after an import and they grow
  music-scout missing            the Spotify albums the library lacks, the most
                                 played / liked / saved first
  music-scout buylist            the same as a page of Bandcamp / Qobuz store links
  music-scout weekly             this week's ListenBrainz playlist made for you
                                 (needs the user token, one line, in
                                 ~/.config/music-scout/listenbrainz-token)
"""

COMMANDS: dict[str, Callable[[argparse.Namespace], int]] = {
    "new": cmd_new,
    "foryou": cmd_foryou,
    "spotify": cmd_spotify,
    "playlists": cmd_playlists,
    "missing": cmd_missing,
    "buylist": cmd_buylist,
    "weekly": cmd_weekly,
    "similar": cmd_similar,
}


class _SubParsers(Protocol):
    def add_parser(self, name: str, *, help: str = ...) -> argparse.ArgumentParser: ...


def _add_discovery_parsers(sub: _SubParsers) -> None:
    n = sub.add_parser("new", help="new releases from library artists")
    n.add_argument("--days", type=int, default=90, help="look this far back (default 90)")
    n.add_argument("--ahead", type=int, default=60, help="and this far ahead (default 60)")
    n.add_argument("--all-types", action="store_true", help="include live albums, compilations, remixes, ...")
    n.add_argument("--max-age", type=int, default=24, metavar="HOURS", help="reuse a cached discography younger than this (default 24)")
    n.add_argument("--include-dead", action="store_true", help="keep artists who have died (composers, mostly)")
    n.add_argument("--json", action="store_true")
    n.add_argument("--last", action="store_true", help="print the previous run's JSON result and exit")

    f = sub.add_parser("foryou", help="artists to try, from the whole library")
    f.add_argument("--limit", type=int, default=30)
    f.add_argument("--seeds", type=int, default=200, metavar="N", help="also start from the N most-played Spotify artists (default 200)")
    f.add_argument("--json", action="store_true")
    f.add_argument("--last", action="store_true", help="print the previous run's JSON result and exit")

    w = sub.add_parser("weekly", help="the ListenBrainz playlist made for you this week")
    w.add_argument("--kind", default="weekly-exploration", help="weekly-exploration (default) or weekly-jams")
    w.add_argument("--user", default="", help="someone else's (no token needed)")
    w.add_argument("--json", action="store_true")

    s = sub.add_parser("similar", help="artists like this one")
    s.add_argument("artist")
    s.add_argument("--limit", type=int, default=15)
    s.add_argument("--new-only", action="store_true", help="hide artists already owned")
    s.add_argument("--json", action="store_true")


def _add_spotify_parsers(sub: _SubParsers) -> None:
    sp = sub.add_parser("spotify", help="read Spotify data exports (history, account data)")
    sp.add_argument(
        "export",
        nargs="+",
        help="my_spotify_data.zip, or the folder unpacked from it; both kinds of export can be given at once",
    )

    pl = sub.add_parser("playlists", help="write the Spotify playlists and mixes as .m3u8")
    pl.add_argument("--out", default="", help=f"write under here (default $MUSIC_SCOUT_PLAYLISTS, {PLAYLISTS})")
    pl.add_argument("--min", type=int, default=5, metavar="N", help="leave out Spotify playlists with fewer tracks in the library (default 5)")
    pl.add_argument("--quiet", action="store_true", help="say nothing unless something changed")
    pl.add_argument("--no-jellyfin", action="store_true", help=f"only the files, even with a key in {JF_TOKEN}")
    pl.add_argument("--jellyfin-user", default="", metavar="NAME", help="whose playlists they are, when Jellyfin has several users")

    m = sub.add_parser("missing", help="most-played Spotify albums the library lacks")
    m.add_argument("--limit", type=int, default=30)
    m.add_argument("--min-plays", type=int, default=0, metavar="N")
    m.add_argument("--json", action="store_true")

    b = sub.add_parser("buylist", help="the missing albums as a page of store links")
    b.add_argument("--min-plays", type=int, default=25, metavar="N", help="leave out albums played fewer times (default 25)")
    b.add_argument("--out", default="", help="write here instead of the cache")
    b.add_argument("--no-open", action="store_true", help="don't open it in the browser")


def main() -> int:
    """Parse CLI arguments and dispatch to the selected subcommand."""
    ap = argparse.ArgumentParser(description=DOC, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    _add_discovery_parsers(sub)
    _add_spotify_parsers(sub)
    args = ap.parse_args()
    return COMMANDS[str(args.cmd)](args)

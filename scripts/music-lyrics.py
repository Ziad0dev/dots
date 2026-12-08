#!/usr/bin/env python3
"""Write each song's timed lyrics from the beets library next to it as .lrc.

beets keeps lyrics in its library and the files' tags, which Tauon and
Jellyfin read; rmpc reads .lrc files beside the songs instead. Plain
(untimed) lyrics stay in the tags only. Usage: music-lyrics.py LIBRARY.DB
"""

from __future__ import annotations

import contextlib
import os
import re
import sqlite3
import sys
from pathlib import Path
from urllib.parse import quote

TIMED = re.compile(r"^\[\d{1,2}:\d{2}(?:[.:]\d{1,3})?\]", re.MULTILINE)


def _sync_one_lrc(song: Path, lyrics: str) -> str:
    lrc = song.with_suffix(".lrc")
    if lrc.exists() and lrc.read_text(encoding="utf-8", errors="replace") == lyrics:
        return "kept"
    tmp = Path(f"{lrc}.tmp.{os.getpid()}")
    try:
        tmp.write_text(lyrics, encoding="utf-8")
        os.replace(tmp, lrc)
    except BaseException:
        with contextlib.suppress(OSError):
            tmp.unlink()
        raise
    return "written"


def main(db: str) -> int:
    con = sqlite3.connect(f"file:{quote(os.path.abspath(db))}?mode=ro", uri=True)
    written = kept = 0
    for path, lyrics in con.execute("SELECT path, lyrics FROM items WHERE lyrics != ''"):
        if not isinstance(lyrics, str) or not TIMED.search(lyrics):
            continue
        song = Path(os.fsdecode(path))
        if not song.exists():
            continue
        try:
            outcome = _sync_one_lrc(song, lyrics)
            written += int(outcome == "written")
            kept += int(outcome == "kept")
        except OSError as exc:
            print(f"music-lyrics: {song.with_suffix('.lrc')}: {exc}", file=sys.stderr)
    print(f"music-lyrics: wrote {written} .lrc file(s), {kept} already current")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: music-lyrics.py LIBRARY.DB")
    sys.exit(main(sys.argv[1]))

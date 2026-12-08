"""Soulseek search, folder/track selection, and background download job runner."""

from __future__ import annotations

import contextlib
import json
import subprocess
import sys
import time
from collections import defaultdict
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

from album_doctor.models import (
    AUDIO,
    CACHE,
    PARALLEL,
    SEARCH_GAP,
    AlbumSummary,
    Diagnosis,
    FetchConfig,
    JsonObj,
    as_dict,
    as_int,
    as_str,
    credited,
    mentions,
    norm,
    parse_json,
    plausible,
    safe_name,
    write_json_atomic,
)
from album_doctor.ytdl import ytdl_one

_last_search: list[float] = [0.0]


@dataclass(frozen=True, slots=True)
class RunningJob:
    """An active background download subprocess."""

    proc: subprocess.Popen[str]
    label: str
    done: Callable[[], None] | None


_running: dict[str, list[RunningJob]] = {"slsk": [], "yt": []}


def slsk(args: list[str], check: bool = False, timeout: int = 120) -> subprocess.CompletedProcess[str]:
    """Run soulseek-rs with search rate-limiting."""
    if args and args[0] == "search":
        wait = _last_search[0] + SEARCH_GAP - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        _last_search[0] = time.monotonic()
    try:
        return subprocess.run(
            ["soulseek-rs", *args], capture_output=True, text=True, check=check, timeout=timeout
        )
    except subprocess.TimeoutExpired:
        if check:
            raise
        return subprocess.CompletedProcess(["soulseek-rs", *args], 124, "", "timeout")


def require_daemon() -> None:
    """Exit with a helpful message if the soulseek-rs daemon is not running."""
    if slsk(["daemon", "status", "--json"]).returncode != 0:
        sys.exit(
            "no soulseek-rs daemon: systemctl --user start soulseek-rs\n"
            "(batch work needs one; the server allows a single session per account)"
        )


def parse_hits(stdout: str) -> list[JsonObj]:
    """Parse newline-delimited JSON hits from soulseek-rs."""
    hits: list[JsonObj] = []
    for line in stdout.splitlines():
        with contextlib.suppress(json.JSONDecodeError):
            hits.append(as_dict(parse_json(line)))
    return hits


def search(query: str, ext: str, lossless: bool) -> list[JsonObj]:
    """Search Soulseek for tracks matching query."""
    cleaned = query.lstrip("- ").strip()
    if not cleaned:
        return []
    args = ["search", "--json", "--free-slots"]
    args += ["--extension", ext] if lossless else ["--min-bitrate", "320"]
    args += ["--", cleaned]
    r = slsk(args)
    return parse_hits(r.stdout) if r.returncode in (0, 4) else []


def pick(hits: list[JsonObj], title: str, artist: str, album: str) -> JsonObj | None:
    """Choose the best matching track hit for title/artist/album."""
    wanted = norm(title)
    scored: list[tuple[tuple[bool, bool, bool, int, int], JsonObj]] = []
    for h in hits:
        path = as_str(h.get("path"))
        stem = norm(Path(path.replace("\\", "/")).stem)
        if wanted and f" {wanted} " not in f" {stem} ":
            continue
        ok, by_artist, by_album = plausible(path, artist, album)
        if not ok:
            continue
        score = (by_artist, by_album, bool(h.get("free_slot")), as_int(h.get("size")), as_int(h.get("speed")))
        scored.append((score, h))
    return max(scored, key=lambda s: s[0])[1] if scored else None


def replaced_log(add: Path | str | None = None) -> set[str]:
    """Read (and optionally append to) the superseded-directories log."""
    f = CACHE / "replaced.json"
    cur: set[str] = set()
    with contextlib.suppress(OSError, ValueError):
        raw = parse_json(f.read_text(encoding="utf-8"))
        if isinstance(raw, list):
            cur = {str(x) for x in raw}
    if add is not None:
        cur.add(str(add))
        write_json_atomic(f, list(sorted(cur)))
    return cur


def remote_parent(path: str) -> str:
    """Return parent directory of a Soulseek remote path (\\ or /)."""
    sep = "\\" if "\\" in path else "/"
    return path.rsplit(sep, 1)[0] if sep in path else ""


def folders(hits: list[JsonObj]) -> dict[tuple[str, str], list[JsonObj]]:
    """Group audio hits by (user, remote parent folder)."""
    out: dict[tuple[str, str], list[JsonObj]] = defaultdict(list)
    for h in hits:
        path = as_str(h.get("path"))
        if Path(path.replace("\\", "/")).suffix.lower() not in AUDIO:
            continue
        out[(as_str(h.get("user")), remote_parent(path))].append(h)
    return out


def pick_folder(
    hits: list[JsonObj], expected: int, lossless: bool, artist: str, album: str
) -> tuple[str, str, list[JsonObj]] | None:
    """Pick the best complete remote folder for an album."""
    best: tuple[tuple[bool, bool, bool, int, int, int], str, str, list[JsonObj]] | None = None
    for (user, parent), items in folders(hits).items():
        n = len(items)
        ok, _, by_album = plausible(parent, artist, album)
        if n < max(2, expected - 2) or not (ok and by_album):
            continue
        flac = sum(1 for h in items if as_str(h.get("path")).lower().endswith(".flac"))
        score = (
            bool(artist) and mentions(artist, parent),
            n >= expected,
            flac == n if lossless else True,
            -abs(n - expected),
            sum(1 for h in items if h.get("free_slot")),
            max((as_int(h.get("speed")) for h in items), default=0),
        )
        if best is None or score > best[0]:
            best = (score, user, parent, items)
    return (best[1], best[2], best[3]) if best else None


def _reap() -> None:
    for jobs in _running.values():
        for job in list(jobs):
            if job.proc.poll() is None:
                continue
            jobs.remove(job)
            if job.proc.returncode == 0:
                if job.done:
                    job.done()
            else:
                print(f"    fail {job.label}: exit {job.proc.returncode}")


def launch(
    kind: str,
    cmd: list[str],
    label: str,
    payload: str | None = None,
    done: Callable[[], None] | None = None,
) -> None:
    """Launch a background download process, respecting per-kind concurrency."""
    while True:
        _reap()
        if len(_running[kind]) < PARALLEL[kind]:
            break
        time.sleep(2)
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE if payload is not None else subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    if payload is not None and proc.stdin is not None:
        try:
            proc.stdin.write(payload)
        except BrokenPipeError:
            pass
        finally:
            with contextlib.suppress(OSError):
                proc.stdin.close()
    _running[kind].append(RunningJob(proc=proc, label=label, done=done))


def wait_all() -> None:
    """Wait for all queued background download jobs to finish."""
    pending = sum(len(j) for j in _running.values())
    if pending:
        print(f"\nwaiting for {pending} download job(s) to finish")
    while any(_running.values()):
        _reap()
        time.sleep(2)


def queue_slsk(
    items: list[JsonObj],
    target: Path,
    timeout: int,
    label: str,
    done: Callable[[], None] | None = None,
) -> None:
    """Queue a Soulseek download job via stdin JSON lines."""
    target.mkdir(parents=True, exist_ok=True)
    payload = "".join(json.dumps(h) + "\n" for h in items)
    launch(
        "slsk",
        ["soulseek-rs", "download", "--stdin", "-t", str(timeout), "--download-dir", str(target)],
        label,
        payload,
        done,
    )


def _search_track(
    pool: list[JsonObj], title: str, artist: str, info: AlbumSummary
) -> JsonObj | None:
    choice = pick(pool, title, artist, info.album)
    if choice:
        return choice
    queries = (f"{artist} {info.album} {title}", f"{artist} {title}" if artist else "")
    for raw_q in queries:
        q = " ".join(raw_q.split())
        if q:
            found = pick(search(q, info.ext, info.lossless), title, artist, info.album)
            if found:
                return found
    return None


def fetch(info: AlbumSummary, report: Diagnosis, cfg: FetchConfig) -> int:
    """Search and optionally download individual missing tracks."""
    got = 0
    ytdl = "" if len(report.missing) > cfg.ytdl_max else cfg.ytdl
    artist = credited(info.artist)
    base = " ".join(f"{artist} {info.album}".split())
    pool = search(base, info.ext, info.lossless) if base else []
    chosen: list[JsonObj] = []
    for want in report.missing:
        title = want.title
        label = title or f"track {want.track}"
        if not title:
            print(f"    skip {label}: no title, nothing to search for")
            continue
        choice = _search_track(pool, title, artist, info)
        if not choice:
            if ytdl:
                got += ytdl_one(info, want, cfg.dest, cfg.execute, ytdl)
            else:
                print(f"    miss {label}")
            continue
        print(f"    {'get ' if cfg.execute else 'find'} {label}  <- {choice.get('user')}")
        chosen.append(choice)
        got += 1
    if cfg.execute and chosen:
        target = cfg.dest / safe_name(info.artist) / safe_name(info.album)
        queue_slsk(chosen, target, cfg.timeout, f"tracks {info.album}")
    return got


def fetch_album(info: AlbumSummary, report: Diagnosis, cfg: FetchConfig) -> int:
    """Try downloading a full album folder from Soulseek, falling back to tracks."""
    expected = report.expected
    artist = credited(info.artist)
    query = " ".join(f"{artist} {info.album}".split()).lstrip("- ").strip()
    if query:
        r = slsk(["search", "--json", "--sort", "best", "--", query])
        choice = pick_folder(parse_hits(r.stdout), expected, info.lossless, artist, info.album)
        if choice:
            user, _parent, items = choice
            print(f"    {'get ' if cfg.execute else 'find'} folder {len(items)}/{expected} <- {user}")
            if not cfg.execute:
                return len(items)
            dirs = list(info.dirs)
            target = cfg.dest / safe_name(info.artist) / safe_name(info.album)

            def _mark_replaced() -> None:
                for d in dirs:
                    replaced_log(d)

            queue_slsk(items, target, cfg.timeout, f"folder {info.album}", _mark_replaced)
            return len(items)
    print(f"    miss folder ({expected} tracks), falling back to tracks")
    return fetch(info, report, cfg)

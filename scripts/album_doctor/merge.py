"""Merge staged downloads into the music library."""

from __future__ import annotations

import contextlib
import sys
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

from album_doctor.models import (
    AlbumKey,
    AlbumSummary,
    MergeConfig,
    TrackInfo,
    file_size,
    free_path,
    is_loose,
    move_file,
    norm,
    safe_name,
)
from album_doctor.diagnose import diagnose
from album_doctor.scanner import group, open_index, scan, summarise
from album_doctor.soulseek import replaced_log


@dataclass(frozen=True, slots=True)
class MergeIndex:
    """Lookup tables built from the existing library for merge matching."""

    lib: dict[AlbumKey, list[TrackInfo]]
    home: dict[AlbumKey, Path]
    titles: dict[AlbumKey, set[str]]
    owner: dict[AlbumKey, str]
    by_album: dict[tuple[str, str], list[AlbumKey]]
    by_slot: dict[tuple[str, str], list[AlbumKey]]
    wanted: dict[str, list[AlbumKey]]


def _wanted_missing_titles(
    infos: dict[AlbumKey, AlbumSummary], cfg: MergeConfig
) -> dict[str, list[AlbumKey]]:
    wanted: dict[str, list[AlbumKey]] = {}
    for key, info in infos.items():
        if is_loose(key):
            continue
        report = diagnose(info, cfg.use_mb, cfg.max_expected)
        if not report:
            continue
        for mt in report.missing:
            if n := norm(mt.title):
                wanted.setdefault(n, []).append(key)
    return wanted


def _build_merge_index(cfg: MergeConfig, lib: dict[AlbumKey, list[TrackInfo]]) -> MergeIndex:
    home: dict[AlbumKey, Path] = {}
    titles: dict[AlbumKey, set[str]] = {}
    owner: dict[AlbumKey, str] = {}
    by_album: dict[tuple[str, str], list[AlbumKey]] = defaultdict(list)
    by_slot: dict[tuple[str, str], list[AlbumKey]] = defaultdict(list)
    infos: dict[AlbumKey, AlbumSummary] = {}
    for key, tracks in lib.items():
        dirs: dict[Path, int] = defaultdict(int)
        for t in tracks:
            dirs[t.path.parent] += 1
        home[key] = max(dirs, key=lambda d: dirs[d])
        titles[key] = {norm(t.title) for t in tracks if t.title}
        info = summarise(tracks)
        infos[key] = info
        owner[key] = norm(info.artist)
        if not is_loose(key):
            by_slot[(safe_name(info.artist), safe_name(info.album))].append(key)
            if norm(info.album):
                by_album[(owner[key], norm(info.album))].append(key)
    return MergeIndex(lib, home, titles, owner, by_album, by_slot, _wanted_missing_titles(infos, cfg))


def _vote_wanted(idx: MergeIndex, artist: str, tracks: list[TrackInfo]) -> AlbumKey | None:
    votes: dict[AlbumKey, int] = defaultdict(int)
    for t in tracks:
        for k in idx.wanted.get(norm(t.title), []):
            if artist and idx.owner.get(k) == artist:
                votes[k] += 1
    return max(votes, key=lambda k: votes[k]) if votes else None


def _locate_staged(
    idx: MergeIndex, staging: Path, key: AlbumKey, info: AlbumSummary, tracks: list[TrackInfo]
) -> AlbumKey | None:
    rel = tracks[0].path.parent.relative_to(staging).parts
    if len(rel) >= 2:
        slot = idx.by_slot.get((rel[0], rel[1]), [])
        if len(slot) == 1:
            return slot[0]
    artist = norm(info.artist)
    if voted := _vote_wanted(idx, artist, tracks):
        return voted
    if key in idx.home:
        return key
    cands = idx.by_album.get((artist, norm(info.album)), [])
    return cands[0] if len(cands) == 1 else None


def _supersede_old(
    cur_tracks: list[TrackInfo], title: str, old_dir: Path, execute: bool
) -> None:
    for cur in cur_tracks:
        if cur.title and norm(cur.title) == norm(title):
            print(f"    old  {cur.path.name}")
            if execute:
                old_dir.mkdir(parents=True, exist_ok=True)
                move_file(cur.path, free_path(old_dir / cur.path.name))


def _handle_dup(path: Path, cfg: MergeConfig, suffix: str = "") -> tuple[int, int]:
    print(f"    dup  {path.name}{suffix}")
    if cfg.execute and cfg.prune:
        path.unlink()
    return 0, 1


def _execute_move(src: Path, dest: Path, target: Path) -> bool:
    try:
        dest.mkdir(parents=True, exist_ok=True)
    except OSError as err:
        print(f"    error {err}", file=sys.stderr)
        return False
    return move_file(src, target)


def _place_staged_track(
    t: TrackInfo,
    dest: Path,
    have: set[str],
    cfg: MergeConfig,
    supersede_ctx: tuple[bool, list[TrackInfo], Path],
) -> tuple[int, int]:
    supersede, cur_tracks, old_dir = supersede_ctx
    if t.title and norm(t.title) in have:
        return _handle_dup(t.path, cfg)
    if supersede:
        _supersede_old(cur_tracks, t.title, old_dir, cfg.execute)
    target = dest / t.path.name
    if target.exists():
        return _handle_dup(t.path, cfg, " (same name)")
    print(f"    {'mv  ' if cfg.execute else 'plan'} {t.path.name}")
    if cfg.execute and not _execute_move(t.path, dest, target):
        return 0, 0
    if t.title:
        have.add(norm(t.title))
    return 1, 0


def _merge_album_group(
    raw_key: AlbumKey,
    tracks: list[TrackInfo],
    idx: MergeIndex,
    cfg: MergeConfig,
    ctx: tuple[set[str], Path],
) -> tuple[int, int]:
    replaced, old_dir = ctx
    info = summarise(tracks)
    key = _locate_staged(idx, cfg.staging, raw_key, info, tracks) or raw_key
    dest = idx.home.get(key)
    if dest is None:
        dest = cfg.library / safe_name(info.artist) / safe_name(info.album)
        print(f"{info.artist} - {info.album}  (new) {dest}")
    else:
        print(f"{info.artist} - {info.album}  -> {dest}")
    supersede = str(dest) in replaced
    if supersede:
        idx.titles[key] = set()
    have = idx.titles.setdefault(key, set())
    moved, dupes = 0, 0
    for t in sorted(tracks, key=lambda tr: (-file_size(tr.path), tr.path.name)):
        m_inc, d_inc = _place_staged_track(t, dest, have, cfg, (supersede, idx.lib.get(key, []), old_dir))
        moved += m_inc
        dupes += d_inc
    return moved, dupes


def _prune_empty_dirs(staging: Path) -> None:
    for d in sorted(staging.rglob("*"), key=lambda p: -len(p.parts)):
        with contextlib.suppress(OSError):
            if d.is_dir() and not any(d.iterdir()):
                d.rmdir()


def merge(cfg: MergeConfig) -> int:
    """Merge staged audio files into the library, archiving superseded tracks."""
    if not cfg.staging.exists():
        sys.exit(f"nothing at {cfg.staging}")
    old_dir = cfg.staging / "superseded"
    db = open_index()
    lib = group(scan(cfg.library, db, verbose=True, skip=(cfg.library / "playlists",)), cfg.mixed)
    idx = _build_merge_index(cfg, lib)
    replaced = replaced_log()
    moved, dupes = 0, 0
    staged = group(scan(cfg.staging, db, skip=(old_dir, cfg.staging / "dupes")), mixed=99)
    for raw_key, tracks in sorted(staged.items(), key=lambda kv: str(kv[0])):
        m_inc, d_inc = _merge_album_group(raw_key, tracks, idx, cfg, (replaced, old_dir))
        moved += m_inc
        dupes += d_inc
    if cfg.execute:
        _prune_empty_dirs(cfg.staging)
    verb = "moved" if cfg.execute else "to move"
    print(f"\n{moved} {verb}, {dupes} duplicate(s)" + (" removed" if cfg.execute and cfg.prune else ""))
    return 0

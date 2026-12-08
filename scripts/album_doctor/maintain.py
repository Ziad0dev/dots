"""Library maintenance commands: organize, dedupe, and consolidate."""

from __future__ import annotations

import contextlib
import sys
from collections import defaultdict
from pathlib import Path

from album_doctor.models import (
    TrackInfo,
    file_size,
    free_path,
    is_loose,
    move_file,
    norm,
    quality,
    safe_name,
    stem_key,
    variant,
)
from album_doctor.scanner import group, open_index, scan, summarise


def _plan_organize(library: Path, loose: list[TrackInfo]) -> tuple[dict[Path, list[TrackInfo]], int]:
    discs: dict[tuple[str, str], set[int]] = defaultdict(set)
    for t in loose:
        discs[(norm(t.artist), norm(t.album))].add(t.disc or 1)
    plan: dict[Path, list[TrackInfo]] = defaultdict(list)
    skipped = 0
    for t in loose:
        if not t.artist or not t.album:
            skipped += 1
            continue
        dest = library / safe_name(t.artist) / safe_name(t.album)
        if len(discs[(norm(t.artist), norm(t.album))]) > 1:
            dest = dest / f"Disc {(t.disc or 1):02d}"
        plan[dest].append(t)
    return plan, skipped


def _move_dest_items(dest: Path, items: list[TrackInfo], execute: bool) -> tuple[int, int]:
    moved, clash = 0, 0
    for t in sorted(items, key=lambda tr: tr.path.name):
        target = dest / t.path.name
        if target.exists():
            clash += 1
            continue
        moved += 1
        if execute and not move_file(t.path, target):
            moved -= 1
    return moved, clash


def _apply_organize_plan(plan: dict[Path, list[TrackInfo]], execute: bool) -> tuple[int, int]:
    moved, clash = 0, 0
    for dest in sorted(plan, key=str):
        items = plan[dest]
        print(f"{dest}   ({len(items)} files)")
        if execute:
            try:
                dest.mkdir(parents=True, exist_ok=True)
            except OSError as err:
                print(f"    error {err}", file=sys.stderr)
                continue
        m_inc, c_inc = _move_dest_items(dest, items, execute)
        moved += m_inc
        clash += c_inc
    return moved, clash


def organize(library: Path, execute: bool, mixed: int, only: str) -> int:
    """File tracks from unorganized/loose folders into artist/album directories."""
    db = open_index()
    skip = (library / "playlists",)
    albums = group(scan(library, db, verbose=True, skip=skip), mixed)
    if only:
        loose = [t for t in scan(library, db, skip=skip) if only.lower() in str(t.path.parent).lower()]
    else:
        loose = [t for key, items in albums.items() if is_loose(key) for t in items]
    if not loose:
        print("nothing matched; pass --filter <folder> to organize a specific folder")
        return 0
    plan, skipped = _plan_organize(library, loose)
    moved, clash = _apply_organize_plan(plan, execute)
    if execute:
        for d in sorted({t.path.parent for t in loose}, key=lambda p: -len(p.parts)):
            if d.exists() and d != library and not any(d.iterdir()):
                with contextlib.suppress(OSError):
                    d.rmdir()
    verb = "moved" if execute else "to move"
    clash_msg = f", {clash} name clash(es) left alone" if clash else ""
    skip_msg = f", {skipped} untagged file(s) left alone" if skipped else ""
    print(f"\n{len(plan)} album folder(s), {moved} file(s) {verb}{clash_msg}{skip_msg}")
    return 0


def _drop_duplicate(t: TrackInfo, library: Path, quarantine: Path, prune: bool) -> None:
    if prune:
        try:
            t.path.unlink()
        except OSError as err:
            print(f"    error {err}", file=sys.stderr)
        return
    dest = free_path(quarantine / t.path.relative_to(library))
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
    except OSError as err:
        print(f"    error {err}", file=sys.stderr)
        return
    move_file(t.path, dest)


def _dedupe_group(
    d: Path, items: list[TrackInfo], library: Path, quarantine: Path, flags: tuple[bool, bool]
) -> int:
    execute, prune = flags
    items.sort(key=quality, reverse=True)
    keep = items[0]
    drop = [
        t for t in items[1:] if not (keep.length and t.length and abs(keep.length - t.length) > 2.0)
    ]
    if not drop:
        return 0
    print(f"{d}")
    print(f"    keep {keep.path.name}  ({keep.length:.0f}s)")
    for t in drop:
        print(f"    {'drop' if execute else 'plan'} {t.path.name}  ({t.length:.0f}s)")
        if execute:
            _drop_duplicate(t, library, quarantine, prune)
    return len(drop)


def _dedupe_dir(
    d: Path, tracks: list[TrackInfo], library: Path, quarantine: Path, flags: tuple[bool, bool]
) -> tuple[int, int]:
    by_name: dict[str, list[TrackInfo]] = defaultdict(list)
    for t in tracks:
        if key := variant(t.title) or stem_key(t.path):
            by_name[key].append(t)
    groups, removed = 0, 0
    for _key, items in sorted(by_name.items()):
        if len(items) < 2:
            continue
        dropped = _dedupe_group(d, items, library, quarantine, flags)
        if dropped:
            groups += 1
            removed += dropped
    return groups, removed


def dedupe(library: Path, staging: Path, execute: bool, prune: bool) -> int:
    """Remove or quarantine duplicate recordings within each album folder."""
    db = open_index()
    tracks = scan(library, db, verbose=True, skip=(library / "playlists",))
    per_dir: dict[Path, list[TrackInfo]] = defaultdict(list)
    for t in tracks:
        per_dir[t.path.parent].append(t)
    quarantine = staging / "dupes"
    removed, groups = 0, 0
    for d in sorted(per_dir, key=str):
        g_inc, r_inc = _dedupe_dir(d, per_dir[d], library, quarantine, (execute, prune))
        groups += g_inc
        removed += r_inc
    where = "deleted" if (execute and prune) else (f"moved to {quarantine}" if execute else "to remove")
    print(f"\n{groups} duplicated track(s) in {groups} group(s), {removed} file(s) {where}")
    return 0


def _unlink_quiet(path: Path) -> None:
    try:
        path.unlink()
    except OSError as err:
        print(f"    error {err}", file=sys.stderr)


def _rmdir_if_empty(d: Path) -> None:
    if d.exists() and not any(d.iterdir()):
        with contextlib.suppress(OSError):
            d.rmdir()
            print(f"    rmdir {d.name}")


def _move_split_track(
    d: Path, t: TrackInfo, primary: Path, have: set[str], flags: tuple[bool, bool]
) -> tuple[int, int]:
    execute, prune = flags
    n = norm(t.title)
    target = primary / t.path.name
    if (n and n in have) or target.exists():
        print(f"    dup  {d.name}/{t.path.name}")
        if execute and prune:
            _unlink_quiet(t.path)
        return 0, 1
    print(f"    {'mv  ' if execute else 'plan'} {d.name}/{t.path.name}")
    if execute and not move_file(t.path, target):
        return 0, 0
    if n:
        have.add(n)
    return 1, 0


def _merge_split_dir(
    d: Path,
    items: list[TrackInfo],
    primary: Path,
    have: set[str],
    flags: tuple[bool, bool],
) -> tuple[int, int]:
    merged, dupes = 0, 0
    for t in sorted(items, key=lambda tr: -file_size(tr.path)):
        m_inc, d_inc = _move_split_track(d, t, primary, have, flags)
        merged += m_inc
        dupes += d_inc
    if flags[0]:
        _rmdir_if_empty(d)
    return merged, dupes


def _group_split_albums(
    library: Path, mixed: int
) -> dict[tuple[str, str], dict[Path, list[TrackInfo]]]:
    db = open_index()
    albums = group(scan(library, db, verbose=True, skip=(library / "playlists",)), mixed)
    by_name: dict[tuple[str, str], dict[Path, list[TrackInfo]]] = defaultdict(dict)
    for key, tracks in albums.items():
        if is_loose(key):
            continue
        info = summarise(tracks)
        label = (norm(info.artist), norm(info.album))
        if label[1]:
            for t in tracks:
                by_name[label].setdefault(t.path.parent, []).append(t)
    return by_name


def consolidate(library: Path, execute: bool, prune: bool, mixed: int) -> int:
    """Merge duplicate folders of the same album into the primary folder."""
    merged, dupes, folders_cnt = 0, 0, 0
    for label, dirs in sorted(_group_split_albums(library, mixed).items()):
        if len(dirs) < 2:
            continue
        folders_cnt += 1
        primary = max(dirs, key=lambda d: (len(dirs[d]), str(d)))
        print(f"{label[0] or '?'} - {label[1]}  -> {primary}")
        have = {norm(t.title) for t in dirs[primary] if t.title}
        for d in sorted(dirs, key=str):
            if d != primary:
                m_inc, d_inc = _merge_split_dir(d, dirs[d], primary, have, (execute, prune))
                merged += m_inc
                dupes += d_inc
    verb = "moved" if execute else "to move"
    print(f"\n{folders_cnt} split album(s), {merged} {verb}, {dupes} duplicate(s)" + (" removed" if execute and prune else ""))
    return 0

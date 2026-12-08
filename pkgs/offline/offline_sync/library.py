"""Kiwix ZIM library synchronization."""

from __future__ import annotations

import json
import os
import re
import subprocess
import urllib.parse
import xml.etree.ElementTree as ET
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

from offline_sync.common import (
    ATOM,
    CATALOG,
    DATED,
    FLAVOURS,
    GIB,
    NET_ERRORS,
    JsonDict,
    aria2,
    as_dict,
    as_str,
    check_http_url,
    fetch,
    free_space,
    get_dict,
    get_list,
    load_manifest,
    log,
    write_atomic,
)


@dataclass(frozen=True, slots=True)
class BookPlan:
    size: int
    book: str
    directory: Path
    filename: str
    metalink: str


def split_book(book: str) -> tuple[str, str]:
    for flavour in FLAVOURS:
        if book.endswith("_" + flavour):
            return book[: -len(flavour) - 1], flavour
    return book, ""


def _entry_candidate(entry: ET.Element, flavour: str) -> tuple[str, str, int] | None:
    if (entry.findtext("a:flavour", "", ATOM) or "").strip() != flavour:
        return None
    for link in entry.findall("a:link", ATOM):
        href = link.get("href")
        if link.get("type") == "application/x-zim" and href:
            updated = entry.findtext("a:updated", "", ATOM) or ""
            return updated, href, int(link.get("length") or 0)
    return None


def resolve(book: str) -> tuple[str, str, int] | None:
    """Newest release of a book: (updated, metalink URL, size in bytes)."""
    name, flavour = split_book(book)
    query = urllib.parse.urlencode({"name": name, "count": 100})
    root = ET.fromstring(fetch(f"{CATALOG}?{query}"))
    best: tuple[str, str, int] | None = None
    for entry in root.findall("a:entry", ATOM):
        candidate = _entry_candidate(entry, flavour)
        if candidate is not None and (best is None or candidate[0] > best[0]):
            best = candidate
    return best


def complete_zims(directory: Path) -> list[Path]:
    if not directory.is_dir():
        return []
    return [
        zim
        for zim in sorted(directory.glob("*.zim"))
        if not (directory / (zim.name + ".aria2")).exists()
    ]


def finished_zims(config: JsonDict) -> list[Path]:
    kiwix = get_dict(config, "kiwix")
    library = Path(as_str(kiwix.get("library")))
    book_dirs = {Path(as_str(as_dict(b).get("dir"))) for b in get_list(kiwix, "books")}
    directories = {library.parent} | book_dirs
    return [z for d in sorted(directories) for z in complete_zims(d)]


def write_shelf(config: JsonDict) -> None:
    """Links to every finished book in one directory for the Kiwix desktop app."""
    shelf = Path(as_str(get_dict(config, "kiwix").get("shelf")))
    shelf.mkdir(parents=True, exist_ok=True)
    wanted = {z.name: z for z in finished_zims(config)}
    for link in shelf.iterdir():
        if link.is_symlink() and (
            link.name not in wanted or Path(os.readlink(link)) != wanted[link.name]
        ):
            link.unlink()
    for name, target in wanted.items():
        if not (shelf / name).is_symlink():
            (shelf / name).symlink_to(target)


def write_library(config: JsonDict) -> None:
    """library.xml lists every finished ZIM; kiwix-serve reloads it on change."""
    library = Path(as_str(get_dict(config, "kiwix").get("library")))
    zims = [str(z) for z in finished_zims(config)]
    write_shelf(config)
    tmp = library.with_name(library.name + ".tmp")
    tmp.unlink(missing_ok=True)
    if zims:
        result = subprocess.run(
            ["kiwix-manage", str(tmp), "add", *zims],
            capture_output=True,
            text=True,
            check=False,
        )
        if result.returncode != 0 or not tmp.exists():
            log(f"! kiwix-manage: {result.stderr.strip()[:500]}")
            tmp.unlink(missing_ok=True)
            if library.exists():
                return
    if not tmp.exists():
        tmp.write_text('<library version="20110515"></library>\n', encoding="utf-8")
    os.replace(tmp, library)


def ensure_library(config: JsonDict) -> None:
    """An empty library.xml, so kiwix-serve can start before the first book."""
    library = Path(as_str(get_dict(config, "kiwix").get("library")))
    library.parent.mkdir(parents=True, exist_ok=True)
    if not library.exists():
        write_library(config)


def valid_zim_name(filename: str) -> bool:
    bad = ("/" in filename) or ("\\" in filename) or (".." in filename) or filename.startswith(".")
    return bool(filename and filename.endswith(".zim") and not bad)


def metalink_has_hash(url: str) -> bool:
    """Confirm a metalink carries a SHA-256 hash so aria2 cannot skip verification."""
    root = ET.fromstring(fetch(url, max_bytes=1 << 20))
    for elem in root.iter():
        tag = elem.tag.rsplit("}", 1)[-1]
        is_sha = tag == "hash" and (elem.get("type") or "").lower() == "sha-256"
        if is_sha and re.fullmatch(r"[0-9a-fA-F]{64}", (elem.text or "").strip()):
            return True
    return False


def _validate_metalink(book: str, metalink: str) -> str | None:
    try:
        check_http_url(metalink)
    except ValueError as error:
        log(f"! {book}: rejected catalog URL ({error})")
        return None
    filename = Path(urllib.parse.urlparse(metalink).path).name.removesuffix(".meta4")
    if not valid_zim_name(filename):
        log(f"! {book}: rejected unsafe filename {filename!r}")
        return None
    return filename


def _plan_book(item: JsonDict) -> BookPlan | None:
    book = as_str(item.get("book"))
    try:
        hit = resolve(book)
    except NET_ERRORS as error:
        log(f"! {book}: catalog lookup failed ({error}); keeping what is on disk")
        return None
    if hit is None:
        log(f"! {book}: not in the Kiwix catalog (renamed or withdrawn?)")
        return None
    _, metalink, size = hit
    filename = _validate_metalink(book, metalink)
    return BookPlan(size, book, Path(as_str(item.get("dir"))), filename, metalink) if filename else None


def _can_download_book(plan: BookPlan, target: Path) -> bool:
    have = target.stat().st_size if target.exists() else 0
    if free_space(plan.directory) < plan.size - have + 2 * GIB:
        log(f"! {plan.book}: needs {plan.size / GIB:.1f} GiB, {plan.directory} is too full; skipped")
        return False
    try:
        if not metalink_has_hash(plan.metalink):
            log(f"! {plan.book}: metalink has no SHA-256 hash; skipped")
            return False
    except NET_ERRORS as error:
        log(f"! {plan.book}: metalink check failed ({error}); skipped")
        return False
    return True


def _download_book(plan: BookPlan, limit: str) -> bool:
    target = plan.directory / plan.filename
    partial = plan.directory / (plan.filename + ".aria2")
    if target.exists() and not partial.exists():
        return True
    if not _can_download_book(plan, target):
        return False
    log(f"↓ {plan.book} ({plan.size / GIB:.1f} GiB) → {plan.directory}")
    resume = ("--check-integrity=true",) if partial.exists() else ()
    if not aria2(plan.metalink, plan.directory, limit, "--follow-metalink=mem", *resume):
        log(f"! {plan.book}: download failed; it resumes on the next run")
        return False
    log(f"✓ {plan.filename}")
    return True


def _remove_older_zims(plan: BookPlan) -> None:
    for old in plan.directory.glob(f"{plan.book}_*.zim"):
        match = DATED.match(old.name)
        is_old = match is not None and match["book"] == plan.book and old.name != plan.filename
        if is_old and not (plan.directory / (old.name + ".aria2")).exists():
            log(f"  removing the older {old.name}")
            old.unlink()


def sync_library(config: JsonDict, on_book_done: Callable[[JsonDict], None]) -> None:
    kiwix = get_dict(config, "kiwix")
    limit = as_str(config.get("downloadLimit"))
    manifest_path = Path(as_str(config.get("stateDir"))) / "kiwix-manifest.json"
    manifest = load_manifest(manifest_path)

    ensure_library(config)
    plans = [p for raw in get_list(kiwix, "books") if (p := _plan_book(as_dict(raw))) is not None]
    plans.sort(key=lambda p: (p.size, p.book))

    for plan in plans:
        plan.directory.mkdir(parents=True, exist_ok=True)
        if not _download_book(plan, limit):
            continue
        manifest[plan.book] = str(plan.directory / plan.filename)
        write_atomic(manifest_path, json.dumps(manifest, indent=1, sort_keys=True))
        _remove_older_zims(plan)
        write_library(config)
        on_book_done(config)

    wanted = {as_str(as_dict(item).get("book")) for item in get_list(kiwix, "books")}
    for book in sorted(set(manifest) - wanted):
        path = Path(manifest.pop(book))
        if path.exists():
            log(f"  removing {path.name} (no longer configured)")
            path.unlink()
    write_atomic(manifest_path, json.dumps(manifest, indent=1, sort_keys=True))
    write_library(config)

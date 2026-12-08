"""Restic staging snapshot and hello-page SQLite backup."""

from __future__ import annotations

import contextlib
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path

from .common import CliError, die, run_cmd, which

RESTIC_UNITS: tuple[str, ...] = (
    "sonarr.service", "radarr.service", "prowlarr.service", "qbittorrent.service",
    "jellyfin.service", "audiobookshelf.service", "calibre-web.service",
)
RESTIC_SOURCES: tuple[str, ...] = (
    "sonarr", "radarr", "private/prowlarr", "qBittorrent",
    "jellyfin", "audiobookshelf", "calibre-web",
)
RSYNC_EXCLUDES: tuple[str, ...] = (
    "--exclude=MediaCover/", "--exclude=logs/", "--exclude=Cache/", "--exclude=CachedData/",
    "--exclude=Code Cache/", "--exclude=GPUCache/", "--exclude=ShaderCache/",
    "--exclude=node_modules/", "--exclude=.direnv/", "--exclude=target/",
    "--exclude=zig-cache/", "--exclude=zig-out/", "--exclude=.venv/", "--exclude=__pycache__/",
)


def _stage_sources(work: Path) -> None:
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True, mode=0o700, exist_ok=True)
    os.chmod(work, 0o700)
    for source in RESTIC_SOURCES:
        src_dir = Path(f"/var/lib/{source}")
        if not src_dir.is_dir():
            print(f"dots-restic-snapshot: skipping missing /var/lib/{source}", file=sys.stderr)
            continue
        dest = work / Path(source).name
        dest.mkdir(parents=True, mode=0o700, exist_ok=True)
        os.chmod(dest, 0o700)
        ex = [*RSYNC_EXCLUDES, *(("--exclude=/metadata/", "--exclude=/log/") if source == "jellyfin" else ())]
        run_cmd(["rsync", "-aHAX", "--numeric-ids", *ex, f"{src_dir}/", f"{dest}/"], capture=False)


def _swap_staging(staging: Path, work: Path, old: Path) -> None:
    shutil.rmtree(old, ignore_errors=True)
    if staging.exists() or staging.is_symlink():
        os.rename(staging, old)
    os.rename(work, staging)
    shutil.rmtree(old, ignore_errors=True)


def _cleanup_restic(staging: Path, work: Path, old: Path, active: list[str]) -> None:
    shutil.rmtree(work, ignore_errors=True)
    if not staging.exists() and old.exists():
        with contextlib.suppress(OSError):
            os.rename(old, staging)
    if active:
        subprocess.run(["systemctl", "start", *active], check=False)


def _execute_restic_snapshot(cleaned: str) -> int:
    staging, work, old = Path(cleaned), Path(f"{cleaned}.new"), Path(f"{cleaned}.old")
    active = [u for u in RESTIC_UNITS if run_cmd(["systemctl", "is-active", "--quiet", u], check=False).code == 0]
    try:
        if active:
            run_cmd(["systemctl", "stop", *active], capture=False)
        _stage_sources(work)
        _swap_staging(staging, work, old)
    except CliError as err:
        _cleanup_restic(staging, work, old, active)
        print(f"dots-restic-snapshot: {err.message}", file=sys.stderr)
        return err.code
    except BaseException:
        _cleanup_restic(staging, work, old, active)
        raise
    if active:
        run_cmd(["systemctl", "start", *active], capture=False)
    return 0


def run_restic_snapshot(argv: list[str]) -> int:
    """Entrypoint for dots-restic-snapshot."""
    if argv and argv[0] in ("-h", "--help", "help"):
        print("usage: dots-restic-snapshot STAGING_DIR")
        return 0
    cleaned = argv[0].rstrip("/") if argv else ""
    if not cleaned:
        msg = "dots-restic-snapshot: refusing unsafe staging dir" if (argv and argv[0]) else "usage: dots-restic-snapshot STAGING_DIR"
        print(msg, file=sys.stderr)
        return 2 if (argv and argv[0]) else 1
    try:
        return _execute_restic_snapshot(cleaned)
    except CliError as err:
        print(f"dots-restic-snapshot: {err.message}", file=sys.stderr)
        return err.code


def _resolve_hello_paths(argv: list[str]) -> tuple[Path, Path]:
    state_env = os.environ.get("STATE_DIR")
    db_env = os.environ.get("DB_PATH")
    base = Path(state_env) if state_env else Path.cwd()
    db_path = Path(db_env) if db_env else (base / "data.db")
    dest_raw = argv[0] if argv else (os.environ.get("BACKUP_DIR") or "")
    dest = Path(dest_raw) if dest_raw else ((Path(state_env) / "backups") if state_env else (db_path.parent / "backups"))
    return db_path, dest


def _dump_sqlite_to_fd(snap_db: Path, fd: int) -> None:
    if which("sqlite3") is not None:
        with os.fdopen(fd, "wb") as fh:
            proc = subprocess.run(["sqlite3", "--", str(snap_db), ".dump"], stdout=fh, check=False)
        if proc.returncode != 0:
            die("sqlite3 .dump failed", code=proc.returncode or 1)
        return
    conn = sqlite3.connect(str(snap_db), timeout=15.0)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            for line in conn.iterdump():
                fh.write(f"{line}\n")
    finally:
        conn.close()


def _sqlite_backup_and_dump(db_path: Path, snap_db: Path, snap_sql: Path) -> None:
    src = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=15.0)
    try:
        dst = sqlite3.connect(str(snap_db), timeout=15.0)
        try:
            src.backup(dst)
        finally:
            dst.close()
    finally:
        src.close()
    os.chmod(snap_db, 0o600)
    fd, tmp_name = tempfile.mkstemp(dir=snap_sql.parent, prefix=f".{snap_sql.name}.", suffix=".tmp")
    try:
        os.chmod(tmp_name, 0o600)
        _dump_sqlite_to_fd(snap_db, fd)
        os.replace(tmp_name, snap_sql)
    except BaseException:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def _prune_matching(dest: Path, prefix: str, suffix: str, keep: int = 14) -> None:
    files = [
        p for p in dest.iterdir()
        if p.is_file() and not p.is_symlink() and p.name.startswith(prefix) and p.name.endswith(suffix)
    ]
    ranked = sorted(files, key=lambda p: p.stat().st_mtime_ns, reverse=True)
    for stale in ranked[keep:]:
        stale.unlink(missing_ok=True)


def run_hello_page_backup(argv: list[str]) -> int:
    """Entrypoint for hello-page SQLite notes backup (ports pkgs/hello-page/tools/backup.sh)."""
    if argv and argv[0] in ("-h", "--help", "help"):
        print("usage: hello-page-backup [destination-directory]")
        return 0
    db_path, dest = _resolve_hello_paths(argv)
    old_umask = os.umask(0o077)
    try:
        dest.mkdir(parents=True, mode=0o700, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        snap_db = dest / f"data-{stamp}.db"
        snap_sql = dest / f"notes-{stamp}.sql"
        _sqlite_backup_and_dump(db_path, snap_db, snap_sql)
        _prune_matching(dest, "data-", ".db")
        _prune_matching(dest, "notes-", ".sql")
        print(snap_sql)
        return 0
    except (CliError, OSError, sqlite3.Error) as err:
        print(f"hello-page-backup: {err}", file=sys.stderr)
        return err.code if isinstance(err, CliError) else 1
    finally:
        os.umask(old_umask)


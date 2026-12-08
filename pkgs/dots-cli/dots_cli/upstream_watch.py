"""Upstream condition watcher for the Quickshell bar (ports scripts/dots-upstream-watch.sh)."""

from __future__ import annotations

import contextlib
import json
import os
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    JsonValue,
    NotifyOpts,
    atomic_write_text,
    notify,
    parse_json,
    xdg_cache_home,
    xdg_state_home,
)
from .upstream_watch_io import (
    BASH_PRELUDE,
    WatchMode,
    WatchRow,
    WatchSpec,
    WatchState,
    discover_watches,
    read_bounded,
    recall,
    slug,
    store,
)

USAGE = "usage: dots-upstream-watch {json|status|notify}"


@dataclass(frozen=True, slots=True)
class RunModeCmd:
    kind: Literal["mode"]
    mode: WatchMode


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class BadUsageCmd:
    kind: Literal["bad"] = "bad"


type UpstreamCmd = RunModeCmd | HelpCmd | BadUsageCmd


def _emit_error(msg: str) -> int:
    payload: dict[str, JsonValue] = {"error": msg, "checkedAt": "", "landed": 0, "watches": []}
    print(json.dumps(payload, indent=2))
    return 0


def _parse_cmd(argv: list[str]) -> UpstreamCmd:
    if len(argv) > 1:
        return BadUsageCmd()
    raw = argv[0] if argv else "json"
    modes: dict[str, WatchMode] = {"json": "json", "status": "status", "notify": "notify"}
    if raw in modes:
        return RunModeCmd(kind="mode", mode=modes[raw])
    if raw in ("-h", "--help", "help"):
        return HelpCmd()
    return BadUsageCmd()


def _is_cache_fresh(cache: Path, ttl: int) -> bool:
    if cache.is_symlink() or not cache.is_file():
        return False
    try:
        return (time.time() - cache.stat().st_mtime) < ttl
    except OSError:
        return False


def _try_cached_json(cache: Path, ttl: int) -> str | None:
    if not _is_cache_fresh(cache, ttl):
        return None
    cached = read_bounded(cache)
    if not cached.strip():
        return None
    try:
        parse_json(cached)
    except json.JSONDecodeError:
        return None
    return cached.rstrip("\n")


def _eval_one_watch(spec: WatchSpec, env: dict[str, str]) -> WatchRow:
    safe_url = spec.url if spec.url.startswith("https://") else ""
    if spec.check_exe is not None:
        cmd = [str(spec.check_exe)]
    elif spec.check_script:
        cmd = ["bash", "-c", spec.check_script]
    else:
        return WatchRow(spec.name, spec.description, safe_url, "error", "watch has no executable check")
    try:
        proc = subprocess.run(
            cmd,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=90.0,
            check=False,
        )
        state: WatchState = "landed" if proc.returncode == 0 else ("waiting" if proc.returncode == 1 else "error")
        detail = (proc.stdout or "").removesuffix("\n")[:600]
    except subprocess.TimeoutExpired:
        state, detail = "error", "check timed out"
    except OSError as exc:
        state, detail = "error", str(exc)[:600]
    return WatchRow(spec.name, spec.description, safe_url, state, detail)


def _run_all_watches(specs: list[WatchSpec], statedir: Path) -> list[WatchRow]:
    fd, prelude_path = tempfile.mkstemp(prefix=".upstream-prelude-", suffix=".sh")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(BASH_PRELUDE)
        env = dict(os.environ, statedir=str(statedir), BASH_ENV=prelude_path)
        rows = [_eval_one_watch(sp, env) for sp in specs]
    finally:
        if os.path.exists(prelude_path):
            os.unlink(prelude_path)
    return sorted(rows, key=lambda r: (r.state != "landed", r.name))


def _print_status(checked_at: str, rows: list[WatchRow], landed: int) -> None:
    labels: dict[WatchState, str] = {"landed": "LANDED ", "waiting": "waiting", "error": "error  "}
    print(f"checked {checked_at}\n")
    for row in rows:
        head = f"{labels[row.state]}  {row.name}" + (f"  {row.description}" if row.description else "")
        parts = [head]
        if row.url:
            parts.append(f"           {row.url}")
        if row.detail:
            parts.append("           " + row.detail.replace("\n", "\n           "))
        print("\n".join(parts))
    print(f"\nlanded {landed} of {len(rows)}")


def _notify_landed(rows: list[WatchRow], statedir: Path) -> None:
    for row in rows:
        if not row.name:
            continue
        key = f"state.{slug(row.name)}"
        prev = recall(statedir, key)
        if row.state == "landed" and prev != "landed":
            notify(
                "Upstream fix landed",
                row.description or row.name,
                opts=NotifyOpts(app_name="dots-upstream", urgency="normal"),
            )
        if row.state != "error":
            store(statedir, key, row.state)


def _emit_mode_result(
    mode: WatchMode,
    rendered: str,
    checked_at: str,
    rows: list[WatchRow],
    statedir: Path,
) -> None:
    if mode == "json":
        print(rendered)
    elif mode == "notify":
        _notify_landed(rows, statedir)
    else:
        _print_status(checked_at, rows, sum(1 for r in rows if r.state == "landed"))


def _execute_mode(mode: WatchMode) -> int:
    cache = xdg_cache_home() / "dots-upstream-watch.json"
    statedir = xdg_state_home() / "dots" / "upstream-watch"
    raw_ttl = os.environ.get("DOTS_UPSTREAM_TTL", "3600")
    ttl = int(raw_ttl) if raw_ttl.lstrip("-").isdigit() else 3600
    specs = discover_watches()
    if specs is None:
        return _emit_error("no watch directory configured")
    try:
        statedir.mkdir(parents=True, exist_ok=True)
    except OSError:
        return _emit_error(f"cannot create {statedir}")
    if mode == "json" and (hit := _try_cached_json(cache, ttl)) is not None:
        print(hit)
        return 0
    rows = _run_all_watches(specs, statedir)
    checked_at = datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
    payload: dict[str, JsonValue] = {
        "error": "",
        "checkedAt": checked_at,
        "watches": [
            {"name": r.name, "description": r.description, "url": r.url, "state": r.state, "detail": r.detail}
            for r in rows
        ],
        "landed": sum(1 for r in rows if r.state == "landed"),
    }
    rendered = json.dumps(payload, indent=2)
    with contextlib.suppress(OSError):
        atomic_write_text(cache, f"{rendered}\n")
    _emit_mode_result(mode, rendered, checked_at, rows, statedir)
    return 0


def run_upstream_watch(argv: list[str]) -> int:
    """Entrypoint for dots-upstream-watch."""
    cmd = _parse_cmd(argv)
    match cmd:
        case RunModeCmd(mode=mode):
            return _execute_mode(mode)
        case HelpCmd():
            print(USAGE)
            return 0
        case BadUsageCmd():
            print(USAGE, file=sys.stderr)
            return 2
        case _ as unreachable:
            assert_never(unreachable)

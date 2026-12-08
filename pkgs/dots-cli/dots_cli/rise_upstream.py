"""Track upstream Rise bar commits (ports scripts/rise-upstream.sh)."""

from __future__ import annotations

import os
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import CliError, CmdSpec, atomic_write_text, die, dots_dir, run_cmd, xdg_cache_home

RISE_REPO = "https://github.com/HANCORE-linux/quickshell-dots.git"
RISE_SUBDIR = "versions/V1/variants/V2"
RISE_USAGE = "usage: rise-upstream {status|diff [file]|ahead [rev]|pin <rev>}"


@dataclass(frozen=True, slots=True)
class RisePaths:
    vendor: Path
    revfile: Path
    cache: Path


@dataclass(frozen=True, slots=True)
class RiseSimpleCmd:
    kind: Literal["status", "help"]


@dataclass(frozen=True, slots=True)
class RiseArgCmd:
    kind: Literal["diff", "ahead", "pin"]
    arg: str


type RiseCommand = RiseSimpleCmd | RiseArgCmd


def _rise_paths() -> RisePaths:
    has_env = bool(os.environ.get("DOTS_DIR") or os.environ.get("DOTS_REPO"))
    cwd_vendor = Path.cwd() / "config" / "quickshell" / "rise"
    root = dots_dir() if (has_env or not cwd_vendor.is_dir()) else Path.cwd()
    vendor = root / "config" / "quickshell" / "rise"
    return RisePaths(vendor=vendor, revfile=vendor / ".upstream-rev", cache=xdg_cache_home() / "rise-upstream")


def _load_pinned(paths: RisePaths) -> str:
    if not paths.revfile.is_file():
        die(f"no {paths.revfile} — run 'rise-upstream pin <rev-or-tag>' first")
    lines = [ln for ln in paths.revfile.read_text(encoding="utf-8").splitlines() if not ln.startswith("#")]
    return "".join("".join(lines).split())


def _sync_rise_cache(cache: Path) -> None:
    if not cache.is_dir():
        res = run_cmd(["git", "clone", "--quiet", "--filter=blob:none", "--no-checkout", RISE_REPO, str(cache)], check=False)
        if res.code != 0:
            die("clone failed")
    if run_cmd(["git", "-C", str(cache), "fetch", "--quiet", "--tags", "origin"], check=False).code != 0:
        die("fetch failed")


def _resolve_rev(cache: Path, rev: str) -> str | None:
    res = run_cmd(["git", "-C", str(cache), "rev-parse", "--quiet", "--verify", f"{rev}^{{commit}}"], check=False)
    return res.stdout.strip() if res.code == 0 and res.stdout.strip() else None


def _upstream_head(cache: Path) -> str:
    head = _resolve_rev(cache, "origin/HEAD") or _resolve_rev(cache, "origin/main")
    if head is None:
        die("cannot resolve upstream HEAD")
    return head


def _vendored_files(cache: Path, pinned: str) -> list[str]:
    res = run_cmd(["git", "-C", str(cache), "ls-tree", "-r", "--name-only", pinned, "--", RISE_SUBDIR])
    prefix = f"{RISE_SUBDIR}/"
    return [ln.removeprefix(prefix) for ln in res.stdout.splitlines() if ln.strip()]


def _rise_status(paths: RisePaths) -> int:
    pinned = _load_pinned(paths)
    _sync_rise_cache(paths.cache)
    head = _upstream_head(paths.cache)
    pin_info = run_cmd(["git", "-C", str(paths.cache), "log", "-1", "--format=%ad %s", "--date=short", pinned]).stdout.strip()
    head_info = run_cmd(["git", "-C", str(paths.cache), "log", "-1", "--format=%ad %s", "--date=short", head]).stdout.strip()
    print(f"pinned:   {pinned}  ({pin_info})\nupstream: {head}  ({head_info})")
    behind_raw = run_cmd(["git", "-C", str(paths.cache), "rev-list", "--count", f"{pinned}..{head}", "--", RISE_SUBDIR]).stdout.strip()
    behind = int(behind_raw) if behind_raw.isdigit() else 0
    print(f"behind:   {behind} commit(s) touching {RISE_SUBDIR}")
    if behind > 0:
        logs = run_cmd(["git", "-C", str(paths.cache), "log", "--oneline", f"{pinned}..{head}", "--", RISE_SUBDIR]).stdout
        for ln in logs.splitlines():
            print(f"    {ln}")
    print("\nvendored files vs pinned upstream:")
    same = diff = gone = 0
    for rel in _vendored_files(paths.cache, pinned):
        local_f = paths.vendor / rel
        if not local_f.exists():
            print(f"    absent   {rel}")
            gone += 1
            continue
        blob = subprocess.run(["git", "-C", str(paths.cache), "show", f"{pinned}:{RISE_SUBDIR}/{rel}"], capture_output=True, check=False)
        if blob.returncode == 0 and blob.stdout == local_f.read_bytes():
            same += 1
        else:
            print(f"    modified {rel}")
            diff += 1
    print(f"    ({same} identical, {diff} modified, {gone} not vendored)")
    return 0


def _rise_diff(paths: RisePaths, target: str) -> int:
    pinned = _load_pinned(paths)
    _sync_rise_cache(paths.cache)
    for rel in _vendored_files(paths.cache, pinned):
        local_f = paths.vendor / rel
        if (target and rel != target) or not local_f.exists():
            continue
        show = run_cmd(["git", "-C", str(paths.cache), "show", f"{pinned}:{RISE_SUBDIR}/{rel}"], check=False)
        run_cmd(
            ["diff", "-u", "--label", f"upstream/{rel}", "--label", f"rise/{rel}", "-", str(local_f)],
            check=False,
            capture=False,
            spec=CmdSpec(input_text=show.stdout),
        )
    return 0


def _parse_rise(argv: list[str]) -> RiseCommand:
    sub = argv[0] if argv else "status"
    if sub == "status":
        return RiseSimpleCmd("status")
    if sub in ("-h", "--help", "help"):
        return RiseSimpleCmd("help")
    if sub in ("diff", "ahead"):
        kind: Literal["diff", "ahead"] = "diff" if sub == "diff" else "ahead"
        return RiseArgCmd(kind=kind, arg=argv[1] if len(argv) > 1 else "")
    if sub == "pin":
        if len(argv) != 2:
            raise CliError("usage: rise-upstream pin <rev-or-tag>", 1)
        return RiseArgCmd(kind="pin", arg=argv[1])
    raise CliError(RISE_USAGE, 1)


def _rise_arg_cmd(paths: RisePaths, kind: Literal["diff", "ahead", "pin"], arg: str) -> int:
    if kind == "diff":
        return _rise_diff(paths, arg)
    _sync_rise_cache(paths.cache)
    if kind == "ahead":
        pinned = _load_pinned(paths)
        rev = arg or _upstream_head(paths.cache)
        run_cmd(["git", "-C", str(paths.cache), "diff", "--stat", pinned, rev, "--", RISE_SUBDIR], capture=False)
        return 0
    resolved = _resolve_rev(paths.cache, arg)
    if resolved is None:
        die(f"cannot resolve {arg}")
    atomic_write_text(paths.revfile, f"{resolved}\n")
    print(f"rise-upstream: pinned to {resolved} ({arg})")
    return 0


def _dispatch_rise(paths: RisePaths, cmd: RiseCommand) -> int:
    match cmd:
        case RiseSimpleCmd(kind=kind):
            if kind == "status":
                return _rise_status(paths)
            print(RISE_USAGE)
            return 0
        case RiseArgCmd(kind=kind, arg=arg):
            return _rise_arg_cmd(paths, kind, arg)
        case _ as unreachable:
            assert_never(unreachable)


def run_rise_upstream(argv: list[str]) -> int:
    """Entrypoint for rise-upstream (ports scripts/rise-upstream.sh)."""
    try:
        return _dispatch_rise(_rise_paths(), _parse_rise(argv))
    except CliError as err:
        if err.message:
            print(f"rise-upstream: {err.message}", file=sys.stderr)
        return err.code

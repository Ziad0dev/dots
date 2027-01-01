"""Check for cached origin/main updates and ready-to-merge PRs in dots."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

from .common import CmdSpec, JsonValue, dots_dir, parse_json, run_cmd, which

FETCH_TIMEOUT_SEC = 10.0
GH_TIMEOUT_SEC = 10.0
PASSING_CONCLUSIONS = frozenset({"SUCCESS", "SKIPPED", "NEUTRAL"})


def _safe_run(cmd: list[str], cwd: Path, timeout: float) -> str | None:
    spec = CmdSpec(cwd=cwd, env={"GIT_TERMINAL_PROMPT": "0"}, timeout=timeout)
    try:
        res = run_cmd(cmd, check=False, spec=spec)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return res.stdout if res.code == 0 else None


def _commits_behind(repo: Path) -> int:
    _safe_run(["git", "fetch", "--quiet", "origin", "main"], repo, FETCH_TIMEOUT_SEC)
    raw = _safe_run(["git", "rev-list", "--count", "HEAD..origin/main"], repo, 5.0)
    if raw is None:
        return 0
    text = raw.strip()
    return int(text) if text.isdigit() else 0


def _check_passed(entry: JsonValue) -> bool:
    if not isinstance(entry, dict):
        return False
    status = entry.get("status")
    conclusion = entry.get("conclusion")
    if isinstance(status, str) and status != "COMPLETED":
        return False
    return isinstance(conclusion, str) and conclusion in PASSING_CONCLUSIONS


def _pr_ready(entry: JsonValue) -> int | None:
    if not isinstance(entry, dict):
        return None
    number = entry.get("number")
    if not isinstance(number, int) or isinstance(number, bool):
        return None
    checks = entry.get("statusCheckRollup")
    ready = (
        entry.get("isDraft") is not True
        and entry.get("mergeable") == "MERGEABLE"
        and isinstance(checks, list)
        and bool(checks)
        and all(_check_passed(item) for item in checks)
    )
    return number if ready else None


def _parse_json_list(raw: str | None) -> list[JsonValue]:
    if not raw:
        return []
    try:
        parsed = parse_json(raw)
    except json.JSONDecodeError:
        return []
    return parsed if isinstance(parsed, list) else []


def _ready_pr_numbers(repo: Path) -> list[int]:
    if which("gh") is None:
        return []
    cmd = [
        "gh",
        "pr",
        "list",
        "--state",
        "open",
        "--json",
        "number,isDraft,mergeable,statusCheckRollup",
    ]
    parsed = _parse_json_list(_safe_run(cmd, repo, GH_TIMEOUT_SEC))
    nums = [_pr_ready(item) for item in parsed]
    return [num for num in nums if num is not None]


def _format_behind(behind: int) -> str:
    if behind <= 0:
        return ""
    noun = "update" if behind == 1 else "updates"
    return f"{behind} cached {noun} on origin/main"


def _format_prs(ready_prs: list[int]) -> str:
    if not ready_prs:
        return ""
    if len(ready_prs) == 1:
        return f"PR #{ready_prs[0]} ready to merge"
    return f"{len(ready_prs)} PRs ready to merge"


def _format_summary(behind: int, ready_prs: list[int]) -> str:
    parts = [p for p in (_format_behind(behind), _format_prs(ready_prs)) if p]
    if not parts:
        return ""
    suffix = " — click to pull & switch" if behind > 0 else " — click to inspect"
    return " • ".join(parts) + suffix


def shim_update_available(_args: list[str]) -> int:
    """Print a one-line summary and exit 0 when updates or ready PRs exist."""
    repo = dots_dir()
    if not (repo / ".git").exists():
        return 1
    summary = _format_summary(_commits_behind(repo), _ready_pr_numbers(repo))
    if not summary:
        return 1
    print(summary)
    return 0

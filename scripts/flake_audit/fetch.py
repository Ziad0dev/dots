"""Fetch unified diffs for changed flake.lock inputs."""

from __future__ import annotations

import os
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass

from flake_audit.lock import LockedInput

REQUEST_TIMEOUT_S = 20


@dataclass(frozen=True)
class FetchResult:
    """Fetched diff text (if available) or a human-readable reason it wasn't fetched."""

    diff: str | None
    truncated: bool
    note: str


def resolve_github_token() -> str:
    """Return a GitHub token from env or `gh auth token` if available."""
    env_token = os.environ.get("GITHUB_TOKEN", "").strip()
    if env_token:
        return env_token
    try:
        proc = subprocess.run(
            ["gh", "auth", "token"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    return proc.stdout.strip() if proc.returncode == 0 else ""


def _github_compare_url(change: LockedInput) -> str:
    owner = urllib.parse.quote(change.owner, safe="")
    repo = urllib.parse.quote(change.repo, safe="")
    old_rev = urllib.parse.quote(change.old_rev, safe="")
    new_rev = urllib.parse.quote(change.new_rev, safe="")
    return f"https://api.github.com/repos/{owner}/{repo}/compare/{old_rev}...{new_rev}"


def _trim_diff(text: str, max_chars: int) -> tuple[str, bool]:
    if len(text) <= max_chars:
        return (text, False)
    return (text[:max_chars], True)


def fetch_input_diff(
    change: LockedInput,
    *,
    token: str,
    max_chars: int,
) -> FetchResult:
    """Fetch a unified diff for a changed input when supported (GitHub)."""
    if not (change.owner and change.repo and change.old_rev and change.new_rev):
        detail = change.url or change.node_type or "unknown source"
        return FetchResult(diff=None, truncated=False, note=f"non-GitHub or new input ({detail})")
    headers = {
        "Accept": "application/vnd.github.v3.diff",
        "User-Agent": "dots-flake-audit",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(_github_compare_url(change), headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT_S) as resp:
            raw = resp.read(max_chars * 4 + 1).decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError, OSError) as err:
        return FetchResult(diff=None, truncated=False, note=f"compare fetch failed: {err}")
    trimmed, truncated = _trim_diff(raw, max_chars)
    return FetchResult(diff=trimmed, truncated=truncated, note="")

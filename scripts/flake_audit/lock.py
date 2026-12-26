"""Parse and diff root inputs between two flake.lock snapshots."""

from __future__ import annotations

import json
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import cast
from urllib.parse import urlparse

DEFAULT_SKIP: frozenset[str] = frozenset(
    {
        "nixpkgs",
        "chaotic",
        "home-manager",
        "nix-darwin",
        "hyprland",
    }
)


@dataclass(frozen=True)
class LockedInput:
    """A changed root flake input between two flake.lock snapshots."""

    name: str
    node_type: str
    owner: str
    repo: str
    url: str
    old_rev: str
    new_rev: str
    old_hash: str
    new_hash: str


def _as_dict(value: object) -> dict[str, object]:
    if not isinstance(value, dict):
        return {}
    raw = cast(dict[object, object], value)
    return {k: v for k, v in raw.items() if isinstance(k, str)}


def _as_str(value: object) -> str:
    return value if isinstance(value, str) else ""


def _parse_github_from_url(url: str) -> tuple[str, str]:
    parsed = urlparse(url)
    if parsed.netloc != "github.com":
        return ("", "")
    parts = [p for p in parsed.path.strip("/").split("/") if p]
    if len(parts) < 2:
        return ("", "")
    return (parts[0], parts[1].removesuffix(".git"))


def _extract_root_nodes(lock_data: dict[str, object]) -> dict[str, dict[str, object]]:
    nodes = _as_dict(lock_data.get("nodes"))
    root = _as_dict(nodes.get("root"))
    inputs = _as_dict(root.get("inputs"))
    result: dict[str, dict[str, object]] = {}
    for name, target in inputs.items():
        if isinstance(target, str):
            result[name] = _as_dict(_as_dict(nodes.get(target)).get("locked"))
    return result


def _build_change(name: str, old: dict[str, object], new: dict[str, object]) -> LockedInput | None:
    old_rev = _as_str(old.get("rev"))
    new_rev = _as_str(new.get("rev"))
    old_hash = _as_str(old.get("narHash"))
    new_hash = _as_str(new.get("narHash"))
    if old_rev == new_rev and old_hash == new_hash:
        return None
    node_type = _as_str(new.get("type")) or _as_str(old.get("type"))
    url = _as_str(new.get("url")) or _as_str(old.get("url"))
    owner = _as_str(new.get("owner")) or _as_str(old.get("owner"))
    repo = _as_str(new.get("repo")) or _as_str(old.get("repo"))
    if not owner and url:
        owner, repo = _parse_github_from_url(url)
    return LockedInput(
        name=name,
        node_type=node_type,
        owner=owner,
        repo=repo,
        url=url,
        old_rev=old_rev,
        new_rev=new_rev,
        old_hash=old_hash,
        new_hash=new_hash,
    )


def load_lock_from_file(path: Path) -> dict[str, object]:
    """Read and parse a flake.lock JSON file from disk."""
    raw = json.loads(path.read_text(encoding="utf-8"))
    return _as_dict(raw)


def load_lock_from_git(ref: str, repo_root: Path) -> dict[str, object]:
    """Read and parse flake.lock at a given git revision."""
    proc = subprocess.run(
        ["git", "-C", str(repo_root), "show", f"{ref}:flake.lock"],
        capture_output=True,
        text=True,
        check=True,
    )
    raw = json.loads(proc.stdout)
    return _as_dict(raw)


def _should_skip(name: str, *, include_all: bool, only: frozenset[str]) -> bool:
    if only:
        return name not in only
    return not include_all and name in DEFAULT_SKIP


def diff_root_inputs(
    old_lock: dict[str, object],
    new_lock: dict[str, object],
    *,
    include_all: bool = False,
    only: frozenset[str] = frozenset(),
) -> tuple[list[LockedInput], list[str]]:
    """Return changed root inputs to audit and names of skipped inputs."""
    old_nodes = _extract_root_nodes(old_lock)
    new_nodes = _extract_root_nodes(new_lock)
    changes: list[LockedInput] = []
    skipped: list[str] = []
    for name in sorted(set(old_nodes) | set(new_nodes)):
        change = _build_change(name, old_nodes.get(name, {}), new_nodes.get(name, {}))
        if change is None:
            continue
        if _should_skip(name, include_all=include_all, only=only):
            skipped.append(name)
        else:
            changes.append(change)
    return (changes, skipped)

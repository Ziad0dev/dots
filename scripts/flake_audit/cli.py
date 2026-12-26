"""Command-line entrypoint for scoped flake.lock supply-chain auditing."""

from __future__ import annotations

import argparse
import json
import subprocess
from pathlib import Path

from flake_audit.fetch import fetch_input_diff, resolve_github_token
from flake_audit.llm import DEFAULT_AGY_MODEL, ReviewBackend, detect_backend, review_with_llm
from flake_audit.lock import (
    DEFAULT_SKIP,
    LockedInput,
    diff_root_inputs,
    load_lock_from_file,
    load_lock_from_git,
)
from flake_audit.scan import scan_diff, summarize_diff


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Review third-party flake.lock input diffs (heuristic + agy/local LLM)."
    )
    parser.add_argument("--base", default="HEAD", help="Base git ref (default: HEAD)")
    parser.add_argument(
        "--head",
        default="WORKTREE",
        help="Target git ref or WORKTREE for ./flake.lock (default: WORKTREE)",
    )
    parser.add_argument(
        "--include-all",
        action="store_true",
        help=f"Also include large upstream inputs ({', '.join(sorted(DEFAULT_SKIP))})",
    )
    parser.add_argument(
        "--input",
        action="append",
        default=[],
        help="Audit only named root input(s) (repeatable)",
    )
    parser.add_argument("--no-llm", action="store_true", help="Run heuristic scan only")
    parser.add_argument(
        "--backend",
        choices=("auto", "agy", "local"),
        default="auto",
        help="LLM backend: auto (prefers agy, then local), agy, or local (default: auto)",
    )
    parser.add_argument("--api-url", default="", help="OpenAI-compatible local API base URL")
    parser.add_argument(
        "--model",
        default="",
        help=f"Model override (default for agy: {DEFAULT_AGY_MODEL})",
    )
    parser.add_argument(
        "--max-chars",
        type=int,
        default=24_000,
        help="Max diff characters sent per input (default: 24000)",
    )
    return parser


def _load_target(spec: str, repo_root: Path) -> dict[str, object]:
    if spec == "WORKTREE":
        return load_lock_from_file(repo_root / "flake.lock")
    return load_lock_from_git(spec, repo_root)


def _audit_one(
    change: LockedInput,
    *,
    token: str,
    max_chars: int,
    backend: ReviewBackend | None,
) -> int:
    rev_range = f"{change.old_rev[:12] or 'none'} -> {change.new_rev[:12] or 'none'}"
    print(f"\n=== {change.name} ({rev_range}) ===")
    fetched = fetch_input_diff(change, token=token, max_chars=max_chars)
    if fetched.diff is None:
        print(f"  info: {fetched.note}")
        return 0
    stats = summarize_diff(fetched.diff)
    trunc = " [truncated]" if fetched.truncated else ""
    print(f"  diff: {stats.files} file(s), +{stats.added}/-{stats.removed} lines{trunc}")
    findings = scan_diff(fetched.diff)
    for finding in findings:
        print(f"  [!] {finding.category}: {finding.file_path} :: {finding.snippet}")
    if not findings:
        print("  heuristics: clean")
    if backend is not None:
        print(f"  {backend.kind} ({backend.model}):")
        for line in review_with_llm(backend, change, fetched.diff, findings).splitlines():
            print(f"    {line}")
    return len(findings)


def _resolve_llm(args: argparse.Namespace) -> ReviewBackend | None:
    if args.no_llm:
        return None
    backend = detect_backend(args.backend, args.api_url, args.model)
    if backend is None:
        print(
            "note: no LLM backend available (agy not on PATH, no local server on :8080/:11434).\n"
            "      Running heuristic scan only."
        )
    else:
        print(f"LLM backend: {backend.kind} ({backend.model})")
    return backend


def main(argv: list[str] | None = None) -> int:
    """Run the scoped flake.lock diff audit."""
    args = _build_parser().parse_args(argv)
    repo_root = Path.cwd()
    try:
        old_lock = load_lock_from_git(args.base, repo_root)
        new_lock = _load_target(args.head, repo_root)
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError) as err:
        print(f"flake-audit: failed to load flake.lock: {err}")
        return 2
    changes, skipped = diff_root_inputs(
        old_lock,
        new_lock,
        include_all=args.include_all,
        only=frozenset(args.input),
    )
    if skipped:
        print(f"skipped large/unselected inputs: {', '.join(skipped)}")
    if not changes:
        print("no third-party flake inputs changed.")
        return 0
    backend = _resolve_llm(args)
    token = resolve_github_token()
    total_findings = sum(
        _audit_one(c, token=token, max_chars=args.max_chars, backend=backend) for c in changes
    )
    print(f"\nreviewed {len(changes)} input(s), {total_findings} heuristic signal(s).")
    return 0

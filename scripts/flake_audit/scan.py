"""Deterministic heuristic pre-scan for supply-chain red flags in unified diffs."""

from __future__ import annotations

import re
from dataclasses import dataclass

MAX_LINE_LEN = 400
MAX_FINDINGS = 25

PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("pipe-to-shell", re.compile(r"\b(curl|wget)\b[^|\n]*\|\s*(sh|bash|zsh)\b")),
    ("dynamic-exec", re.compile(r"\b(LD_PRELOAD|base64\s+-d|eval\s+[\"'$`])")),
    (
        "privilege-surface",
        re.compile(r"\b(polkit|security\.pam|sops\.secrets|sudo|setuid|chmod\s+[+0-7]*s)\b"),
    ),
    ("new-url", re.compile(r"https?://[^\s\"'<>)]+")),
)


@dataclass(frozen=True)
class Finding:
    """A deterministic supply-chain signal found in an added diff line."""

    category: str
    file_path: str
    snippet: str


@dataclass(frozen=True)
class DiffStats:
    """Summary metrics for a unified diff."""

    files: int
    added: int
    removed: int


def summarize_diff(diff: str) -> DiffStats:
    """Count modified files and added/removed lines in a unified diff."""
    files = 0
    added = 0
    removed = 0
    for line in diff.splitlines():
        if line.startswith("diff --git "):
            files += 1
        elif line.startswith("+") and not line.startswith("+++"):
            added += 1
        elif line.startswith("-") and not line.startswith("---"):
            removed += 1
    return DiffStats(files=files, added=added, removed=removed)


def _match_added_line(file_path: str, content: str) -> list[Finding]:
    hits: list[Finding] = []
    if len(content) > MAX_LINE_LEN:
        hits.append(Finding("long-line", file_path, f"{content[:100]}... ({len(content)} chars)"))
    for category, pattern in PATTERNS:
        if pattern.search(content):
            hits.append(Finding(category, file_path, content.strip()[:120]))
    return hits


def _header_path(line: str) -> str | None:
    if line.startswith("diff --git ") and " b/" in line:
        return line.split(" b/", 1)[1]
    if line.startswith("+++ b/"):
        return line[6:]
    return None


def scan_diff(diff: str) -> list[Finding]:
    """Scan added lines and binary notices in a unified diff for supply-chain signals."""
    findings: list[Finding] = []
    current_file = "<unknown>"
    for line in diff.splitlines():
        if (hdr := _header_path(line)) is not None:
            current_file = hdr
        elif line.startswith("Binary files ") and " differ" in line:
            findings.append(Finding("binary-change", current_file, line[:120]))
        elif line.startswith("+") and not line.startswith("+++"):
            findings.extend(_match_added_line(current_file, line[1:]))
        if len(findings) >= MAX_FINDINGS:
            return findings[:MAX_FINDINGS]
    return findings

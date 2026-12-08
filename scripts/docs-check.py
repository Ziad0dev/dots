#!/usr/bin/env python3
"""Docs must not point at files that are gone.

Every `path` in backticks in docs/*.md and README.md that looks like a file
of this repo (modules/, home/, lib/, ...) must exist, from the repo root or,
for the bar's files, from config/quickshell/rise; a bare `name.nix` or
`name.qml` must be the name of some file in the repo.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)
BAR = REPO / "config/quickshell/rise"
PATH = re.compile(r"`((?:modules|home|hosts|lib|pkgs|scripts|flakes|tests|config|panels|core|ext)/[A-Za-z0-9_./-]+)`")
BARE = re.compile(r"`([A-Za-z0-9_.-]+\.(?:nix|qml))`")
GONE = re.compile(r"\b(removed|deleted)\b", re.IGNORECASE)
ALLOW: dict[str, str] = {"lib/modules.nix": "nixpkgs' own file, named in a stack-trace tip"}


def _check_line(rel_doc: Path, line_no: int, line: str, names: set[str]) -> list[str]:
    hits: list[str] = []
    for m in PATH.finditer(line):
        path = m.group(1).split(":")[0].rstrip(".")
        if path in ALLOW or any(c in path for c in "*<{") or GONE.search(line[m.end() : m.end() + 40]):
            continue
        if not ((REPO / path).exists() or (BAR / path).exists()):
            hits.append(f"{rel_doc}:{line_no}: {path}")
    for m in BARE.finditer(line):
        if m.group(1) not in names and not GONE.search(line[m.end() : m.end() + 40]):
            hits.append(f"{rel_doc}:{line_no}: {m.group(1)}")
    return hits


def main() -> int:
    names = {p.name for p in REPO.rglob("*") if ".git" not in p.parts}
    docs = [*sorted((REPO / "docs").glob("*.md")), REPO / "README.md"]
    missing: list[str] = []
    for doc in docs:
        rel_doc = doc.relative_to(REPO)
        for line_no, line in enumerate(doc.read_text(encoding="utf-8").splitlines(), 1):
            missing.extend(_check_line(rel_doc, line_no, line, names))
    for item in missing:
        print(f"docs-check: no such file: {item}")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())

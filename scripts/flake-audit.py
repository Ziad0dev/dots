#!/usr/bin/env python3
"""Scoped flake.lock supply-chain diff reviewer (heuristic + local LLM)."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from flake_audit.cli import main

if __name__ == "__main__":
    sys.exit(main())

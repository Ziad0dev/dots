#!/usr/bin/env python3
"""Auto-install NixOS on a new machine using disko and dots (bootstrap)."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from dots_install.cli import main

if __name__ == "__main__":
    sys.exit(main())

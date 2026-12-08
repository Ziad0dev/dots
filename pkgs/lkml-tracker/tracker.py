#!/usr/bin/env python3
"""Local dashboard tracking Linux kernel and Nix development."""

from __future__ import annotations

import sys
from pathlib import Path

# python3 -I omits the script directory from sys.path
sys.path.insert(0, str(Path(__file__).resolve().parent))

from tracker_app.cli import main

if __name__ == "__main__":
    main()

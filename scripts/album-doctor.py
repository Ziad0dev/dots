#!/usr/bin/env python3
"""Album gap finder, downloader, and library organizer (bootstrap)."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from album_doctor.cli import main

if __name__ == "__main__":
    sys.exit(main())

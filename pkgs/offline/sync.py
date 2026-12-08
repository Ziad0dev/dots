#!/usr/bin/env python3
"""offline-sync: keep the offline library, planet map, navigation and archive current."""

from __future__ import annotations

import sys
from pathlib import Path

# python3 -I omits the script directory from sys.path
sys.path.insert(0, str(Path(__file__).resolve().parent))

from offline_sync.cli import main

if __name__ == "__main__":
    sys.exit(main(sys.argv))

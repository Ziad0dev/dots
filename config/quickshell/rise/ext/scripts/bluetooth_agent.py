#!/usr/bin/env python3
"""BlueZ pairing agent bootstrap for Quickshell's Bluetooth tab."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from bluetooth_agent_pkg.app import main

if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Hyprland Lua keybinds reader/editor bootstrap."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from keybinds_tool.apply_ops import main

if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""hello-page web server bootstrap."""

from __future__ import annotations

import sys
from pathlib import Path

# python3 -I omits the script directory from sys.path
sys.path.insert(0, str(Path(__file__).resolve().parent))

from hello_page.server import main

if __name__ == "__main__":
    main()

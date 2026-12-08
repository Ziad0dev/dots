#!/usr/bin/env python3
"""The colour scheme matugen would make from each wallpaper, for the picker's swatch cards.

    wallpaper-palettes.py DIR NAME...
"""

from __future__ import annotations

import json
import os
import struct
import subprocess
import sys
import threading
from collections import deque
from pathlib import Path
from typing import BinaryIO

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None

WORKERS = 3
STILL = str(Path(__file__).resolve().parent / "wallpaper-still")
VIDEO: tuple[str, ...] = (".mp4", ".webm", ".mkv", ".mov", ".m4v")
ROLES: tuple[str, ...] = (
    "background", "surface", "surface_container_lowest", "surface_container_low",
    "surface_container", "surface_container_high", "surface_container_highest",
    "on_surface", "on_surface_variant", "outline", "outline_variant",
    "primary", "on_primary", "primary_container", "on_primary_container",
    "secondary", "on_secondary", "secondary_container", "on_secondary_container",
    "tertiary", "on_tertiary", "tertiary_container", "on_tertiary_container",
    "error", "source_color",
)


def _next_jpeg_marker(f: BinaryIO) -> int:
    while True:
        byte = f.read(1)
        if not byte:
            return 0
        if byte != b"\xff":
            continue
        marker = f.read(1)
        while marker == b"\xff":
            marker = f.read(1)
        return marker[0] if marker else 0


def jpeg_size(f: BinaryIO) -> tuple[int, int]:
    f.seek(2)
    while (m := _next_jpeg_marker(f)) not in (0, 0xD9, 0xDA):
        if m == 0x01 or 0xD0 <= m <= 0xD7:
            continue
        length = int(struct.unpack(">H", f.read(2))[0])
        if length < 2:
            return 0, 0
        if 0xC0 <= m <= 0xCF and m not in (0xC4, 0xC8, 0xCC):
            f.read(1)
            h, w = struct.unpack(">HH", f.read(4))
            return int(w), int(h)
        f.seek(length - 2, 1)
    return 0, 0


def _webp_size(head: bytes) -> tuple[int, int]:
    kind = head[12:16]
    if kind == b"VP8 ":
        w, h = struct.unpack("<HH", head[26:30])
        return int(w) & 0x3FFF, int(h) & 0x3FFF
    if kind == b"VP8L":
        bits = int.from_bytes(head[21:25], "little")
        return (bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1
    if kind == b"VP8X":
        return int.from_bytes(head[24:27], "little") + 1, int.from_bytes(head[27:30], "little") + 1
    return 0, 0


def _header_size(head: bytes, f: BinaryIO) -> tuple[int, int]:
    if head[:8] == b"\x89PNG\r\n\x1a\n":
        w, h = struct.unpack(">II", head[16:24])
        return int(w), int(h)
    if head[:6] in (b"GIF87a", b"GIF89a"):
        w, h = struct.unpack("<HH", head[6:10])
        return int(w), int(h)
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return _webp_size(head)
    return jpeg_size(f) if head[:2] == b"\xff\xd8" else (0, 0)


def image_size(path: str) -> tuple[int, int]:
    """(width, height) from the file's header, or (0, 0)."""
    try:
        with open(path, "rb") as f:
            return _header_size(f.read(30), f)
    except (OSError, struct.error):
        return 0, 0


def still(path: str) -> str | None:
    """A video's grabbed frame (cached by wallpaper-still), or None."""
    try:
        out = subprocess.run([STILL, path], capture_output=True, text=True, timeout=120, check=False)
        frame = out.stdout.strip()
        return frame if out.returncode == 0 and frame else None
    except (OSError, subprocess.SubprocessError):
        return None


def _role_hex(entry: JsonValue) -> str:
    if not isinstance(entry, dict):
        return ""
    slot = entry.get("default") or entry.get("dark")
    color = slot.get("color") if isinstance(slot, dict) else None
    return color if isinstance(color, str) else ""


def scheme(path: str) -> dict[str, str] | None:
    try:
        out = subprocess.run(
            ["matugen", "image", "--source-color-index", "0", "--mode", "dark", "--dry-run", "-j", "hex", "-q", "--", path],
            capture_output=True, text=True, timeout=90, check=False,
        )
        loaded: JsonValue = json.loads(out.stdout)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    colors = loaded.get("colors") if isinstance(loaded, dict) else None
    if not isinstance(colors, dict):
        return None
    result = {r: hx for r in ROLES if r in colors and (hx := _role_hex(colors[r]))}
    return result or None


def _safe_stat(folder: str, folder_real: str, name: str) -> tuple[str, os.stat_result] | None:
    if not name or name.startswith("/") or "\\" in name or "\0" in name or ".." in name.split("/"):
        return None
    path = os.path.join(folder, name)
    try:
        if os.path.commonpath([folder_real, os.path.realpath(path)]) != folder_real:
            return None
        return path, os.stat(path)
    except (OSError, ValueError):
        return None


def _build_record(name: str, path: str, st: os.stat_result) -> dict[str, JsonValue]:
    record: dict[str, JsonValue] = {"n": name, "m": int(st.st_mtime), "s": st.st_size}
    image: str | None = still(path) if name.lower().endswith(VIDEO) else path
    if name.lower().endswith(VIDEO) and image:
        record["f"] = image
    w, h = image_size(image) if image else (0, 0)
    record["w"], record["h"] = w, h
    colors = scheme(image) if image else None
    if colors:
        record["c"] = dict[str, JsonValue](colors)
    else:
        record["e"] = 1
    return record


def _listen_priorities(queue: deque[str], lock: threading.Lock) -> None:
    for line in sys.stdin:
        names = [n for n in line.rstrip("\n").split("\t") if n]
        with lock:
            for name in reversed(names):
                if name in queue:
                    queue.remove(name)
                    queue.appendleft(name)


def _worker_loop(
    folder: str,
    folder_real: str,
    queue: deque[str],
    lock: threading.Lock,
    out_lock: threading.Lock,
) -> None:
    while True:
        with lock:
            if not queue:
                return
            name = queue.popleft()
        if (info := _safe_stat(folder, folder_real, name)) is None:
            continue
        record = _build_record(name, info[0], info[1])
        with out_lock:
            print(json.dumps(record, separators=(",", ":")), flush=True)


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit("usage: wallpaper-palettes.py DIR NAME...")
    folder = sys.argv[1]
    folder_real = os.path.realpath(folder)
    queue: deque[str] = deque(dict.fromkeys(sys.argv[2:]))
    lock, out_lock = threading.Lock(), threading.Lock()
    threading.Thread(target=_listen_priorities, args=(queue, lock), daemon=True).start()
    workers = [
        threading.Thread(target=_worker_loop, args=(folder, folder_real, queue, lock, out_lock))
        for _ in range(WORKERS)
    ]
    for t in workers:
        t.start()
    for t in workers:
        t.join()


if __name__ == "__main__":
    main()

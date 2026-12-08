"""Static file serving with path containment and HTTP Range support."""

from __future__ import annotations

import mimetypes
import os
import re
from http.server import BaseHTTPRequestHandler

from hello_page.config import STATIC_REAL

RANGE_RE = re.compile(r"bytes=(\d*)-(\d*)")
CTYPE_RE = re.compile(r"[\w.+/-]+(; charset=utf-8)?")


def guess_content_type(path: str) -> str:
    ctype = mimetypes.guess_type(path)[0] or "application/octet-stream"
    if ctype.startswith("text/") or ctype.endswith("json") or "javascript" in ctype:
        ctype += "; charset=utf-8"
    ctype = ctype.replace("\r", "").replace("\n", "")
    return ctype if CTYPE_RE.fullmatch(ctype) else "application/octet-stream"


def parse_byte_range(rng: str, size: int) -> tuple[int, int, bool] | None:
    """Return (start, end, partial), or None if the requested range is unsatisfiable (416)."""
    match = RANGE_RE.fullmatch(rng.strip()) if rng else None
    if not match:
        return 0, size - 1, False
    first, last = match.group(1), match.group(2)
    start, end = 0, size - 1
    if first:
        start = int(first)
        end = int(last) if last else size - 1
    elif last:
        start = max(0, size - int(last))
    if start >= size or start > end:
        return None
    return start, min(end, size - 1), True


def _stream_file(handler: BaseHTTPRequestHandler, path: str, start: int, length: int) -> None:
    with open(path, "rb") as fh:
        fh.seek(start)
        remaining = length
        while remaining > 0:
            chunk = fh.read(min(65536, remaining))
            if not chunk:
                break
            handler.wfile.write(chunk)
            remaining -= len(chunk)


def serve_static_file(handler: BaseHTTPRequestHandler, path: str, cache: bool = True) -> None:
    # Enforce STATIC_REAL + os.sep boundary after realpath for path-injection safety.
    real = os.path.realpath(path)
    if not real.startswith(STATIC_REAL + os.sep) or not os.path.isfile(real):
        handler.send_error(404)
        return
    size = os.path.getsize(real)
    parsed = parse_byte_range(handler.headers.get("Range", ""), size)
    if parsed is None:
        handler.send_response(416)
        handler.send_header("Content-Range", f"bytes */{size}")
        handler.end_headers()
        return
    start, end, partial = parsed
    length = end - start + 1
    handler.send_response(206 if partial else 200)
    handler.send_header("Content-Type", guess_content_type(real))
    handler.send_header("Content-Length", str(length))
    handler.send_header("Accept-Ranges", "bytes")
    if partial:
        handler.send_header("Content-Range", f"bytes {start}-{end}/{size}")
    handler.send_header("Cache-Control", "public, max-age=60" if cache else "no-store")
    handler.send_header("X-Robots-Tag", "noindex, nofollow")
    handler.end_headers()
    if handler.command != "HEAD":
        _stream_file(handler, real, start, length)

"""HTTP server and request handler for lkml-tracker."""

from __future__ import annotations

import contextlib
import json
import sys
import urllib.parse
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from tracker_app.http_client import FETCH_ERRORS, TTL
from tracker_app.sources import Sources

STATIC = Path(__file__).resolve().parent.parent / "static"


class TrackerHandler(BaseHTTPRequestHandler):
    timeout = 30
    sources: Sources

    def send(self, code: int, body: bytes, ctype: str) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _handle_api(self, name: str, query: str) -> None:
        refresh = "refresh" in urllib.parse.parse_qs(query)
        try:
            data, fetched = self.sources.load(name, refresh)
            body: dict[str, object] = {
                "data": data,
                "fetched": datetime.fromtimestamp(fetched, UTC).isoformat(),
            }
            code = 200
        except FETCH_ERRORS as err:
            body = {"error": f"{type(err).__name__}: {err}"}
            code = 502
        self.send(code, json.dumps(body).encode(), "application/json")

    def do_GET(self) -> None:
        url = urllib.parse.urlparse(self.path)
        if url.path in ("/", "/index.html"):
            self.send(200, (STATIC / "index.html").read_bytes(), "text/html; charset=utf-8")
            return
        name = url.path.removeprefix("/api/")
        if not url.path.startswith("/api/") or name not in TTL:
            self.send(404, b"not found", "text/plain")
            return
        self._handle_api(name, url.query)

    def log_message(self, format: str, *args: object) -> None:
        print(f"{self.address_string()} {format % args}", file=sys.stderr)


def make_handler(sources: Sources) -> type[BaseHTTPRequestHandler]:
    class BoundHandler(TrackerHandler):
        pass

    BoundHandler.sources = sources
    return BoundHandler


def serve(host: str, port: int, sources: Sources) -> None:
    server = ThreadingHTTPServer((host, port), make_handler(sources))
    server.daemon_threads = True
    print(f"serving on http://{host}:{port}", file=sys.stderr)
    with contextlib.suppress(KeyboardInterrupt):
        server.serve_forever()

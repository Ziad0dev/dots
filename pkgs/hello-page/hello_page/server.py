"""Bounded threading HTTP server and CLI entrypoint for hello-page."""

from __future__ import annotations

import errno
import os
import socket
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from hello_page.auth import admin_auth_enabled
from hello_page.config import as_int, as_str, get_cfg
from hello_page.db import init_db
from hello_page.handler import Handler


class BoundedThreadingHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(
        self,
        server_address: tuple[str, int],
        handler_class: type[BaseHTTPRequestHandler],
        max_workers: int = 32,
    ) -> None:
        self._sem = threading.BoundedSemaphore(max_workers)
        super().__init__(server_address, handler_class)

    def process_request_thread(
        self, request: socket.socket | tuple[bytes, socket.socket], client_address: tuple[str, int]
    ) -> None:
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._sem.release()

    def process_request(
        self, request: socket.socket | tuple[bytes, socket.socket], client_address: tuple[str, int]
    ) -> None:
        self._sem.acquire()
        try:
            super().process_request(request, client_address)
        except BaseException:
            self._sem.release()
            raise


def main() -> None:
    cfg = get_cfg()
    init_db()
    port = int(os.environ.get("PORT", as_int(cfg.get("port"), 8080)))
    host = os.environ.get("HOST", as_str(cfg.get("host"), "127.0.0.1"))
    if not admin_auth_enabled():
        sys.stderr.write("!! admin_password is still the default, change it in config.json\n")
    try:
        server = BoundedThreadingHTTPServer((host, port), Handler)
    except OSError as err:
        if err.errno != errno.EADDRINUSE:
            raise
        sys.stderr.write(
            f"port {port} is taken.\n"
            f"  see what has it:  ss -lptn 'sport = :{port}'\n"
            f"  or use another:   env PORT={port + 1} python3 app.py\n"
        )
        raise SystemExit(1) from None
    sys.stderr.write(f"listening on http://{host}:{port}  admin at /{as_str(cfg.get('admin_path'))}\n")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        sys.stderr.write("\nstopped\n")
    finally:
        server.server_close()

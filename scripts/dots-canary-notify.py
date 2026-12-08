#!/usr/bin/env python3
"""User-session desktop notifier for dots-canary (modules/canary.nix).

Connects to /run/dots-canary/alerts and displays urgent desktop notifications.
"""

from __future__ import annotations

import contextlib
import html
import json
import os
import socket
import subprocess
import sys
import time

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None

SOCK = os.environ.get("DOTS_CANARY_SOCKET", "/run/dots-canary/alerts")


def notify(title: str, detail: str) -> None:
    with contextlib.suppress(OSError, subprocess.SubprocessError):
        subprocess.run(
            [
                "notify-send", "-u", "critical", "-a", "Canary",
                "-i", "dialog-warning", "--", title, detail,
            ],
            check=False,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )


def _handle_line(line: bytes) -> None:
    try:
        loaded: JsonValue = json.loads(line.decode("utf-8", errors="replace"))
    except json.JSONDecodeError:
        return
    if not isinstance(loaded, dict):
        return
    raw_title = loaded.get("title", "Canary Triggered")
    raw_detail = loaded.get("detail", "")
    # detail carries bytes an attacker sent to a decoy port; escape markup.
    title = html.escape(str(raw_title)[:120])
    detail = html.escape(str(raw_detail)[:400])
    notify(title, detail)


def _read_loop(sock: socket.socket) -> None:
    buf = bytearray()
    while True:
        chunk = sock.recv(4096)
        if not chunk:
            return
        buf.extend(chunk)
        while (nl := buf.find(b"\n")) != -1:
            _handle_line(bytes(buf[:nl]))
            del buf[: nl + 1]
        if len(buf) > 16384:
            buf.clear()


def main() -> int:
    backoff = 1.0
    told = False
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(SOCK)
                backoff = 1.0
                _read_loop(s)
        except PermissionError:
            if not told:
                print(
                    "dots-canary-notify: waiting for dots-canary group (log out and back in)",
                    file=sys.stderr,
                    flush=True,
                )
                told = True
        except (FileNotFoundError, ConnectionRefusedError):
            pass
        except OSError as exc:
            print(f"dots-canary-notify: {exc}", file=sys.stderr, flush=True)
        time.sleep(backoff)
        backoff = min(backoff * 2, 30.0)


if __name__ == "__main__":
    sys.exit(main())

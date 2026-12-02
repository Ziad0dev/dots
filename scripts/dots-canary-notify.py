#!/usr/bin/env python3
"""User-session desktop notifier for dots-canary (modules/canary.nix).
Connects to /run/dots-canary/alerts and displays urgent desktop notifications.
"""

import html
import json
import os
import socket
import subprocess
import sys
import time

SOCK = os.environ.get("DOTS_CANARY_SOCKET", "/run/dots-canary/alerts")


def notify(title: str, detail: str) -> None:
    try:
        subprocess.run(
            [
                "notify-send",
                "-u",
                "critical",
                "-a",
                "Canary",
                "-i",
                "dialog-warning",
                "--",
                title,
                detail,
            ],
            check=False,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except (OSError, subprocess.SubprocessError):
        pass


def main() -> int:
    backoff = 1.0
    told = False
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(SOCK)
                backoff = 1.0
                buf = b""
                while True:
                    chunk = s.recv(4096)
                    if not chunk:
                        break
                    buf += chunk
                    while b"\n" in buf:
                        line, buf = buf.split(b"\n", 1)
                        try:
                            ev = json.loads(line.decode("utf-8", errors="replace"))
                        except json.JSONDecodeError:
                            continue
                        # detail carries bytes an attacker sent to a decoy port;
                        # notification daemons render body markup, so escape it.
                        title = html.escape(str(ev.get("title", "Canary Triggered"))[:120])
                        detail = html.escape(str(ev.get("detail", ""))[:400])
                        notify(title, detail)
                    if len(buf) > 16384:
                        buf = b""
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

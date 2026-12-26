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
PERSIST_BIN = os.environ.get("DOTS_CANARY_PERSIST_BIN", "")
PERSIST_INTERVAL_S = 600.0

_seen_findings: dict[str, tuple[int, int, str]] = {}
_last_persist_scan = 0.0


def _run_persist_helper() -> list[dict[str, JsonValue]]:
    if not PERSIST_BIN:
        return []
    try:
        proc = subprocess.run(
            [PERSIST_BIN, "--json"],
            check=False,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=15,
        )
        loaded: JsonValue = json.loads(proc.stdout.decode("utf-8", errors="replace"))
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError) as exc:
        print(f"dots-canary-notify: persistence check failed: {exc}", file=sys.stderr, flush=True)
        return []
    raw = loaded.get("findings") if isinstance(loaded, dict) else None
    return [item for item in raw if isinstance(item, dict)] if isinstance(raw, list) else []


def _finding_sig(item: dict[str, JsonValue]) -> tuple[int, int, str]:
    ino = item.get("ino")
    mtime_ns = item.get("mtime_ns")
    return (
        ino if isinstance(ino, int) else 0,
        mtime_ns if isinstance(mtime_ns, int) else 0,
        str(item.get("target", "")),
    )


def check_persistence() -> None:
    global _last_persist_scan
    _last_persist_scan = time.monotonic()
    current: dict[str, tuple[int, int, str]] = {}
    for item in _run_persist_helper():
        path = str(item.get("path", ""))
        kind = str(item.get("kind", "unknown"))
        detail = str(item.get("detail", ""))
        sig = _finding_sig(item)
        current[path] = sig
        if _seen_findings.get(path) != sig:
            print(f"PERSISTENCE ALERT [{kind}] {path}: {detail}", file=sys.stderr, flush=True)
            notify("Unauthorized Persistence Detected", html.escape(f"{path} ({detail})"[:400]))
    for gone in set(_seen_findings) - set(current):
        _seen_findings.pop(gone, None)
    _seen_findings.update(current)


def _maybe_check_persistence() -> None:
    if time.monotonic() - _last_persist_scan >= PERSIST_INTERVAL_S:
        check_persistence()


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
    if loaded.get("kind") == "persist_check":
        check_persistence()
        return
    raw_title = loaded.get("title", "Canary Triggered")
    raw_detail = loaded.get("detail", "")
    # detail carries bytes an attacker sent to a decoy port; escape markup.
    title = html.escape(str(raw_title)[:120])
    detail = html.escape(str(raw_detail)[:400])
    notify(title, detail)


def _drain_buffer(buf: bytearray) -> None:
    while (nl := buf.find(b"\n")) != -1:
        _handle_line(bytes(buf[:nl]))
        del buf[: nl + 1]
    if len(buf) > 16384:
        buf.clear()


def _read_loop(sock: socket.socket) -> None:
    sock.settimeout(60.0)
    buf = bytearray()
    while True:
        try:
            chunk = sock.recv(4096)
        except TimeoutError:
            _maybe_check_persistence()
            continue
        if not chunk:
            return
        buf.extend(chunk)
        _drain_buffer(buf)


def main() -> int:
    backoff = 1.0
    told = False
    check_persistence()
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
        _maybe_check_persistence()
        time.sleep(backoff)
        backoff = min(backoff * 2, 30.0)


if __name__ == "__main__":
    sys.exit(main())

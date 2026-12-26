#!/usr/bin/env python3
"""Canary tripwire daemon (modules/canary.nix):
1. Listens on decoy LAN TCP ports and alerts on any connection.
2. Tails kernel audit events (`_TRANSPORT=audit`) tagged with `dots_canary`.
3. Broadcasts alert JSON lines to local listeners on /run/dots-canary/alerts
   and optionally POSTs to a configured webhook URL file.
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import os
import re
import signal
import socket
import stat
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import cast

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None

SOCK = os.environ.get("DOTS_CANARY_SOCKET", "/run/dots-canary/alerts")
PORTS_ENV = os.environ.get("DOTS_CANARY_PORTS", "2222,8888,3389")
AUDIT_KEY = os.environ.get("DOTS_CANARY_AUDIT_KEY", "dots_canary")
PERSIST_AUDIT_KEY = os.environ.get("DOTS_CANARY_PERSIST_KEY", "dots_canary_persist")
PERSIST_BIN = os.environ.get("DOTS_CANARY_PERSIST_BIN", "")
WEBHOOK_FILE = os.environ.get("DOTS_CANARY_WEBHOOK_FILE", "")
MAX_CLIENTS = 8
MAX_READ_BYTES = 512
ALERT_COOLDOWN_S = 5.0
PERSIST_DEBOUNCE_S = 2.0
AUDIT_FIELD_RE = re.compile(r'(\b\w+)=("([^"]*)"|(\S+))')
AUDIT_ID_RE = re.compile(r"audit\(([^)]+)\)")

BANNERS: dict[int, bytes] = {
    22: b"SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13\r\n",
    2222: b"SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13\r\n",
    8888: (
        b"HTTP/1.1 401 Unauthorized\r\n"
        b'WWW-Authenticate: Basic realm="Admin Console"\r\n'
        b"Content-Length: 0\r\n"
        b"Connection: close\r\n\r\n"
    ),
    3389: b"",
}

clients: set[asyncio.StreamWriter] = set()
last_alert: dict[str, float] = {}
_persist_task: asyncio.Task[None] | None = None


def _parse_persist_findings(stdout: bytes) -> list[dict[str, JsonValue]]:
    try:
        data: JsonValue = json.loads(stdout.decode("utf-8", errors="replace"))
    except json.JSONDecodeError:
        return []
    raw = data.get("findings") if isinstance(data, dict) else None
    return [item for item in raw if isinstance(item, dict)] if isinstance(raw, list) else []


async def _check_system_persistence() -> None:
    if not PERSIST_BIN:
        return
    try:
        proc = await asyncio.create_subprocess_exec(
            PERSIST_BIN, "--system-only", "--json",
            stdin=asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.DEVNULL,
        )
        stdout, _ = await asyncio.wait_for(proc.communicate(), timeout=10.0)
    except (OSError, TimeoutError) as exc:
        print(f"dots-canary: system persist check failed: {exc}", file=sys.stderr, flush=True)
        return
    for item in _parse_persist_findings(stdout):
        path = str(item.get("path", "(unknown)"))
        detail = str(item.get("detail", "unexpected system persistence entry"))
        await emit_alert("persistence", f"syspersist:{path}", "System Persistence Tampering", f"{path}: {detail}")


async def _debounced_persist_check() -> None:
    await asyncio.sleep(PERSIST_DEBOUNCE_S)
    event = {"ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "kind": "persist_check", "title": "Persistence Directory Modified", "detail": "Kernel audit observed a write to a watched persistence path"}
    _broadcast_line((json.dumps(event) + "\n").encode("utf-8"))
    await _check_system_persistence()


def schedule_persist_check() -> None:
    global _persist_task
    if _persist_task is not None and not _persist_task.done():
        _persist_task.cancel()
    _persist_task = asyncio.create_task(_debounced_persist_check())


def parse_ports(raw: str) -> list[int]:
    out: list[int] = []
    for part in raw.split(","):
        cleaned = part.strip()
        if cleaned:
            p = int(cleaned)
            if 1 <= p <= 65535:
                out.append(p)
    return out


def read_webhook_url() -> str:
    if not WEBHOOK_FILE:
        return ""
    try:
        url = Path(WEBHOOK_FILE).read_text(encoding="utf-8").strip()
    except OSError:
        return ""
    return url if url.startswith(("https://", "http://")) else ""


def post_webhook(url: str, title: str, body: str) -> None:
    try:
        if "discord.com/api/webhooks/" in url or "discordapp.com/api/webhooks/" in url:
            payload = json.dumps({"content": f"**{title}**\n{body}"}).encode("utf-8")
            headers = {"Content-Type": "application/json", "User-Agent": "dots-canary/1"}
        else:
            payload = body.encode("utf-8")
            headers = {
                "Title": title,
                "Priority": "urgent",
                "Tags": "rotating_light",
                "User-Agent": "dots-canary/1",
            }
        req = urllib.request.Request(url, data=payload, headers=headers, method="POST")
        with urllib.request.urlopen(req, timeout=10):
            pass
    except (urllib.error.URLError, OSError) as exc:
        print(f"dots-canary: webhook failed: {exc}", file=sys.stderr, flush=True)


def _broadcast_line(line: bytes) -> None:
    for w in list(clients):
        if w.is_closing() or w.transport.get_write_buffer_size() > 4096:
            clients.discard(w)
            w.close()
            continue
        try:
            w.write(line)
        except (ConnectionError, OSError):
            clients.discard(w)
            w.close()


async def emit_alert(kind: str, dedupe_key: str, title: str, detail: str) -> None:
    now = time.monotonic()
    if now - last_alert.get(dedupe_key, 0.0) < ALERT_COOLDOWN_S:
        return
    last_alert[dedupe_key] = now
    if len(last_alert) > 256:
        cutoff = now - ALERT_COOLDOWN_S * 4
        for k in [k for k, ts in last_alert.items() if ts < cutoff]:
            last_alert.pop(k, None)
    event = {
        "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "kind": kind,
        "title": title,
        "detail": detail,
    }
    print(f"CANARY [{kind}] {title}: {detail}", flush=True)
    _broadcast_line((json.dumps(event) + "\n").encode("utf-8"))
    if url := read_webhook_url():
        await asyncio.to_thread(post_webhook, url, title, detail)


async def _read_honeypot_sample(
    port: int, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
) -> bytes:
    sample = b""
    try:
        if banner := BANNERS.get(port, b""):
            writer.write(banner)
            await asyncio.wait_for(writer.drain(), timeout=2.0)
        with contextlib.suppress(TimeoutError):
            sample = await asyncio.wait_for(reader.read(MAX_READ_BYTES), timeout=3.0)
    except (ConnectionError, OSError):
        pass
    finally:
        writer.close()
        with contextlib.suppress(ConnectionError, OSError):
            await writer.wait_closed()
    return sample


async def handle_honeypot(
    port: int, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
) -> None:
    peer: object = writer.get_extra_info("peername")
    peer_ip = "unknown"
    if isinstance(peer, tuple):
        peer_tuple = cast(tuple[object, ...], peer)
        if peer_tuple:
            peer_ip = str(peer_tuple[0])
    sample = await _read_honeypot_sample(port, reader, writer)
    cleaned = "".join(chr(b) if 32 <= b < 127 else "." for b in sample[:120]).strip() if sample else ""
    preview = f" payload={cleaned!r}" if cleaned else ""
    await emit_alert(
        "network",
        f"net:{peer_ip}:{port}",
        f"LAN Canary Port {port}",
        f"Connection from {peer_ip} to decoy port {port}{preview}",
    )


async def handle_alert_client(
    reader: asyncio.StreamReader, writer: asyncio.StreamWriter
) -> None:
    if len(clients) >= MAX_CLIENTS:
        writer.close()
        return
    clients.add(writer)
    try:
        await reader.read(1)
    finally:
        clients.discard(writer)
        writer.close()


def parse_audit_message(msg: str) -> dict[str, str]:
    return {m.group(1): (m.group(3) if m.group(3) is not None else m.group(4)) for m in AUDIT_FIELD_RE.finditer(msg)}


async def _process_audit_line(raw: bytes, pending: dict[str, dict[str, str]]) -> None:
    try:
        entry: JsonValue = json.loads(raw.decode("utf-8", errors="replace"))
    except json.JSONDecodeError:
        return
    msg = str(entry.get("MESSAGE", "")) if isinstance(entry, dict) else ""
    if not msg:
        return
    fields = parse_audit_message(msg)
    ev_match = AUDIT_ID_RE.search(msg)
    ev_id = ev_match.group(1) if ev_match else ""
    if fields.get("key") == AUDIT_KEY:
        rec = pending.setdefault(ev_id, {})
        rec.update(fields)
        rec["__matched"] = "1"
    elif fields.get("key") == PERSIST_AUDIT_KEY:
        schedule_persist_check()
        return
    elif ev_id and ev_id in pending and "name" in fields:
        pending[ev_id]["name"] = fields["name"]
    await _flush_matched_audit(ev_id, pending)


async def _flush_matched_audit(ev_id: str, pending: dict[str, dict[str, str]]) -> None:
    if ev_id and ev_id in pending and pending[ev_id].get("__matched") == "1" and "name" in pending[ev_id]:
        rec = pending.pop(ev_id)
        exe = rec.get("exe", rec.get("comm", "unknown"))
        pid, uid, path = rec.get("pid", "?"), rec.get("uid", "?"), rec.get("name", "(decoy file)")
        await emit_alert(
            "file",
            f"file:{exe}:{path}",
            "OS Canary File Accessed",
            f"{exe} (pid={pid}, uid={uid}) touched {path}",
        )
    if len(pending) > 128:
        pending.clear()


async def _run_audit_once(pending: dict[str, dict[str, str]]) -> None:
    proc = await asyncio.create_subprocess_exec(
        "journalctl", "-f", "-n", "0", "-o", "json", "_TRANSPORT=audit",
        stdin=asyncio.subprocess.DEVNULL,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL,
    )
    try:
        if proc.stdout is not None:
            async for raw in proc.stdout:
                await _process_audit_line(raw, pending)
    finally:
        if proc.returncode is None:
            proc.terminate()
        await proc.wait()


async def watch_audit() -> None:
    """Tail kernel audit records from journald for our audit key."""
    pending: dict[str, dict[str, str]] = {}
    while True:
        try:
            await _run_audit_once(pending)
        except OSError as exc:
            print(f"dots-canary: audit watcher error: {exc}", file=sys.stderr, flush=True)
        await asyncio.sleep(3.0)


async def _start_servers() -> list[asyncio.Server]:
    with contextlib.suppress(FileNotFoundError):
        if stat.S_ISSOCK(os.lstat(SOCK).st_mode):
            os.unlink(SOCK)
    old_umask = os.umask(0o117)
    try:
        alert_srv = await asyncio.start_unix_server(handle_alert_client, path=SOCK)
    finally:
        os.umask(old_umask)
    servers: list[asyncio.Server] = [alert_srv]
    for port in parse_ports(PORTS_ENV):
        try:
            srv = await asyncio.start_server(
                lambda r, w, p=port: handle_honeypot(p, r, w),
                host="0.0.0.0",
                port=port,
                family=socket.AF_INET,
            )
            servers.append(srv)
            print(f"dots-canary: listening on LAN decoy port {port}/tcp", flush=True)
        except OSError as exc:
            print(f"dots-canary: failed to bind port {port}: {exc}", file=sys.stderr, flush=True)
    return servers


async def main() -> int:
    servers = await _start_servers()
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop.set)
    audit_task = asyncio.create_task(watch_audit())
    try:
        await stop.wait()
    finally:
        audit_task.cancel()
        for srv in servers:
            srv.close()
        for w in list(clients):
            w.close()
        await asyncio.gather(audit_task, return_exceptions=True)
        for srv in servers:
            await srv.wait_closed()
        with contextlib.suppress(FileNotFoundError):
            os.unlink(SOCK)
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))

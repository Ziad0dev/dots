#!/usr/bin/env python3
"""Canary tripwire daemon (modules/canary.nix):
1. Listens on decoy LAN TCP ports (fake SSH / HTTP / RDP banners) and alerts on
   any connection with peer IP, port, and first bytes sent.
2. Tails kernel audit events (`_TRANSPORT=audit`) tagged with `dots_canary` and
   alerts with the exact PID, UID, executable, and path that touched a decoy.
3. Broadcasts alert JSON lines to connected local listeners on
   /run/dots-canary/alerts (for desktop notifications) and optionally POSTs to
   a configured webhook URL file (e.g. ntfy or Discord).
"""

import asyncio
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

SOCK = os.environ.get("DOTS_CANARY_SOCKET", "/run/dots-canary/alerts")
PORTS_ENV = os.environ.get("DOTS_CANARY_PORTS", "2222,8888,3389")
AUDIT_KEY = os.environ.get("DOTS_CANARY_AUDIT_KEY", "dots_canary")
WEBHOOK_FILE = os.environ.get("DOTS_CANARY_WEBHOOK_FILE", "")
MAX_CLIENTS = 8
MAX_READ_BYTES = 512
ALERT_COOLDOWN_S = 5.0

BANNERS = {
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


def parse_ports(raw: str) -> list[int]:
    out = []
    for part in raw.split(","):
        part = part.strip()
        if not part:
            continue
        p = int(part)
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
    if url.startswith(("https://", "http://")):
        return url
    return ""


def post_webhook(url: str, title: str, body: str) -> None:
    try:
        if "discord.com/api/webhooks/" in url or "discordapp.com/api/webhooks/" in url:
            payload = json.dumps({"content": f"**{title}**\n{body}"}).encode("utf-8")
            req = urllib.request.Request(
                url,
                data=payload,
                headers={"Content-Type": "application/json", "User-Agent": "dots-canary/1"},
                method="POST",
            )
        else:
            # Generic / ntfy-compatible plain text POST
            req = urllib.request.Request(
                url,
                data=body.encode("utf-8"),
                headers={
                    "Title": title,
                    "Priority": "urgent",
                    "Tags": "rotating_light",
                    "User-Agent": "dots-canary/1",
                },
                method="POST",
            )
        with urllib.request.urlopen(req, timeout=10):
            pass
    except (urllib.error.URLError, OSError) as exc:
        print(f"dots-canary: webhook failed: {exc}", file=sys.stderr, flush=True)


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

    line = (json.dumps(event) + "\n").encode("utf-8")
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

    url = read_webhook_url()
    if url:
        await asyncio.to_thread(post_webhook, url, title, detail)


async def handle_honeypot(
    port: int, reader: asyncio.StreamReader, writer: asyncio.StreamWriter
) -> None:
    peer = writer.get_extra_info("peername")
    peer_ip = peer[0] if isinstance(peer, tuple) and peer else "unknown"
    sample = b""
    try:
        banner = BANNERS.get(port, b"")
        if banner:
            writer.write(banner)
            await asyncio.wait_for(writer.drain(), timeout=2.0)
        try:
            sample = await asyncio.wait_for(reader.read(MAX_READ_BYTES), timeout=3.0)
        except (TimeoutError, asyncio.TimeoutError):
            sample = b""
    except (ConnectionError, OSError):
        pass
    finally:
        writer.close()
        try:
            await writer.wait_closed()
        except (ConnectionError, OSError):
            pass

    preview = ""
    if sample:
        cleaned = "".join(chr(b) if 32 <= b < 127 else "." for b in sample[:120]).strip()
        if cleaned:
            preview = f" payload={cleaned!r}"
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
        # Clients never send data; disconnect if they speak or hang up.
        await reader.read(1)
    finally:
        clients.discard(writer)
        writer.close()


AUDIT_FIELD_RE = re.compile(r'(\b\w+)=("([^"]*)"|(\S+))')


def parse_audit_message(msg: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    for m in AUDIT_FIELD_RE.finditer(msg):
        fields[m.group(1)] = m.group(3) if m.group(3) is not None else m.group(4)
    return fields


async def watch_audit() -> None:
    """Tail kernel audit records from journald for our audit key."""
    # Group SYSCALL + PATH records sharing the same audit event id briefly.
    pending: dict[str, dict[str, str]] = {}
    while True:
        proc = None
        try:
            proc = await asyncio.create_subprocess_exec(
                "journalctl",
                "-f",
                "-n",
                "0",
                "-o",
                "json",
                "_TRANSPORT=audit",
                stdin=asyncio.subprocess.DEVNULL,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            assert proc.stdout is not None
            async for raw in proc.stdout:
                try:
                    entry = json.loads(raw.decode("utf-8", errors="replace"))
                except json.JSONDecodeError:
                    continue
                msg = str(entry.get("MESSAGE", ""))
                if not msg:
                    continue
                fields = parse_audit_message(msg)
                # Extract audit event id from "audit(ts:serial):"
                ev_match = re.search(r"audit\(([^)]+)\)", msg)
                ev_id = ev_match.group(1) if ev_match else ""

                if fields.get("key") == AUDIT_KEY:
                    rec = pending.setdefault(ev_id, {})
                    rec.update(fields)
                    rec["__matched"] = "1"
                elif ev_id and ev_id in pending and "name" in fields:
                    pending[ev_id]["name"] = fields["name"]

                if ev_id and ev_id in pending and pending[ev_id].get("__matched") == "1":
                    rec = pending[ev_id]
                    if "name" in rec:
                        exe = rec.get("exe", rec.get("comm", "unknown"))
                        pid = rec.get("pid", "?")
                        uid = rec.get("uid", "?")
                        path = rec.get("name", "(decoy file)")
                        await emit_alert(
                            "file",
                            f"file:{exe}:{path}",
                            "OS Canary File Accessed",
                            f"{exe} (pid={pid}, uid={uid}) touched {path}",
                        )
                        pending.pop(ev_id, None)

                if len(pending) > 128:
                    pending.clear()
        except OSError as exc:
            print(f"dots-canary: audit watcher error: {exc}", file=sys.stderr, flush=True)
        finally:
            if proc is not None:
                if proc.returncode is None:
                    proc.terminate()
                await proc.wait()
        await asyncio.sleep(3.0)


async def main() -> int:
    try:
        if stat.S_ISSOCK(os.lstat(SOCK).st_mode):
            os.unlink(SOCK)
    except FileNotFoundError:
        pass

    old_umask = os.umask(0o117)
    try:
        alert_srv = await asyncio.start_unix_server(handle_alert_client, path=SOCK)
    finally:
        os.umask(old_umask)

    servers = [alert_srv]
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
        try:
            os.unlink(SOCK)
        except FileNotFoundError:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))

#!/usr/bin/env python3
"""Key sounds relay (modules/keysounds.nix): reads the keyboards and tells
the user's player that *a* key went down, nothing more.

Runs as a sandboxed system service (a dynamic user with read access to input
devices only). For each key press it sends one byte, b"k", to every client of
/run/dots-keysounds/tick (a stream socket only the dots-keysounds group can
open). It never sends, logs or keeps which key it was: the player only needs
to know when to click. Key repeats (held keys) and releases send nothing.

Keyboards are found by having letter keys, and looked for again every few
seconds, so a keyboard plugged in later is picked up.
"""
import asyncio
import os
import stat
import sys

import evdev
from evdev import ecodes

SOCK = os.environ.get("DOTS_KEYSOUNDS_SOCKET", "/run/dots-keysounds/tick")
RESCAN_S = 5
MAX_CLIENTS = 4

clients: set[asyncio.StreamWriter] = set()
watched: dict[str, asyncio.Task] = {}


def is_keyboard(dev: evdev.InputDevice) -> bool:
    keys = dev.capabilities().get(ecodes.EV_KEY, [])
    return ecodes.KEY_A in keys and ecodes.KEY_Z in keys and ecodes.KEY_SPACE in keys


def tick() -> None:
    for w in list(clients):
        if w.is_closing() or w.transport.get_write_buffer_size() > 256:
            clients.discard(w)
            w.close()
            continue
        try:
            w.write(b"k")
        except (ConnectionError, OSError):
            clients.discard(w)
            w.close()


async def watch(path: str) -> None:
    dev = None
    try:
        dev = evdev.InputDevice(path)
        async for ev in dev.async_read_loop():
            # value 1: down; 2 is auto-repeat, 0 release
            if ev.type == ecodes.EV_KEY and ev.value == 1:
                tick()
    except (OSError, asyncio.CancelledError):
        pass
    finally:
        if dev is not None:
            dev.close()
        watched.pop(path, None)


async def rescan() -> None:
    while True:
        for path in evdev.list_devices():
            if path in watched:
                continue
            dev = None
            try:
                dev = evdev.InputDevice(path)
                kb = is_keyboard(dev)
            except OSError:
                continue
            finally:
                if dev is not None:
                    dev.close()
            if kb:
                watched[path] = asyncio.create_task(watch(path))
        await asyncio.sleep(RESCAN_S)


async def on_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    if len(clients) >= MAX_CLIENTS:
        writer.close()
        return
    clients.add(writer)
    try:
        # clients never speak; disconnect immediately if one sends data or hangs up
        await reader.read(1)
    finally:
        clients.discard(writer)
        writer.close()


async def main() -> int:
    try:
        if stat.S_ISSOCK(os.lstat(SOCK).st_mode):
            os.unlink(SOCK)
    except FileNotFoundError:
        pass
    # group read/write, so the dots-keysounds group can connect
    old = os.umask(0o117)
    try:
        server = await asyncio.start_unix_server(on_client, path=SOCK)
    finally:
        os.umask(old)
    async with server:
        await asyncio.gather(server.serve_forever(), rescan())
    return 0


if __name__ == "__main__":
    try:
        sys.exit(asyncio.run(main()))
    except KeyboardInterrupt:
        sys.exit(0)

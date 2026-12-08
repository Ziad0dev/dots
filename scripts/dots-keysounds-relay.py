#!/usr/bin/env python3
"""Key sounds relay (modules/keysounds.nix): reads keyboards and ticks clients.

Runs as a sandboxed system service with read access to input devices only.
Sends one byte, b"k", per key-down event to /run/dots-keysounds/tick.
"""

from __future__ import annotations

import asyncio
import contextlib
import importlib
import os
import stat
import sys
from collections.abc import AsyncIterator
from typing import Protocol, cast

SOCK = os.environ.get("DOTS_KEYSOUNDS_SOCKET", "/run/dots-keysounds/tick")
RESCAN_S = 5
MAX_CLIENTS = 4


class _InputEvent(Protocol):
    type: int
    value: int


class _InputDevice(Protocol):
    def capabilities(self) -> dict[int, list[int]]: ...
    def async_read_loop(self) -> AsyncIterator[_InputEvent]: ...
    def close(self) -> None: ...


class _Ecodes(Protocol):
    EV_KEY: int
    KEY_A: int
    KEY_Z: int
    KEY_SPACE: int


class _EvdevMod(Protocol):
    ecodes: _Ecodes
    def list_devices(self) -> list[str]: ...
    def InputDevice(self, path: str) -> _InputDevice: ...


evdev = cast(_EvdevMod, importlib.import_module("evdev"))
ecodes = evdev.ecodes

clients: set[asyncio.StreamWriter] = set()
watched: dict[str, asyncio.Task[None]] = {}


def is_keyboard(dev: _InputDevice) -> bool:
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
    dev: _InputDevice | None = None
    try:
        dev = evdev.InputDevice(path)
        async for ev in dev.async_read_loop():
            if ev.type == ecodes.EV_KEY and ev.value == 1:
                tick()
    except (OSError, asyncio.CancelledError):
        pass
    finally:
        if dev is not None:
            dev.close()
        watched.pop(path, None)


def _probe_keyboard(path: str) -> bool:
    dev: _InputDevice | None = None
    try:
        dev = evdev.InputDevice(path)
        return is_keyboard(dev)
    except OSError:
        return False
    finally:
        if dev is not None:
            dev.close()


async def rescan() -> None:
    while True:
        for path in evdev.list_devices():
            if path not in watched and _probe_keyboard(path):
                watched[path] = asyncio.create_task(watch(path))
        await asyncio.sleep(RESCAN_S)


async def on_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    if len(clients) >= MAX_CLIENTS:
        writer.close()
        return
    clients.add(writer)
    try:
        await reader.read(1)
    finally:
        clients.discard(writer)
        writer.close()


async def main() -> int:
    with contextlib.suppress(FileNotFoundError):
        if stat.S_ISSOCK(os.lstat(SOCK).st_mode):
            os.unlink(SOCK)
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

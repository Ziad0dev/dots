"""Lets other programs open a search in the running Nicotine+.

`slsk-search QUERY` (home/soulseek/scripts.nix) drops a file holding the query
into $XDG_RUNTIME_DIR/slsk-search; this plugin picks it up within a second and
opens it as a global search tab.
"""

from __future__ import annotations

import contextlib
import importlib
import os
import time
from collections.abc import Callable
from pathlib import Path
from typing import Protocol, cast


class _Events(Protocol):
    def schedule(self, *, delay: int, callback: Callable[[], None], repeat: bool) -> int: ...
    def cancel_scheduled(self, timer: int) -> None: ...


class _UserStatus(Protocol):
    OFFLINE: int


class _Users(Protocol):
    login_status: int


class _Search(Protocol):
    def do_search(self, query: str, *, mode: str) -> None: ...


class _Core(Protocol):
    users: _Users
    search: _Search


class _BasePlugin:
    core: _Core

    def __init__(self, *args: object, **kwargs: object) -> None: ...
    def log(self, msg: str, *args: object) -> None: ...


_events = cast(_Events, importlib.import_module("pynicotine.events").events)
_user_status = cast(_UserStatus, importlib.import_module("pynicotine.slskmessages").UserStatus)
_runtime_base = cast(type[_BasePlugin], importlib.import_module("pynicotine.pluginsystem").BasePlugin)


class Plugin(_runtime_base):
    def __init__(self, *args: object, **kwargs: object) -> None:
        super().__init__(*args, **kwargs)
        runtime = os.environ.get("XDG_RUNTIME_DIR")
        self.queue: Path | None = (Path(runtime) / "slsk-search") if runtime else None
        self.timer: int | None = None

    def loaded_notification(self) -> None:
        if self.queue is not None:
            self.timer = _events.schedule(delay=1, callback=self.poll, repeat=True)

    def disable(self) -> None:
        if self.timer is not None:
            _events.cancel_scheduled(self.timer)
            self.timer = None

    def _consume_file(self, path: Path) -> str:
        try:
            stale = time.time() - path.stat().st_mtime > 600
            query = path.read_text(encoding="utf-8", errors="replace").strip()
            return "" if stale else query
        except OSError:
            return ""
        finally:
            with contextlib.suppress(OSError):
                path.unlink()

    def poll(self) -> None:
        if self.queue is None or self.core.users.login_status == _user_status.OFFLINE:
            return
        try:
            names = sorted(n for n in os.listdir(self.queue) if not n.startswith("."))
        except OSError:
            return
        for name in names:
            if query := self._consume_file(self.queue / name):
                self.log("Searching for: %s", query)
                self.core.search.do_search(query, mode="global")

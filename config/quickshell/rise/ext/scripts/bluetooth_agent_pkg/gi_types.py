"""Typed runtime wrappers for PyGObject Gio/GLib without Any or type ignores."""

from __future__ import annotations

import importlib
import sys
from collections.abc import Callable
from dataclasses import dataclass
from typing import Protocol, cast


class GLibError(Exception):
    """Runtime protocol for GLib.Error exceptions."""

    message: str

    def matches(self, domain: int, code: int) -> bool:
        """Check whether this error matches a GLib error domain and code."""
        raise NotImplementedError


class GLibVariant(Protocol):
    """Subset of GLib.Variant used by the Bluetooth agent."""

    def unpack(self) -> object:
        """Unpack the variant into native Python objects."""
        ...


class GLibVariantCtor(Protocol):
    """Constructor protocol for GLib.Variant."""

    def __call__(self, format_string: str, value: object) -> GLibVariant:
        """Create a GLib.Variant from a format string and value."""
        ...


class GLibIOCondition(Protocol):
    """Bitflag enum for GLib.IOCondition."""

    IN: int
    HUP: int
    ERR: int


class GLibMainLoop(Protocol):
    """Subset of GLib.MainLoop used by the agent."""

    def run(self) -> None:
        """Run the GLib main loop."""
        ...

    def quit(self) -> None:
        """Exit the GLib main loop."""
        ...


class GLibModule(Protocol):
    """Subset of gi.repository.GLib used by the agent."""

    Error: type[GLibError]
    Variant: GLibVariantCtor
    IOCondition: GLibIOCondition
    PRIORITY_DEFAULT: int
    SOURCE_REMOVE: bool
    SOURCE_CONTINUE: bool

    def MainLoop(self) -> GLibMainLoop:
        """Create a new GLib.MainLoop."""
        ...

    def io_add_watch(
        self,
        channel: int,
        priority: int,
        condition: int,
        func: Callable[[int, int], bool],
    ) -> int:
        """Watch an IO file descriptor."""
        ...

    def timeout_add_seconds(
        self,
        interval: int,
        func: Callable[..., bool],
        *data: object,
    ) -> int:
        """Schedule a timeout callback in seconds."""
        ...


class DBusInvocation(Protocol):
    """Subset of Gio.DBusMethodInvocation."""

    def return_value(self, parameters: GLibVariant | None) -> None:
        """Return a D-Bus method result."""
        ...

    def return_dbus_error(self, error_name: str, error_message: str) -> None:
        """Return a D-Bus method error."""
        ...


class DBusNodeInfo(Protocol):
    """Subset of Gio.DBusNodeInfo."""

    interfaces: list[object]


class DBusNodeInfoClass(Protocol):
    """Class methods on Gio.DBusNodeInfo."""

    def new_for_xml(self, xml_data: str) -> DBusNodeInfo:
        """Parse D-Bus introspection XML."""
        ...


class DBusErrorClass(Protocol):
    """Class methods on Gio.DBusError."""

    def get_remote_error(self, error: GLibError) -> str | None:
        """Extract the remote D-Bus error name."""
        ...


class IOErrorEnum(Protocol):
    """Subset of Gio.IOErrorEnum."""

    TIMED_OUT: int


class BusTypeEnum(Protocol):
    """Subset of Gio.BusType."""

    SYSTEM: int


class DBusCallFlagsEnum(Protocol):
    """Subset of Gio.DBusCallFlags."""

    NONE: int


class DBusSignalFlagsEnum(Protocol):
    """Subset of Gio.DBusSignalFlags."""

    NONE: int


class BusNameWatcherFlagsEnum(Protocol):
    """Subset of Gio.BusNameWatcherFlags."""

    NONE: int


class DBusConnection(Protocol):
    """Subset of Gio.DBusConnection used by the agent."""

    def register_object(self, *args: object) -> int:
        """Register a D-Bus object on this connection."""
        ...

    def signal_subscribe(self, *args: object) -> int:
        """Subscribe to a D-Bus signal."""
        ...

    def call(self, *args: object) -> None:
        """Invoke a remote D-Bus method asynchronously."""
        ...

    def call_finish(self, result: object) -> GLibVariant:
        """Finish an asynchronous D-Bus method call."""
        ...


class GioModule(Protocol):
    """Subset of gi.repository.Gio used by the agent."""

    DBusNodeInfo: DBusNodeInfoClass
    DBusError: DBusErrorClass
    IOErrorEnum: IOErrorEnum
    BusType: BusTypeEnum
    DBusCallFlags: DBusCallFlagsEnum
    DBusSignalFlags: DBusSignalFlagsEnum
    BusNameWatcherFlags: BusNameWatcherFlagsEnum

    def io_error_quark(self) -> int:
        """Return the Gio IOError quark."""
        ...

    def bus_get_sync(self, bus_type: int, cancellable: object) -> DBusConnection:
        """Synchronously connect to a D-Bus bus."""
        ...

    def bus_watch_name_on_connection(self, *args: object) -> int:
        """Watch a D-Bus name on an existing connection."""
        ...


class GiModule(Protocol):
    """Subset of top-level gi module."""

    def require_version(self, namespace: str, version: str) -> None:
        """Pin a GI typelib version before importing."""
        ...


class GiRepository(Protocol):
    """Subset of gi.repository module."""

    Gio: GioModule
    GLib: GLibModule


@dataclass(frozen=True, slots=True)
class GiRuntime:
    """Loaded Gio and GLib modules."""

    gio: GioModule
    glib: GLibModule


def load_gi() -> GiRuntime:
    """Import PyGObject Gio/GLib or exit with code 2 (no restart)."""
    try:
        gi_mod = cast(GiModule, importlib.import_module("gi"))
        gi_mod.require_version("Gio", "2.0")
        repo = cast(GiRepository, importlib.import_module("gi.repository"))
        return GiRuntime(gio=repo.Gio, glib=repo.GLib)
    except (ImportError, ValueError) as err:
        print(f"needs PyGObject (python-gobject): {err}", file=sys.stderr)
        sys.exit(2)  # services/Bluetooth.qml doesn't restart on 2

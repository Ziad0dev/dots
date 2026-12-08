"""BlueZ Agent1 D-Bus service and prompt lifecycle."""

from __future__ import annotations

import os
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass
from typing import cast

from bluetooth_agent_pkg.commands import (
    CallTarget,
    DoneCallback,
    Failure,
    PendingAsk,
    as_int,
    process_command_line,
)
from bluetooth_agent_pkg.gi_types import (
    DBusConnection,
    DBusInvocation,
    GiRuntime,
    GLibVariant,
)
from bluetooth_agent_pkg.protocol import (
    AGENT_MANAGER,
    AGENT_PATH,
    AGENT_XML,
    BLUEZ,
    CANCELED,
    DEVICE,
    PROPERTIES,
    REJECTED,
    SHOW_TIMEOUT,
    JsonScalar,
    emit,
    log,
    split_error,
)

type RegisterFn = Callable[..., int]


@dataclass(frozen=True, slots=True)
class GraceEntry:
    """Temporary allow/deny decision for a device's service authorizations."""

    allow: bool
    until: float


def _as_tuple(raw: object) -> tuple[object, ...]:
    return cast(tuple[object, ...], raw) if isinstance(raw, tuple) else ()


def _as_str(value: object) -> str:
    return value if isinstance(value, str) else str(value)


class Agent:
    """Registers org.bluez.Agent1 and bridges pairing prompts over JSON stdio."""

    def __init__(self, gi: GiRuntime, bus: DBusConnection, quit_fn: Callable[[], None]) -> None:
        self.gi = gi
        self.bus = bus
        self.quit = quit_fn
        self.owner: str | None = None
        self.next_id = 1
        self.asking: dict[int, PendingAsk] = {}
        self.showing: dict[str, int] = {}
        self.grace: dict[str, object] = {}
        self.quiet: set[str] = set()
        self.buffer = b""
        self._register_handlers()

    def _register_handlers(self) -> None:
        gio, glib = self.gi.gio, self.gi.glib
        info = gio.DBusNodeInfo.new_for_xml(AGENT_XML)
        # GLib 2.84 deprecated register_object for this variant.
        register = cast(
            RegisterFn,
            getattr(self.bus, "register_object_with_closures2", self.bus.register_object),
        )
        register(AGENT_PATH, info.interfaces[0], self._on_call_cb, None, None)
        self.bus.signal_subscribe(
            None,
            PROPERTIES,
            "PropertiesChanged",
            None,
            DEVICE,
            gio.DBusSignalFlags.NONE,
            self._on_properties_cb,
        )
        gio.bus_watch_name_on_connection(
            self.bus,
            BLUEZ,
            gio.BusNameWatcherFlags.NONE,
            self.on_bluez_up,
            self.on_bluez_down,
        )
        glib.io_add_watch(
            sys.stdin.fileno(),
            glib.PRIORITY_DEFAULT,
            glib.IOCondition.IN | glib.IOCondition.HUP | glib.IOCondition.ERR,
            self.on_stdin,
        )

    def call(
        self,
        target: CallTarget,
        args: GLibVariant | None = None,
        timeout: int = 10,
        done: DoneCallback | None = None,
    ) -> None:
        """Call bluetoothd; done(None) on success, done((name, message)) on failure."""
        gio, glib = self.gi.gio, self.gi.glib

        def finish(bus: DBusConnection, result: object) -> None:
            try:
                bus.call_finish(result)
            except glib.Error as err:
                failure: Failure = split_error(gio, err)
            else:
                failure = None
            if done:
                done(failure)
            elif failure:
                log(f"{target.method} {target.path}: {failure[0]}: {failure[1]}")

        self.bus.call(
            BLUEZ,
            target.path,
            target.interface,
            target.method,
            args,
            None,
            gio.DBusCallFlags.NONE,
            timeout * 1000,
            None,
            finish,
        )

    def on_bluez_up(self, _bus: object, _name: str, owner: str) -> None:
        """Register agent when bluetoothd appears on the system bus."""
        self.owner = owner
        glib = self.gi.glib

        def defaulted(failure: Failure) -> None:
            # Not the default still answers for our own Pair calls.
            if failure:
                log(f"RequestDefaultAgent: {failure[0]}: {failure[1]}")
            emit("ready")

        def registered(failure: Failure) -> None:
            if failure and failure[0] != "org.bluez.Error.AlreadyExists":
                log(f"RegisterAgent: {failure[0]}: {failure[1]}")
                return
            self.call(
                CallTarget("/org/bluez", AGENT_MANAGER, "RequestDefaultAgent"),
                glib.Variant("(o)", (AGENT_PATH,)),
                done=defaulted,
            )

        self.call(
            CallTarget("/org/bluez", AGENT_MANAGER, "RegisterAgent"),
            glib.Variant("(os)", (AGENT_PATH, "KeyboardDisplay")),
            done=registered,
        )

    def on_bluez_down(self, _bus: object, _name: str) -> None:
        """Clear pending prompts when bluetoothd disappears."""
        if self.owner is None:
            return  # it wasn't running when we started
        self.owner = None
        self.drop_asking()
        for device in list(self.showing):
            self.unshow(device)
        emit("down")

    def _on_properties_cb(self, *raw: object) -> None:
        sender = _as_str(raw[1])
        path = _as_str(raw[2])
        params = cast(GLibVariant, raw[5])
        if sender != self.owner or path not in self.showing:
            return
        unpacked = _as_tuple(params.unpack())
        changed: dict[object, object] = (
            cast(dict[object, object], unpacked[1])
            if len(unpacked) > 1 and isinstance(unpacked[1], dict)
            else {}
        )
        if changed.get("Paired") is True or changed.get("Connected") is False:
            self.unshow(path)

    def _on_call_cb(self, *raw: object) -> None:
        sender = _as_str(raw[1])
        method = _as_str(raw[4])
        params = cast(GLibVariant, raw[5])
        invocation = cast(DBusInvocation, raw[6])
        if sender != self.owner:
            invocation.return_dbus_error(REJECTED, "Only bluetoothd may ask")
            return
        self._dispatch_agent_method(method, _as_tuple(params.unpack()), invocation)

    def _dispatch_agent_method(
        self,
        method: str,
        args: tuple[object, ...],
        invocation: DBusInvocation,
    ) -> None:
        handlers: dict[str, Callable[[tuple[object, ...], DBusInvocation], None]] = {
            "Release": self._handle_cancel_call,
            "Cancel": self._handle_cancel_call,
            "RequestPinCode": lambda a, inv: self.ask(inv, "pin", _as_str(a[0])),
            "RequestPasskey": lambda a, inv: self.ask(inv, "passkey", _as_str(a[0])),
            "RequestConfirmation": lambda a, inv: self.ask(
                inv, "confirm", _as_str(a[0]), passkey=f"{as_int(a[1]):06d}"
            ),
            "RequestAuthorization": lambda a, inv: self.ask(inv, "authorize", _as_str(a[0])),
            "AuthorizeService": self._handle_authorize_service,
            "DisplayPinCode": self._handle_display_pin,
            "DisplayPasskey": self._handle_display_passkey,
        }
        handler = handlers.get(method)
        if handler is not None:
            handler(args, invocation)

    def _handle_cancel_call(self, _args: tuple[object, ...], invocation: DBusInvocation) -> None:
        self.drop_asking()
        invocation.return_value(None)

    def _handle_authorize_service(
        self, args: tuple[object, ...], invocation: DBusInvocation
    ) -> None:
        device, uuid = _as_str(args[0]), _as_str(args[1])
        allow = self.graced(device)
        if allow is None:
            self.ask(invocation, "service", device, uuid=uuid)
        elif allow:
            invocation.return_value(None)
        else:
            invocation.return_dbus_error(REJECTED, "Refused")

    def _handle_display_pin(self, args: tuple[object, ...], invocation: DBusInvocation) -> None:
        self.show(_as_str(args[0]), "show-pin", pincode=_as_str(args[1]))
        invocation.return_value(None)

    def _handle_display_passkey(self, args: tuple[object, ...], invocation: DBusInvocation) -> None:
        self.show(
            _as_str(args[0]),
            "show-passkey",
            passkey=f"{as_int(args[1]):06d}",
            entered=as_int(args[2]),
        )
        invocation.return_value(None)

    def ask(self, invocation: DBusInvocation, kind: str, device: str, **extra: JsonScalar) -> None:
        """Record an interactive prompt and emit a request event."""
        rid = self.new_id()
        self.asking[rid] = PendingAsk(invocation=invocation, kind=kind, device=device)
        emit("request", id=rid, kind=kind, device=device, **extra)

    def show(self, device: str, kind: str, **extra: JsonScalar) -> None:
        """Emit or update a display-only code prompt with timeout."""
        rid = self.showing.get(device)
        if rid is None:
            rid = self.showing[device] = self.new_id()
            self.gi.glib.timeout_add_seconds(SHOW_TIMEOUT, self.show_expired, device, rid)
        emit("request", id=rid, kind=kind, device=device, **extra)

    def show_expired(self, device: str, rid: int) -> bool:
        """Dismiss an uncancelled show-* prompt when its timeout elapses."""
        if self.showing.get(device) == rid:
            self.unshow(device)
        return self.gi.glib.SOURCE_REMOVE

    def unshow(self, device: str) -> None:
        """Dismiss a show-* prompt if present."""
        rid = self.showing.pop(device, None)
        if rid is not None:
            emit("cancel", id=rid)

    def drop_asking(self) -> None:
        """Cancel all outstanding interactive prompts."""
        for rid, pending in list(self.asking.items()):
            pending.invocation.return_dbus_error(CANCELED, "Canceled")
            emit("cancel", id=rid)
        self.asking.clear()

    def new_id(self) -> int:
        """Return the next monotonic request id."""
        rid = self.next_id
        self.next_id += 1
        return rid

    def set_grace(self, device: str, allow: bool, seconds: int) -> None:
        """Set a temporary service-authorization grace period for a device."""
        self.grace[device] = GraceEntry(allow=allow, until=time.monotonic() + seconds)

    def graced(self, device: str) -> bool | None:
        """Return active grace decision for a device, or None if expired."""
        entry = self.grace.get(device)
        if not isinstance(entry, GraceEntry) or time.monotonic() >= entry.until:
            return None
        return entry.allow

    def on_stdin(self, fd: int, condition: int) -> bool:
        """Read newline-delimited JSON commands from stdin."""
        glib = self.gi.glib
        data = os.read(fd, 65536) if condition & glib.IOCondition.IN else b""
        if not data:
            self.quit()
            return glib.SOURCE_REMOVE
        self.buffer += data
        while b"\n" in self.buffer:
            line, self.buffer = self.buffer.split(b"\n", 1)
            if line.strip():
                process_command_line(self, line)
        return glib.SOURCE_CONTINUE

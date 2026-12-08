"""Command parsing, reply handling, and pair/connect operations for Agent."""

from __future__ import annotations

import json
from collections.abc import Callable
from dataclasses import dataclass
from typing import Protocol, cast

from bluetooth_agent_pkg.gi_types import DBusInvocation, GiRuntime, GLibVariant
from bluetooth_agent_pkg.protocol import (
    CONNECT_TIMEOUT,
    DEVICE,
    GRACE_ALLOW,
    GRACE_CONNECT,
    GRACE_DENY,
    NOTHING_TO_CONNECT,
    PAIR_TIMEOUT,
    PROPERTIES,
    REJECTED,
    describe,
    emit,
    log,
)

type Failure = tuple[str, str] | None
type DoneCallback = Callable[[Failure], None]


@dataclass(frozen=True, slots=True)
class PendingAsk:
    """An active D-Bus Agent1 method awaiting user reply."""

    invocation: DBusInvocation
    kind: str
    device: str


@dataclass(frozen=True, slots=True)
class CallTarget:
    """Target path, interface, and method for a BlueZ D-Bus call."""

    path: str
    interface: str
    method: str


@dataclass(frozen=True, slots=True)
class ReplyCommand:
    """Parsed reply command from stdin."""

    rid: int
    accept: bool
    value: object
    always: bool


class AgentActions(Protocol):
    """Subset of Agent state/methods used by command handlers."""

    gi: GiRuntime
    asking: dict[int, PendingAsk]
    showing: dict[str, int]
    grace: dict[str, object]
    quiet: set[str]

    def call(
        self,
        target: CallTarget,
        args: GLibVariant | None = None,
        timeout: int = 10,
        done: DoneCallback | None = None,
    ) -> None: ...

    def unshow(self, device: str) -> None: ...

    def set_grace(self, device: str, allow: bool, seconds: int) -> None: ...


def as_int(value: object) -> int:
    """Convert an int or string value to int (rejecting bool)."""
    return value if isinstance(value, int) and not isinstance(value, bool) else int(str(value))


def trust_device(agent: AgentActions, device: str) -> None:
    """Mark a BlueZ device as Trusted."""
    glib = agent.gi.glib
    agent.call(
        CallTarget(device, PROPERTIES, "Set"),
        glib.Variant("(ssv)", (DEVICE, "Trusted", glib.Variant("b", True))),
    )


def cancel_pairing(agent: AgentActions, device: str) -> None:
    """Cancel an in-progress pairing on a BlueZ device."""
    agent.quiet.add(device)
    agent.call(CallTarget(device, DEVICE, "CancelPairing"), done=lambda _failure: None)


def connect_device(agent: AgentActions, device: str, after_pair: bool = False) -> None:
    """Connect to a BlueZ device and emit result."""
    agent.set_grace(device, True, CONNECT_TIMEOUT + GRACE_CONNECT)

    def connected(failure: Failure) -> None:
        agent.set_grace(device, True, GRACE_CONNECT)
        error = describe(*failure) if failure else ""
        if failure and failure[0] == "org.bluez.Error.AlreadyConnected":
            error = ""
        # A phone, say, pairs fine but offers nothing to connect to.
        if after_pair and error == NOTHING_TO_CONNECT:
            error = ""
        emit("result", op="connect", device=device, ok=not error, error=error)

    agent.call(CallTarget(device, DEVICE, "Connect"), timeout=CONNECT_TIMEOUT, done=connected)


def pair_device(agent: AgentActions, device: str) -> None:
    """Pair, trust, and connect to a BlueZ device."""
    agent.quiet.discard(device)
    agent.set_grace(device, True, PAIR_TIMEOUT + GRACE_CONNECT)

    def paired(failure: Failure) -> None:
        agent.unshow(device)
        if failure and failure[0] != "org.bluez.Error.AlreadyExists":
            agent.grace.pop(device, None)
            error = "" if device in agent.quiet else describe(*failure)
            agent.quiet.discard(device)
            emit("result", op="pair", device=device, ok=False, error=error)
            return
        emit("result", op="pair", device=device, ok=True, error="")
        trust_device(agent, device)
        connect_device(agent, device, after_pair=True)

    agent.call(CallTarget(device, DEVICE, "Pair"), timeout=PAIR_TIMEOUT, done=paired)


def _accept_pin(agent: AgentActions, entry: PendingAsk, value: object) -> None:
    pin = str(value or "")
    if 1 <= len(pin) <= 16:
        entry.invocation.return_value(agent.gi.glib.Variant("(s)", (pin,)))
    else:
        entry.invocation.return_dbus_error(REJECTED, "PIN must be 1-16 characters")


def _accept_passkey(agent: AgentActions, entry: PendingAsk, value: object) -> None:
    key = str(value or "")
    if key.isdigit() and int(key) <= 999999:
        entry.invocation.return_value(agent.gi.glib.Variant("(u)", (int(key),)))
    else:
        entry.invocation.return_dbus_error(REJECTED, "Passkey must be 0-999999")


def _reject_reply(agent: AgentActions, entry: PendingAsk) -> None:
    if entry.kind == "service":
        agent.set_grace(entry.device, False, GRACE_DENY)
    else:
        agent.quiet.add(entry.device)
    entry.invocation.return_dbus_error(REJECTED, "Refused by the user")


def _accept_reply(agent: AgentActions, entry: PendingAsk, cmd: ReplyCommand) -> None:
    if entry.kind == "pin":
        _accept_pin(agent, entry, cmd.value)
        return
    if entry.kind == "passkey":
        _accept_passkey(agent, entry, cmd.value)
        return
    if entry.kind == "service":
        agent.set_grace(entry.device, True, GRACE_ALLOW)
        if cmd.always:
            trust_device(agent, entry.device)
    entry.invocation.return_value(None)


def handle_reply(agent: AgentActions, cmd: ReplyCommand) -> None:
    """Apply a user reply from stdin to a showing or asking request."""
    shown = next((d for d, i in agent.showing.items() if i == cmd.rid), None)
    if shown is not None:
        agent.unshow(shown)
        if not cmd.accept:
            cancel_pairing(agent, shown)
        return
    entry = agent.asking.pop(cmd.rid, None)
    if entry is None:
        return  # bluetoothd already gave up on it
    if not cmd.accept:
        _reject_reply(agent, entry)
        return
    _accept_reply(agent, entry, cmd)


def _dispatch_command(agent: AgentActions, msg: dict[str, object]) -> None:
    cmd = msg["cmd"]
    if cmd == "reply":
        handle_reply(
            agent,
            ReplyCommand(
                rid=as_int(msg["id"]),
                accept=bool(msg.get("accept")),
                value=msg.get("value"),
                always=bool(msg.get("always")),
            ),
        )
        return
    actions: dict[str, Callable[[AgentActions, str], None]] = {
        "pair": pair_device,
        "connect": connect_device,
        "cancel": cancel_pairing,
    }
    action = actions.get(cmd) if isinstance(cmd, str) else None
    if action is None:
        raise ValueError(f"unknown command {cmd!r}")
    device = str(msg["device"])
    if not device.startswith("/org/bluez/"):
        raise ValueError(f"not a BlueZ device: {device}")
    action(agent, device)


def process_command_line(agent: AgentActions, line: bytes) -> None:
    """Parse and execute a single JSON command line from stdin."""
    try:
        loaded: object = json.loads(line)
        if not isinstance(loaded, dict):
            raise ValueError("command must be a JSON object")
        _dispatch_command(agent, cast(dict[str, object], loaded))
    except (ValueError, KeyError, TypeError) as err:
        log(f"bad command {line!r}: {err}")

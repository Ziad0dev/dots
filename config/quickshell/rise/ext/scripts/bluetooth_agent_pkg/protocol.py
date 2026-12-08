"""Constants, error translation, and JSON line I/O for the Bluetooth agent."""

from __future__ import annotations

import json
import os
import sys

from bluetooth_agent_pkg.gi_types import GioModule, GLibError

type JsonScalar = str | int | float | bool | None

BLUEZ = "org.bluez"
AGENT_PATH = "/org/quickshell/BluetoothAgent"
AGENT_MANAGER = "org.bluez.AgentManager1"
DEVICE = "org.bluez.Device1"
PROPERTIES = "org.freedesktop.DBus.Properties"
REJECTED = "org.bluez.Error.Rejected"
CANCELED = "org.bluez.Error.Canceled"

# Seconds a device's service requests get answered without asking, after the
# user paired with or connected to it here (it is setting up that
# connection), allowed one (the rest belong to the same connection), or
# refused one (so one "no" isn't followed by five more prompts).
GRACE_CONNECT = 20
GRACE_ALLOW = 30
GRACE_DENY = 10
# D-Bus timeouts. bluetoothd gives the user 60 s per question, and pairing
# may ask more than one.
PAIR_TIMEOUT = 150
CONNECT_TIMEOUT = 60
# bluetoothd sends no Cancel once a code it asked us to show is typed, so a
# show-* also ends when the device pairs or drops, or after this long.
SHOW_TIMEOUT = 60

AGENT_XML = """
<node>
  <interface name="org.bluez.Agent1">
    <method name="Release"/>
    <method name="RequestPinCode">
      <arg name="device" type="o" direction="in"/>
      <arg name="pincode" type="s" direction="out"/>
    </method>
    <method name="DisplayPinCode">
      <arg name="device" type="o" direction="in"/>
      <arg name="pincode" type="s" direction="in"/>
    </method>
    <method name="RequestPasskey">
      <arg name="device" type="o" direction="in"/>
      <arg name="passkey" type="u" direction="out"/>
    </method>
    <method name="DisplayPasskey">
      <arg name="device" type="o" direction="in"/>
      <arg name="passkey" type="u" direction="in"/>
      <arg name="entered" type="q" direction="in"/>
    </method>
    <method name="RequestConfirmation">
      <arg name="device" type="o" direction="in"/>
      <arg name="passkey" type="u" direction="in"/>
    </method>
    <method name="RequestAuthorization">
      <arg name="device" type="o" direction="in"/>
    </method>
    <method name="AuthorizeService">
      <arg name="device" type="o" direction="in"/>
      <arg name="uuid" type="s" direction="in"/>
    </method>
    <method name="Cancel"/>
  </interface>
</node>
"""

NOTHING_TO_CONNECT = "Nothing on it to connect to"
# BlueZ's errors, short enough for the device row.
ERRORS: dict[str, str] = {
    "org.bluez.Error.AuthenticationFailed": "Pairing failed",
    "org.bluez.Error.AuthenticationCanceled": "Pairing was cancelled",
    "org.bluez.Error.AuthenticationRejected": "The device refused to pair",
    "org.bluez.Error.AuthenticationTimeout": "Pairing timed out",
    "org.bluez.Error.ConnectionAttemptFailed": "No answer, is it in pairing mode?",
    "org.bluez.Error.InProgress": "Already in progress",
    "org.bluez.Error.NotReady": "Bluetooth isn't ready",
    "org.bluez.Error.DoesNotExist": "The device is gone",
    "org.bluez.Error.Blocked": "The device is blocked",
    "org.bluez.Error.BREDR.ProfileUnavailable": NOTHING_TO_CONNECT,
    "org.freedesktop.DBus.Error.NoReply": "Timed out",
}
# ...and the br-/le-connection-* reasons bluetoothd gives Connect failures.
REASONS: tuple[tuple[str, str], ...] = (
    ("page-timeout", "No answer, is it on and nearby?"),
    ("profile-unavailable", NOTHING_TO_CONNECT),
    ("key-missing", "Pairing lost, remove it and pair again"),
    ("refused", "The device refused"),
    ("by-remote", "The device hung up"),
    ("busy", "Bluetooth is busy, try again"),
    ("not-powered", "Bluetooth is off"),
    ("canceled", "Cancelled"),
    ("timeout", "Timed out"),
)


def emit(event: str, **fields: JsonScalar) -> None:
    """Write a single JSON event line to stdout."""
    payload: dict[str, JsonScalar] = {"event": event, **fields}
    try:
        sys.stdout.write(json.dumps(payload) + "\n")
        sys.stdout.flush()
    except BrokenPipeError:
        os._exit(0)  # Quickshell is gone


def log(text: str) -> None:
    """Write a diagnostic message to stderr."""
    print(text, file=sys.stderr, flush=True)


def split_error(gio: GioModule, err: GLibError) -> tuple[str, str]:
    """Return (D-Bus error name, message) of a failed call."""
    name = gio.DBusError.get_remote_error(err) or ""
    message = err.message
    if message.startswith("GDBus.Error:"):
        message = message.partition(": ")[2]
    if not name and err.matches(gio.io_error_quark(), gio.IOErrorEnum.TIMED_OUT):
        name = "org.freedesktop.DBus.Error.NoReply"
    return name, message


def describe(name: str, message: str) -> str:
    """Translate a D-Bus error into a short UI string."""
    if name in ERRORS:
        return ERRORS[name]
    for needle, text in REASONS:
        if needle in message:
            return text
    return message or name.rpartition(".")[2] or "Something went wrong"

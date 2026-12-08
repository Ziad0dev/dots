"""Entry point for the BlueZ pairing agent."""

from __future__ import annotations

from bluetooth_agent_pkg.agent import Agent
from bluetooth_agent_pkg.gi_types import load_gi
from bluetooth_agent_pkg.protocol import log


def main() -> int:
    """Connect to the system bus and run the GLib main loop."""
    gi = load_gi()
    loop = gi.glib.MainLoop()
    try:
        bus = gi.gio.bus_get_sync(gi.gio.BusType.SYSTEM, None)
    except gi.glib.Error as err:
        log(f"no system bus: {err.message}")
        return 1
    Agent(gi, bus, loop.quit)
    loop.run()
    return 0

"""Audio helpers: mono loopback, EasyEffects mic mode, USB sound cues."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    JsonValue,
    atomic_write_text,
    parse_json,
    run_cmd,
    spawn_detached,
    which,
    xdg_state_home,
)

MONO_UNIT = "dots-mono"
MONO_USAGE = "usage: dots-mono [on|off|toggle|status]"
MIC_USAGE = "usage: dots-mic-mode [toggle|clean|discord|status]"
USB_USAGE = "usage: dots-usb-sound {watch|on|off|toggle|status}"

type MonoAction = Literal["on", "off", "toggle", "status", "help", "invalid"]
type MicPreset = Literal["clean", "discord"]
type UsbAction = Literal["watch", "on", "off", "toggle", "status", "help", "invalid"]


@dataclass(frozen=True, slots=True)
class MicSetCmd:
    preset: MicPreset
    kind: Literal["set"] = "set"


@dataclass(frozen=True, slots=True)
class MicSimpleCmd:
    kind: Literal["toggle", "status", "help", "invalid"]


type MicCommand = MicSetCmd | MicSimpleCmd


def _send_note(
    app: str,
    summary: str,
    body: str,
    *,
    critical: bool = False,
    sync_tag: str = "",
) -> None:
    if which("notify-send") is None:
        return
    cmd = ["notify-send", "-a", app]
    if sync_tag:
        cmd.extend(["-h", f"string:x-canonical-private-synchronous:{sync_tag}"])
    if critical:
        cmd.extend(["-u", "critical"])
    cmd.extend(["--", summary, body])
    subprocess.run(cmd, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def _mono_active() -> bool:
    return run_cmd(["systemctl", "--user", "is-active", "--quiet", f"{MONO_UNIT}.service"], check=False).code == 0


def _default_sink_name() -> str:
    res = run_cmd(["wpctl", "inspect", "@DEFAULT_AUDIO_SINK@"], check=False)
    for line in res.stdout.splitlines():
        if "node.name = " in line:
            parts = line.split('"')
            return parts[1] if len(parts) >= 2 else ""
    return ""


def _extract_node_id(entry: JsonValue, node_name: str) -> str:
    if not isinstance(entry, dict):
        return ""
    info = entry.get("info")
    props = info.get("props") if isinstance(info, dict) else None
    node_id = entry.get("id")
    if isinstance(props, dict) and props.get("node.name") == node_name and isinstance(node_id, int):
        return str(node_id)
    return ""


def _pw_node_id(node_name: str) -> str:
    res = run_cmd(["pw-dump"], check=False)
    if res.code != 0:
        return ""
    try:
        items: JsonValue = parse_json(res.stdout)
    except json.JSONDecodeError:
        return ""
    entries = items if isinstance(items, list) else []
    hits = [nid for entry in entries if (nid := _extract_node_id(entry, node_name))]
    return hits[0] if hits else ""


def _wait_mono_node() -> str:
    for _ in range(25):
        node_id = _pw_node_id("dots_mono")
        if node_id:
            return node_id
        time.sleep(0.2)
    return ""


def _enable_mono(prev_path: Path) -> int:
    if _mono_active():
        print("on")
        return 0
    real = _default_sink_name()
    if not real:
        _send_note("dots-mono", "Mono", "no default sink", critical=True, sync_tag="dots-mono")
        return 1
    atomic_write_text(prev_path, f"{real}\n")
    capture = "media.class=Audio/Sink node.name=dots_mono node.description=Mono audio.position=[MONO]"
    playback = f"node.name=dots_mono.out target.object={real} audio.position=[MONO]"
    loop_cmd = [
        "systemd-run",
        "--user",
        f"--unit={MONO_UNIT}",
        "--quiet",
        "--collect",
        "--",
        "pw-loopback",
        f"--capture-props={capture}",
        f"--playback-props={playback}",
    ]
    run_cmd(loop_cmd, check=True)
    node_id = _wait_mono_node()
    if not node_id:
        run_cmd(["systemctl", "--user", "stop", f"{MONO_UNIT}.service"], check=False)
        _send_note("dots-mono", "Mono", "loopback did not appear", critical=True, sync_tag="dots-mono")
        return 1
    run_cmd(["wpctl", "set-default", node_id], check=True)
    _send_note("dots-mono", "Mono", f"on (via {real})", sync_tag="dots-mono")
    print("on")
    return 0


def _disable_mono(prev_path: Path) -> int:
    if not _mono_active():
        print("off")
        return 0
    run_cmd(["systemctl", "--user", "stop", f"{MONO_UNIT}.service"], check=False)
    if prev_path.is_file():
        lines = prev_path.read_text(encoding="utf-8", errors="replace").splitlines()
        real = lines[0].strip() if lines else ""
        node_id = _pw_node_id(real) if real else ""
        if node_id:
            run_cmd(["wpctl", "set-default", node_id], check=False)
        prev_path.unlink(missing_ok=True)
    _send_note("dots-mono", "Mono", "off", sync_tag="dots-mono")
    print("off")
    return 0


def _parse_mono_action(argv: list[str]) -> MonoAction:
    raw = argv[0] if argv else "toggle"
    table: dict[str, MonoAction] = {
        "on": "on",
        "off": "off",
        "toggle": "toggle",
        "status": "status",
        "-h": "help",
        "--help": "help",
    }
    return table.get(raw, "invalid")


def _mono_status() -> int:
    print("on" if _mono_active() else "off")
    return 0


def _mono_help(err: bool) -> int:
    print(MONO_USAGE, file=sys.stderr if err else sys.stdout)
    return 1 if err else 0


def run_mono(argv: list[str]) -> int:
    action = _parse_mono_action(argv)
    prev_path = xdg_state_home() / "dots" / "mono-previous-sink"
    handlers: dict[MonoAction, Callable[[], int]] = {
        "on": lambda: _enable_mono(prev_path),
        "off": lambda: _disable_mono(prev_path),
        "toggle": lambda: _disable_mono(prev_path) if _mono_active() else _enable_mono(prev_path),
        "status": _mono_status,
        "help": lambda: _mono_help(False),
        "invalid": lambda: _mono_help(True),
    }
    return handlers[action]()


def _easyeffects_restarted_since(mtime: float) -> bool:
    pgrep = run_cmd(["pgrep", "-xo", "easyeffects"], check=False)
    pid = pgrep.stdout.strip()
    if pgrep.code != 0 or not pid.isdigit():
        return False
    ps_res = run_cmd(["ps", "-o", "etimes=", "-p", pid], check=False)
    etimes = ps_res.stdout.strip()
    if ps_res.code != 0 or not etimes.isdigit():
        return False
    started = int(time.time()) - int(etimes)
    return started > int(mtime)


def _current_mic_mode(state_file: Path) -> str:
    if not state_file.is_file():
        return "discord"
    raw = state_file.read_text(encoding="utf-8", errors="replace").strip() or "discord"
    if _easyeffects_restarted_since(state_file.stat().st_mtime):
        return "discord"
    return raw


def _parse_mic_command(argv: list[str]) -> MicCommand:
    raw = argv[0] if argv else "toggle"
    if raw == "clean":
        return MicSetCmd(preset="clean")
    if raw == "discord":
        return MicSetCmd(preset="discord")
    simple: dict[str, MicCommand] = {
        "toggle": MicSimpleCmd("toggle"),
        "status": MicSimpleCmd("status"),
        "-h": MicSimpleCmd("help"),
        "--help": MicSimpleCmd("help"),
    }
    return simple.get(raw, MicSimpleCmd("invalid"))


def _apply_mic_preset(target: MicPreset, state_file: Path) -> int:
    res = run_cmd(["easyeffects", "--load-preset", f"mic-{target}"], check=False)
    if res.code != 0:
        msg = f"could not load preset mic-{target} (is EasyEffects running?)"
        _send_note("dots-mic", "Mic", msg, critical=True)
        return 1
    atomic_write_text(state_file, f"{target}\n")
    if target == "clean":
        _send_note("dots-mic", "Mic: clean", "EasyEffects denoise ON. Set Discord noise suppression to None.")
    else:
        _send_note("dots-mic", "Mic: Discord", "EasyEffects denoise OFF. Leave Discord's Krisp on.")
    return 0


def _run_mic_simple(kind: Literal["toggle", "status", "help", "invalid"], current: str, state_file: Path) -> int:
    if kind == "toggle":
        nxt: MicPreset = "clean" if current == "discord" else "discord"
        return _apply_mic_preset(nxt, state_file)
    if kind == "status":
        print(current)
        return 0
    if kind == "help":
        print(MIC_USAGE)
        return 0
    print(MIC_USAGE, file=sys.stderr)
    return 2


def run_mic_mode(argv: list[str]) -> int:
    cmd = _parse_mic_command(argv)
    state_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "dots"
    state_dir.mkdir(parents=True, exist_ok=True)
    state_file = state_dir / "mic-mode"
    current = _current_mic_mode(state_file)
    match cmd:
        case MicSetCmd(preset=preset):
            return _apply_mic_preset(preset, state_file)
        case MicSimpleCmd(kind=kind):
            return _run_mic_simple(kind, current, state_file)
        case _ as unreachable:
            assert_never(unreachable)


def _play_usb_cue(off_path: Path, cue: Literal["device-added", "device-removed"]) -> None:
    if off_path.exists():
        return
    sounds = os.environ.get("DOTS_SOUNDS") or ""
    spawn_detached(["pw-play", f"{sounds}/{cue}.wav"])


def _watch_usb(off_path: Path) -> int:
    cmd = ["udevadm", "monitor", "--udev", "--subsystem-match=usb/usb_device"]
    proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True, bufsize=1)
    last = ""
    if proc.stdout is not None:
        for line in proc.stdout:
            parts = line.split()
            action = parts[2] if len(parts) >= 3 else ""
            if action not in ("add", "remove"):
                continue
            now = f"{action} {int(time.time())}"
            if now == last:
                continue
            last = now
            _play_usb_cue(off_path, "device-added" if action == "add" else "device-removed")
    return proc.wait()


def _set_usb_muted(off_path: Path, *, muted: bool) -> int:
    if muted:
        atomic_write_text(off_path, "")
        print("off")
        return 0
    off_path.unlink(missing_ok=True)
    print("on")
    return 0


def _parse_usb_action(argv: list[str]) -> UsbAction:
    raw = argv[0] if argv else ""
    table: dict[str, UsbAction] = {
        "watch": "watch",
        "on": "on",
        "off": "off",
        "toggle": "toggle",
        "status": "status",
        "-h": "help",
        "--help": "help",
    }
    return table.get(raw, "invalid")


def run_usb_sound(argv: list[str]) -> int:
    action = _parse_usb_action(argv)
    off_path = xdg_state_home() / "dots" / "usb-sound-off"
    if action in ("on", "off", "toggle"):
        muted = (action == "off") if action != "toggle" else (not off_path.exists())
        return _set_usb_muted(off_path, muted=muted)
    if action == "status":
        print("off" if off_path.exists() else "on")
        return 0
    if action == "watch":
        return _watch_usb(off_path)
    print(USB_USAGE, file=sys.stdout if action == "help" else sys.stderr)
    return 0 if action == "help" else 1

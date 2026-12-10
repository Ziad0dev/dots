"""Heavy operational handlers for dots-compat shims."""

from __future__ import annotations

import os
import shlex
import subprocess
import sys
import time
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CmdResult,
    CmdSpec,
    JsonValue,
    NotifyOpts,
    atomic_write_text,
    dots_dir,
    notify,
    parse_json,
    require_cmd,
    run_cmd,
    spawn_detached,
    xdg_cache_home,
    xdg_state_home,
)
from .compat_net import shim_qbt, shim_shell, shim_weather

__all__ = ["shim_qbt", "shim_shell", "shim_weather"]

LLM_UNITS: tuple[str, ...] = (
    "llama-cpp",
    "llama-qwen4",
    "llama-uncensored",
    "llama-hermes",
    "llama-sec",
    "llama-agent",
    "llama-gemma",
    "llama-coder",
    "llama-inkling",
    "llama-bonsai",
    "llama-minicpm",
    "llama-fim",
    "ollama",
)
DECLARED_MOUNTS: tuple[str, ...] = ("/mnt/media", "/mnt/backup", "/mnt/pool1")
DEFAULT_GSR_TAIL: tuple[str, ...] = (
    "-f",
    "60",
    "-c",
    "mp4",
    "-k",
    "h264",
    "-ac",
    "aac",
    "-q",
    "very_high",
    "-a",
    "default_output",
)


@dataclass(frozen=True, slots=True)
class ReplayAction:
    kind: Literal["replay"] = "replay"


@dataclass(frozen=True, slots=True)
class StopRecordAction:
    kind: Literal["stop"] = "stop"


@dataclass(frozen=True, slots=True)
class StartRecordAction:
    region: bool
    kind: Literal["start"] = "start"


type RecordAction = ReplayAction | StopRecordAction | StartRecordAction


def try_cmd(cmd: Sequence[str], *, timeout: float | None = None) -> CmdResult | None:
    """Run a command without failing on non-zero exit, missing binary, or timeout."""
    try:
        return run_cmd(cmd, check=False, spec=CmdSpec(timeout=timeout))
    except (OSError, subprocess.TimeoutExpired):
        return None


def passthrough(cmd: Sequence[str]) -> int:
    """Run a foreground command inheriting stdio and return its exit code."""
    require_cmd(cmd[0])
    return run_cmd(cmd, check=False, capture=False).code


def systemctl_active(unit: str, *, user: bool) -> bool:
    base = ["systemctl", "--user"] if user else ["systemctl"]
    res = try_cmd([*base, "is-active", "--quiet", unit])
    return res is not None and res.code == 0


def systemctl_failed(unit: str) -> bool:
    res = try_cmd(["systemctl", "is-failed", "--quiet", unit])
    return res is not None and res.code == 0


def launch_float(cmd: Sequence[str]) -> int:
    term = os.environ.get("DOTS_TERMINAL") or "ghostty"
    full = [
        "systemd-run",
        "--user",
        "--scope",
        "--quiet",
        "--collect",
        "--",
        term,
        "--class=com.dots.float",
        "-e",
        *cmd,
    ]
    try:
        spawn_detached(full)
    except OSError:
        return 0
    return 0


def _focused_monitor_name() -> str:
    res = try_cmd(["hyprctl", "monitors", "-j"])
    if res is None or res.code != 0 or not res.stdout.strip():
        return "screen"
    try:
        loaded = parse_json(res.stdout)
    except ValueError:
        return "screen"
    items = loaded if isinstance(loaded, list) else []
    names = [
        nm
        for item in items
        if isinstance(item, dict)
        and item.get("focused") is True
        and isinstance((nm := item.get("name")), str)
        and nm
    ]
    return names[0] if names else "screen"


def _select_region_args() -> tuple[str, ...] | None:
    res = try_cmd(["slurp", "-d", "-f", "%w %h %x %y"])
    if res is None or res.code != 0 or not res.stdout.strip():
        return None
    parts = res.stdout.split()
    if len(parts) != 4 or not all(p.lstrip("-").isdigit() for p in parts):
        return None
    gw = (int(parts[0]) // 2) * 2
    gh = (int(parts[1]) // 2) * 2
    if gw < 2 or gh < 2:
        notify("Recording", "Selected area too small")
        return None
    time.sleep(0.3)
    return ("-w", "region", "-region", f"{gw}x{gh}+{int(parts[2])}+{int(parts[3])}")


def _start_recording(rec_state: Path, *, region: bool) -> int:
    if systemctl_active("dots-gsr.service", user=True):
        notify("Already recording", "Stop the current recording first")
        return 0
    videos = Path.home() / "Videos"
    videos.mkdir(parents=True, exist_ok=True)
    out = videos / f"recording-{datetime.now().strftime('%Y%m%d-%H%M%S')}.mp4"
    capture: tuple[str, ...] = ("-w", _focused_monitor_name())
    if region:
        picked = _select_region_args()
        if picked is None:
            return 0
        capture = picked
    custom_args = os.environ.get("DOTS_GSR_ARGS") or ""
    gsr_args = shlex.split(custom_args) if custom_args else [*capture, *DEFAULT_GSR_TAIL]
    try_cmd([
        "systemd-run", "--user", "--unit=dots-gsr", "--quiet", "--collect",
        "--property=KillSignal=SIGINT", "--property=TimeoutStopSec=15",
        "--", "gpu-screen-recorder", *gsr_args, "-o", str(out),
    ])
    atomic_write_text(rec_state, f"{out}\n")
    time.sleep(1.5)
    if not systemctl_active("dots-gsr.service", user=True):
        atomic_write_text(rec_state, "\n")
        notify(
            "Recording failed to start",
            "gpu-screen-recorder exited right away (journalctl --user -u dots-gsr)",
            opts=NotifyOpts(urgency="critical"),
        )
    return 0


def _parse_record_action(args: Sequence[str]) -> RecordAction:
    flag = args[0] if args else ""
    if flag == "--save-replay":
        return ReplayAction()
    if flag == "--stop":
        return StopRecordAction()
    return StartRecordAction(region=(flag == "--region"))


def shim_screenrecord(args: list[str]) -> int:
    rec_state = xdg_state_home() / "dots" / "indicators" / "screenrecord"
    action = _parse_record_action(args)
    match action:
        case ReplayAction():
            if systemctl_active("gsr-replay.service", user=True):
                try_cmd(["systemctl", "--user", "reload", "gsr-replay.service"])
            else:
                notify("Replay", "Replay buffer not running")
            return 0
        case StopRecordAction():
            try_cmd(["systemctl", "--user", "stop", "dots-gsr.service"])
            atomic_write_text(rec_state, "\n")
            return 0
        case StartRecordAction(region=is_region):
            return _start_recording(rec_state, region=is_region)
        case _ as unreachable:
            assert_never(unreachable)


def _locked_chaotic_rev() -> str:
    res = try_cmd(["nix", "flake", "metadata", str(dots_dir()), "--json"], timeout=15.0)
    if res is None or res.code != 0 or not res.stdout.strip():
        return ""
    try:
        meta: JsonValue = parse_json(res.stdout)
    except ValueError:
        return ""
    locks = meta.get("locks") if isinstance(meta, dict) else None
    nodes = locks.get("nodes") if isinstance(locks, dict) else None
    chaotic = nodes.get("chaotic") if isinstance(nodes, dict) else None
    locked = chaotic.get("locked") if isinstance(chaotic, dict) else None
    rev = locked.get("rev") if isinstance(locked, dict) else None
    return rev if isinstance(rev, str) else ""


def shim_updates(_args: list[str]) -> int:
    cache = xdg_cache_home() / "dots-updates"
    if cache.is_file() and (time.time() - cache.stat().st_mtime) < 3600:
        sys.stdout.write(cache.read_text(encoding="utf-8", errors="replace"))
        return 0
    locked = _locked_chaotic_rev()
    rem_res = try_cmd(
        ["git", "ls-remote", "https://github.com/chaotic-cx/nyx", "HEAD"],
        timeout=10.0,
    )
    remote = rem_res.stdout.split()[0] if (rem_res and rem_res.code == 0 and rem_res.stdout.split()) else ""
    payload = "1\n" if (locked and remote and locked != remote) else "0\n"
    atomic_write_text(cache, payload)
    sys.stdout.write(payload)
    return 0


def _mount_unhealthy(mount_point: str) -> bool | None:
    esc = try_cmd(["systemd-escape", "-p", "--suffix=mount", mount_point])
    if esc is None or esc.code != 0 or not esc.stdout.strip():
        return None
    unit = esc.stdout.strip()
    auto = f"{unit.removesuffix('.mount')}.automount"
    load_res = try_cmd(["systemctl", "show", "-p", "LoadState", "--value", auto])
    watch = auto if (load_res and load_res.stdout.strip() == "loaded") else unit
    what_res = try_cmd(["systemctl", "show", "-p", "What", "--value", unit])
    what = what_res.stdout.strip() if (what_res and what_res.code == 0) else ""
    missing_dev = bool(what) and not Path(what).exists()
    return systemctl_failed(unit) or not systemctl_active(watch, user=False) or missing_dev


def shim_mounts(_args: list[str]) -> int:
    bad = [Path(m).name for m in DECLARED_MOUNTS if _mount_unhealthy(m) is True]
    print(" ".join(bad))
    return 0


def _cycle_next_llm(active: str) -> None:
    target = "llama-cpp"
    if active in LLM_UNITS:
        idx = LLM_UNITS.index(active)
        if idx + 1 < len(LLM_UNITS):
            target = LLM_UNITS[idx + 1]
    if active and active != target:
        try_cmd(["systemctl", "stop", f"{active}.service"])
    try_cmd(["systemctl", "start", f"{target}.service"])


def shim_llm(args: list[str]) -> int:
    active = next((u for u in LLM_UNITS if systemctl_active(f"{u}.service", user=False)), "")
    sub = args[0] if args else "status"
    if sub == "status":
        print(active or "none")
    elif sub == "off":
        for unit in LLM_UNITS:
            try_cmd(["systemctl", "stop", f"{unit}.service"])
    elif sub == "next":
        _cycle_next_llm(active)
    return 0

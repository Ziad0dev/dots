"""Symlink ($0) dispatcher for all 28 dots-* compatibility shims."""

from __future__ import annotations

import sys
from collections.abc import Callable
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    atomic_write_text,
    dots_dir,
    notify,
    which,
    xdg_state_home,
)
from .compat_ops import (
    launch_float,
    passthrough,
    shim_llm,
    shim_mounts,
    shim_qbt,
    shim_screenrecord,
    shim_shell,
    shim_updates,
    shim_weather,
    systemctl_active,
    try_cmd,
)
from .update_check import shim_update_available

type ShimHandler = Callable[[list[str]], int]

BACKLIGHT_GLOBS: tuple[str, ...] = (
    "amdgpu_bl*",
    "intel_backlight",
    "acpi_video*",
    "*",
)


@dataclass(frozen=True, slots=True)
class ResolvedShim:
    shim: str
    args: list[str]
    kind: Literal["ok"] = "ok"


@dataclass(frozen=True, slots=True)
class InvalidShimCall:
    reason: str
    kind: Literal["err"] = "err"


type ShimInvocation = ResolvedShim | InvalidShimCall


def _shim_theme_set(args: list[str]) -> int:
    return passthrough(["themectl", "set", args[0] if args else ""])


def _shim_theme_bg_set(args: list[str]) -> int:
    return passthrough(["themectl", "bg", "set", args[0] if args else ""])


def _shim_swayosd(args: list[str]) -> int:
    if which("swayosd-client") is None:
        return 0
    return passthrough(["swayosd-client", *args])


def _shim_audio_input_mute(_args: list[str]) -> int:
    return passthrough(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"])


def _shim_brightness_display(_args: list[str]) -> int:
    if which("brightnessctl") is not None:
        res = try_cmd(["brightnessctl", "-m"])
        if res is not None and res.code == 0 and res.stdout:
            fields = res.stdout.splitlines()[0].split(",")
            if len(fields) >= 4:
                print(fields[3].replace("%", "").strip())
                return 0
    print("100")
    return 0


def _shim_toggle_dnd(_args: list[str]) -> int:
    state = xdg_state_home() / "dots" / "notifications.json"
    existing = state.read_text(encoding="utf-8", errors="replace") if state.is_file() else ""
    paused = "false" if '"dnd":true' in existing else "true"
    atomic_write_text(state, f'{{"dnd":{paused}}}\n')
    print(paused)
    return 0


def _shim_toggle_idle(_args: list[str]) -> int:
    if systemctl_active("hypridle.service", user=True):
        try_cmd(["systemctl", "--user", "stop", "hypridle.service"])
        print("off")
    else:
        try_cmd(["systemctl", "--user", "start", "hypridle.service"])
        print("on")
    return 0


def _shim_screenrecord_filename(_args: list[str]) -> int:
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    print(f"{Path.home()}/Videos/recording-{stamp}.mp4")
    return 0


def _shim_launch_float(args: list[str]) -> int:
    return launch_float(args)


def _shim_launch_wifi(_args: list[str]) -> int:
    tui = "nmtui" if systemctl_active("NetworkManager", user=False) else "impala"
    return launch_float([tui])


def _shim_launch_bluetooth(_args: list[str]) -> int:
    return launch_float(["bluetui"])


def _shim_launch_audio(_args: list[str]) -> int:
    return launch_float(["wiremix"])


def _shim_tz_select(_args: list[str]) -> int:
    notify(
        "Time zone is set in the config",
        "Change time.timeZone in hosts/nixos/configuration.nix and rebuild",
    )
    return 0


def _shim_hw_display(_args: list[str]) -> int:
    base = Path("/sys/class/backlight")
    if base.is_dir():
        for pattern in BACKLIGHT_GLOBS:
            matches = sorted(p for p in base.glob(pattern) if p.exists())
            if matches:
                print(matches[0].name)
                return 0
    return 0


def _shim_update(_args: list[str]) -> int:
    script = (
        'cd -- "$1" && '
        'if [ "$(git rev-list --count HEAD..origin/main 2>/dev/null || echo 0)" -gt 0 ]; then '
        "  git pull --ff-only origin main && nh os switch; "
        "else "
        "  gh pr list --state open 2>/dev/null || true; "
        "  echo; "
        "  nh os switch; "
        "fi; "
        'echo; echo "done - press enter"; read -r _'
    )
    return launch_float(["sh", "-c", script, "_", str(dots_dir())])


def _shim_voxtype_config(_args: list[str]) -> int:
    pipeline = 'voxtype models | fzf --prompt="whisper model > " | xargs -r voxtype set-model'
    return launch_float(["sh", "-c", pipeline])


def _shim_voxtype_model(_args: list[str]) -> int:
    return passthrough(["voxtype", "model"])


SHIM_HANDLERS: dict[str, ShimHandler] = {
    "dots-audio-input-mute": _shim_audio_input_mute,
    "dots-brightness-display": _shim_brightness_display,
    "dots-capture-screenrecording": shim_screenrecord,
    "dots-hw-display": _shim_hw_display,
    "dots-launch-audio": _shim_launch_audio,
    "dots-launch-bluetooth": _shim_launch_bluetooth,
    "dots-launch-floating-terminal-with-presentation": _shim_launch_float,
    "dots-launch-or-focus-tui": _shim_launch_float,
    "dots-launch-wifi": _shim_launch_wifi,
    "dots-llm": shim_llm,
    "dots-mounts": shim_mounts,
    "dots-qbt": shim_qbt,
    "dots-screenrecord-filename": _shim_screenrecord_filename,
    "dots-shell": shim_shell,
    "dots-swayosd-brightness": _shim_swayosd,
    "dots-swayosd-client": _shim_swayosd,
    "dots-theme-bg-set": _shim_theme_bg_set,
    "dots-theme-set": _shim_theme_set,
    "dots-toggle-idle": _shim_toggle_idle,
    "dots-toggle-notification-silencing": _shim_toggle_dnd,
    "dots-tz-select": _shim_tz_select,
    "dots-update": _shim_update,
    "dots-update-available": shim_update_available,
    "dots-updates": shim_updates,
    "dots-voxtype-config": _shim_voxtype_config,
    "dots-voxtype-model": _shim_voxtype_model,
    "dots-weather": shim_weather,
    "dots-weather-status": shim_weather,
}


def _resolve_invocation(argv: list[str]) -> ShimInvocation:
    if not argv or not argv[0]:
        return InvalidShimCall("missing shim name")
    invoked = Path(argv[0]).name
    if invoked == "dots-compat":
        if len(argv) < 2 or not argv[1]:
            return InvalidShimCall("missing target shim argument")
        return ResolvedShim(shim=Path(argv[1]).name, args=argv[2:])
    return ResolvedShim(shim=invoked, args=argv[1:])


def run_compat(argv: list[str]) -> int:
    """Entrypoint for `dots-cli compat "$0" "$@"` and direct symlink calls."""
    resolved = _resolve_invocation(argv)
    match resolved:
        case InvalidShimCall(reason=msg):
            print(f"dots-compat: {msg}", file=sys.stderr)
            return 127
        case ResolvedShim(shim=name, args=rest):
            handler = SHIM_HANDLERS.get(name)
            if handler is None:
                print(f"dots-compat: unknown shim: {name}", file=sys.stderr)
                return 127
            try:
                return handler(rest)
            except CliError as err:
                if err.message:
                    print(f"{name}: {err.message}", file=sys.stderr)
                return err.code
        case _ as unreachable:
            assert_never(unreachable)

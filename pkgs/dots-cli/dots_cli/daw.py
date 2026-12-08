"""Low-latency Wine + WineASIO + DXVK + Yabridge helper (ports scripts/dots-daw.sh)."""

from __future__ import annotations

import os
import re
import sys
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import CliError, CmdSpec, die, exec_cmd, run_cmd, xdg_data_home

PREFIX_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")
VERSION_SPLIT_RE = re.compile(r"(\d+)")
USAGE = """\
usage: dots-daw <command> [args...]

  init <name>               create a tuned 64-bit prefix (vcrun2019, corefonts, dxvk, wineasio)
                            e.g. `dots-daw init fl`
  run <name> <exe> [args]   launch an installer or DAW with fsync + DXVK + pw-jack (128/48k)
  launch fl                 auto-locate and launch FL Studio from its prefix
  vst-sync [dir]            add a Windows VST2/VST3 folder to yabridge and sync bridges
  status                    show prefixes, PipeWire-JACK, and yabridge status"""

type DawAction = Literal["init", "run", "launch", "vst-sync", "status"]


@dataclass(frozen=True, slots=True)
class ActionCmd:
    kind: Literal["action"]
    action: DawAction
    args: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class UsageErrCmd:
    kind: Literal["usage-err"] = "usage-err"


type DawCommand = ActionCmd | HelpCmd | UsageErrCmd


def _prefix_root() -> Path:
    return xdg_data_home() / "dots-daw"


def _prefix_env(name: str) -> tuple[Path, dict[str, str]]:
    if not PREFIX_NAME_RE.match(name):
        die(f"invalid prefix name '{name}'", code=2)
    prefix = _prefix_root() / name
    env: dict[str, str] = {
        "WINEPREFIX": str(prefix),
        "WINEARCH": "win64",
        "WINEFSYNC": "1",
        "WINEESYNC": "1",
        "WINEDEBUG": os.environ.get("WINEDEBUG") or "-all",
        "PIPEWIRE_LATENCY": os.environ.get("DOTS_DAW_LATENCY") or "128/48000",
    }
    wineasio_dir = os.environ.get("DOTS_DAW_WINEASIO_DIR")
    if wineasio_dir:
        cur_dll = os.environ.get("WINEDLLPATH", "")
        env["WINEDLLPATH"] = f"{wineasio_dir}:{cur_dll}" if cur_dll else wineasio_dir
    return prefix, env


def _parse_command(argv: list[str]) -> DawCommand:
    sub = argv[0] if argv else "help"
    if sub in ("-h", "--help", "help"):
        return HelpCmd()
    min_args: dict[str, tuple[DawAction, int]] = {
        "init": ("init", 1),
        "run": ("run", 2),
        "launch": ("launch", 1),
        "vst-sync": ("vst-sync", 0),
        "status": ("status", 0),
    }
    rule = min_args.get(sub)
    rest = tuple(argv[1:])
    if rule is None or len(rest) < rule[1] or (rule[1] > 0 and not rest[0]):
        return UsageErrCmd()
    return ActionCmd(kind="action", action=rule[0], args=rest)


def _cmd_init(args: tuple[str, ...]) -> int:
    name = args[0]
    prefix, env = _prefix_env(name)
    prefix.mkdir(parents=True, exist_ok=True)
    spec = CmdSpec(env=env)
    boot_spec = CmdSpec(env={**env, "WINEDLLOVERRIDES": "mscoree,mshtml="})

    print(f"dots-daw: [1/4] creating win64 prefix at {prefix}...", flush=True)
    run_cmd(["wineboot", "-u"], capture=False, spec=boot_spec)
    run_cmd(["wineserver", "-w"], capture=False, spec=spec)

    print("dots-daw: [2/4] installing vcrun2019 and dxvk...", flush=True)
    run_cmd(["winetricks", "-q", "vcrun2019", "dxvk"], capture=False, spec=spec)

    print("dots-daw: [3/4] installing corefonts (takes ~1-2 min on first run, cached after)...", flush=True)
    run_cmd(["winetricks", "-q", "corefonts"], capture=False, spec=spec)

    print("dots-daw: [4/4] registering WineASIO...", flush=True)
    run_cmd(["pw-jack", "wine", "regsvr32", "/s", "wineasio64.dll"], capture=False, spec=spec)
    run_cmd(["wineserver", "-w"], capture=False, spec=spec)

    print(
        f"\nPrefix '{name}' is ready at {prefix}.\n"
        f"Install your DAW with:\n"
        f"  dots-daw run {name} /path/to/installer.exe\n"
        "Inside the DAW's audio settings, choose WineASIO (PipeWire-JACK, 128 samples @ 48 kHz)."
    )
    return 0


def _cmd_run(args: tuple[str, ...]) -> int:
    name = args[0]
    prefix, env = _prefix_env(name)
    if not prefix.is_dir():
        die(f"prefix '{name}' does not exist — run: dots-daw init {name}", code=1)
    os.environ.update(env)
    return exec_cmd(["pw-jack", "wine", *args[1:]])


def _version_key(path: Path) -> tuple[tuple[int, int | str], ...]:
    parts = VERSION_SPLIT_RE.split(str(path))
    return tuple((0, int(p)) if p.isdigit() else (1, p) for p in parts)


def _find_fl64(prefix: Path) -> Path | None:
    base = prefix / "drive_c" / "Program Files" / "Image-Line"
    if not base.is_dir():
        return None
    dirs = [base, *(c for c in base.iterdir() if c.is_dir())]
    exes = [d / "FL64.exe" for d in dirs if (d / "FL64.exe").is_file()]
    return sorted(exes, key=_version_key)[-1] if exes else None


def _cmd_launch(args: tuple[str, ...]) -> int:
    app = args[0]
    prefix, env = _prefix_env(app)
    if not prefix.is_dir():
        die(f"prefix '{app}' does not exist — run: dots-daw init {app}", code=1)
    if app != "fl":
        die(f"unknown launcher '{app}' (expected 'fl')", code=2)
    exe = _find_fl64(prefix)
    if exe is None:
        die(f"could not find installed executable for '{app}' in {prefix}", code=1)
    os.environ.update(env)
    return exec_cmd(["pw-jack", "wine", str(exe), *args[1:]])


def _cmd_vst_sync(args: tuple[str, ...]) -> int:
    if args and args[0]:
        run_cmd(["yabridgectl", "add", "--", args[0]], capture=False)
    run_cmd(["yabridgectl", "sync", "--prune"], capture=False)
    run_cmd(["yabridgectl", "status"], capture=False)
    return 0


def _cmd_status(_args: tuple[str, ...]) -> int:
    root = _prefix_root()
    print(f"Prefixes in {root}:")
    if root.is_dir():
        for name in sorted(p.name for p in root.iterdir() if p.is_dir()):
            print(f"  {name}")
    else:
        print("  (none yet — run: dots-daw init fl)")
    print("\nYabridge:")
    res = run_cmd(["yabridgectl", "status"], check=False)
    if res.code == 0:
        sys.stdout.write(res.stdout)
    else:
        print("  (no plugin directories added yet)")
    return 0


DISPATCH: dict[DawAction, Callable[[tuple[str, ...]], int]] = {
    "init": _cmd_init,
    "run": _cmd_run,
    "launch": _cmd_launch,
    "vst-sync": _cmd_vst_sync,
    "status": _cmd_status,
}


def run_daw(argv: list[str]) -> int:
    """Entrypoint for dots-daw."""
    try:
        cmd = _parse_command(argv)
        match cmd:
            case ActionCmd(action=action, args=args):
                return DISPATCH[action](args)
            case HelpCmd():
                print(USAGE)
                return 0
            case UsageErrCmd():
                print(USAGE, file=sys.stderr)
                return 2
            case _ as unreachable:
                assert_never(unreachable)
    except CliError as err:
        if err.message:
            print(f"dots-daw: {err.message}", file=sys.stderr)
        return err.code

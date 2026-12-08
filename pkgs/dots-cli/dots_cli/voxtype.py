"""Push-to-talk / toggle voice dictation helper (ports scripts/voxtype.sh)."""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import signal
import subprocess
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import IO, Literal, assert_never

from .common import CmdSpec, NotifyOpts, atomic_write_text, notify, run_cmd, which, xdg_data_home, xdg_state_home

type Phase = Literal["idle", "recording", "transcribing"]
type LockedAction = Literal["toggle", "start", "stop"]
type ReadAction = Literal["model", "models", "help"]

WHISPER_CANDIDATES: tuple[str, ...] = ("whisper-cli", "whisper-cpp", "main")
USAGE = "usage: voxtype [toggle|start|stop|status [json]|model|models|set-model <path>]"


@dataclass(frozen=True, slots=True)
class VoxPaths:
    state: Path
    wav: Path
    pidf: Path
    txpid: Path
    phase_file: Path
    modelf: Path
    modeldir: Path
    lock_file: Path


@dataclass(frozen=True, slots=True)
class LockedCmd:
    kind: Literal["locked"]
    action: LockedAction


@dataclass(frozen=True, slots=True)
class SetModelCmd:
    kind: Literal["set-model"]
    target: str


@dataclass(frozen=True, slots=True)
class StatusCmd:
    kind: Literal["status"]
    as_json: bool


@dataclass(frozen=True, slots=True)
class ReadCmd:
    kind: Literal["read"]
    action: ReadAction


@dataclass(frozen=True, slots=True)
class InvalidCmd:
    kind: Literal["invalid"] = "invalid"


type VoxCommand = LockedCmd | SetModelCmd | StatusCmd | ReadCmd | InvalidCmd


def _load_paths() -> VoxPaths:
    state = xdg_state_home() / "dots" / "voxtype"
    raw_mdir = os.environ.get("VOXTYPE_MODEL_DIR")
    modeldir = Path(raw_mdir) if raw_mdir else (xdg_data_home() / "voxtype" / "models")
    state.mkdir(parents=True, exist_ok=True)
    return VoxPaths(
        state=state, wav=state / "capture.wav", pidf=state / "rec.pid",
        txpid=state / "transcribe.pid", phase_file=state / "phase",
        modelf=state / "model", modeldir=modeldir, lock_file=state / "voxtype.lock",
    )


def _parse_command(argv: list[str]) -> VoxCommand:
    sub = argv[0] if argv else "status"
    table: dict[str, VoxCommand] = {
        "toggle": LockedCmd(kind="locked", action="toggle"),
        "start": LockedCmd(kind="locked", action="start"),
        "stop": LockedCmd(kind="locked", action="stop"),
        "model": ReadCmd(kind="read", action="model"),
        "models": ReadCmd(kind="read", action="models"),
        "-h": ReadCmd(kind="read", action="help"), "--help": ReadCmd(kind="read", action="help"),
        "help": ReadCmd(kind="read", action="help"),
        "set-model": SetModelCmd(kind="set-model", target=argv[1] if len(argv) > 1 else ""),
        "status": StatusCmd(kind="status", as_json=any("json" in arg for arg in argv)),
    }
    return table.get(sub, InvalidCmd())


def _whisper_bin() -> str | None:
    for name in WHISPER_CANDIDATES:
        if which(name) is not None:
            return name
    return None


def _list_models(modeldir: Path) -> list[Path]:
    if not modeldir.is_dir():
        return []
    found = [
        p for p in modeldir.iterdir()
        if p.name.startswith("ggml-") and p.name.endswith(".bin")
    ]
    return sorted(found, key=str)


def _current_model(paths: VoxPaths) -> Path | None:
    if paths.modelf.is_file() and paths.modelf.stat().st_size > 0:
        configured = Path(paths.modelf.read_text(encoding="utf-8").strip())
        if configured.is_file():
            return configured
    models = _list_models(paths.modeldir)
    return models[0] if models else None


def _model_label(paths: VoxPaths) -> str:
    model = _current_model(paths)
    if model is None:
        return "none"
    stem = model.name.removesuffix(".bin")
    return stem.removeprefix("ggml-")


def _set_phase(paths: VoxPaths, phase: Phase) -> None:
    atomic_write_text(paths.phase_file, phase)


def _read_pid(path: Path) -> int | None:
    try:
        raw = path.read_text(encoding="utf-8").strip()
    except OSError:
        return None
    return int(raw) if raw.isdigit() else None


def _pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def _pid_comm(pid: int) -> str | None:
    if pid <= 0 or not _pid_alive(pid):
        return None
    try:
        return Path(f"/proc/{pid}/comm").read_text(encoding="utf-8").strip()
    except OSError:
        return None


def _rec_alive(paths: VoxPaths) -> bool:
    pid = _read_pid(paths.pidf)
    return pid is not None and _pid_comm(pid) == "pw-record"


def _stop_pid(pid: int) -> None:
    if _pid_comm(pid) != "pw-record":
        return
    try:
        os.kill(pid, signal.SIGTERM)
    except OSError:
        return
    for _ in range(60):
        if not _pid_alive(pid):
            return
        time.sleep(0.05)


def _reset_stale(stale_file: Path, paths: VoxPaths) -> Phase:
    stale_file.unlink(missing_ok=True)
    _set_phase(paths, "idle")
    return "idle"


def _get_phase(paths: VoxPaths) -> Phase:
    raw = paths.phase_file.read_text(encoding="utf-8").strip() if paths.phase_file.is_file() else ""
    if raw == "recording":
        return "recording" if _rec_alive(paths) else _reset_stale(paths.pidf, paths)
    if raw == "transcribing":
        tx_pid = _read_pid(paths.txpid)
        alive = tx_pid is not None and bool(_pid_comm(tx_pid))
        return "transcribing" if alive else _reset_stale(paths.txpid, paths)
    return "idle"


def _emit_text(text: str) -> None:
    if not text:
        return
    if which("wtype") is not None:
        run_cmd(["wtype", "--", text], check=False)
        return
    if which("wl-copy") is not None:
        run_cmd(["wl-copy"], check=False, spec=CmdSpec(input_text=text))
    notify("Copied to clipboard", "wtype not installed", opts=NotifyOpts(app_name="voxtype"))


def _start_rec(paths: VoxPaths) -> None:
    existing = _read_pid(paths.pidf)
    if existing is not None and _rec_alive(paths):
        _stop_pid(existing)
    paths.wav.unlink(missing_ok=True)
    proc = subprocess.Popen(
        ["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", str(paths.wav)],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    atomic_write_text(paths.pidf, f"{proc.pid}\n")
    _set_phase(paths, "recording")


def _run_whisper(bin_name: str, model: Path, paths: VoxPaths) -> str:
    out_prefix = paths.state / "out"
    out_txt = paths.state / "out.txt"
    out_txt.unlink(missing_ok=True)
    cmd = [bin_name, "-m", str(model), "-f", str(paths.wav), "-nt", "-np", "-otxt", "-of", str(out_prefix)]
    with contextlib.suppress(OSError, subprocess.TimeoutExpired):
        subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=180.0, check=False)
    raw = out_txt.read_text(encoding="utf-8", errors="replace") if out_txt.is_file() else ""
    return " ".join(raw.split())


def _stop_rec(paths: VoxPaths) -> None:
    pid = _read_pid(paths.pidf)
    if pid is not None:
        _stop_pid(pid)
    paths.pidf.unlink(missing_ok=True)
    atomic_write_text(paths.txpid, str(os.getpid()))
    _set_phase(paths, "transcribing")
    bin_name = _whisper_bin()
    model = _current_model(paths)
    if bin_name is None or model is None:
        paths.txpid.unlink(missing_ok=True)
        _set_phase(paths, "idle")
        if bin_name is None:
            notify("whisper not found", opts=NotifyOpts(app_name="voxtype"))
        else:
            notify("No model", f"Put ggml-*.bin in {paths.modeldir}", opts=NotifyOpts(app_name="voxtype"))
        return
    text = _run_whisper(bin_name, model, paths)
    paths.txpid.unlink(missing_ok=True)
    _set_phase(paths, "idle")
    _emit_text(text)


def _acquire_lock(lock_file: Path, timeout_sec: float = 10.0) -> IO[bytes] | None:
    fh = lock_file.open("wb")
    deadline = time.monotonic() + timeout_sec
    while True:
        try:
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            return fh
        except BlockingIOError:
            if time.monotonic() >= deadline:
                fh.close()
                return None
            time.sleep(0.05)


def _handle_locked(paths: VoxPaths, action: LockedAction) -> int:
    phase = _get_phase(paths)
    if action == "toggle":
        if phase == "recording":
            _stop_rec(paths)
        elif phase == "idle":
            _start_rec(paths)
    elif action == "start" and phase == "idle":
        _start_rec(paths)
    elif action == "stop" and phase == "recording":
        _stop_rec(paths)
    return 0


def _handle_status(paths: VoxPaths, *, as_json: bool) -> int:
    phase = _get_phase(paths)
    tips: dict[Phase, str] = {
        "recording": "Recording — press again to transcribe",
        "transcribing": "Transcribing…",
        "idle": f"Idle ({_model_label(paths)})",
    }
    if as_json:
        payload = {"class": phase, "alt": phase, "tooltip": tips[phase]}
        print(json.dumps(payload, ensure_ascii=False, separators=(",", ":")))
    else:
        print(phase)
    return 0


def _handle_read(paths: VoxPaths, action: ReadAction) -> int:
    match action:
        case "model":
            print(_model_label(paths))
        case "models":
            for item in _list_models(paths.modeldir):
                print(item)
        case "help":
            print(USAGE)
        case _ as unreachable:
            assert_never(unreachable)
    return 0


def _run_with_lock(paths: VoxPaths, fn: Callable[[], int]) -> int:
    lock_fh = _acquire_lock(paths.lock_file)
    if lock_fh is None:
        return 1
    with lock_fh:
        return fn()


def _set_model_locked(paths: VoxPaths, target: str) -> int:
    atomic_write_text(paths.modelf, target)
    return 0


def run_voxtype(argv: list[str]) -> int:
    """Entrypoint for voxtype."""
    paths = _load_paths()
    cmd = _parse_command(argv)
    match cmd:
        case LockedCmd(action=action):
            rc = _run_with_lock(paths, lambda: _handle_locked(paths, action))
        case SetModelCmd(target=target):
            rc = _run_with_lock(paths, lambda: _set_model_locked(paths, target))
        case StatusCmd(as_json=as_json):
            rc = _handle_status(paths, as_json=as_json)
        case ReadCmd(action=action):
            rc = _handle_read(paths, action)
        case InvalidCmd():
            rc = 1
        case _ as unreachable:
            assert_never(unreachable)
    return rc

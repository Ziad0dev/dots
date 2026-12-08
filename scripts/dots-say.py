#!/usr/bin/env python3
"""Kokoro text-to-speech helper (dots-say)."""

from __future__ import annotations

import importlib
import os
import signal
import stat
import subprocess
import sys
from collections.abc import Iterable
from pathlib import Path
from typing import Protocol, cast

RUN = Path(
    os.environ.get("XDG_RUNTIME_DIR")
    or os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "dots")
)
PIDFILE = RUN / "dots-say.pid"
VOICE = os.environ.get("DOTS_SAY_VOICE", "af_heart")
SPEED = float(os.environ.get("DOTS_SAY_SPEED", "1.0"))
RATE = 24000


class _AudioArray(Protocol):
    def astype(self, dtype: str) -> _AudioBytes: ...


class _AudioBytes(Protocol):
    def tobytes(self) -> bytes: ...


class _TorchTensor(Protocol):
    def numpy(self) -> _AudioArray: ...


class _Pipeline(Protocol):
    def __call__(self, text: str, *, voice: str, speed: float) -> Iterable[tuple[object, object, _TorchTensor | _AudioArray | None]]: ...


class _KokoroMod(Protocol):
    def KPipeline(self, *, lang_code: str, repo_id: str) -> _Pipeline: ...


def notify(*args: str) -> None:
    subprocess.run(
        ["notify-send", "-a", "dots-say", "-h", "string:x-canonical-private-synchronous:dots-say", "--", *args],
        check=False,
    )


def running_pid() -> int | None:
    try:
        pid = int(PIDFILE.read_text(encoding="utf-8").strip())
        raw = Path(f"/proc/{pid}/cmdline").read_bytes()
        argv = [a for a in raw.split(b"\0") if a]
        if any(os.path.basename(a) in (b"dots-say", b"dots-say.py") for a in argv[:2]):
            return pid
    except (OSError, ValueError):
        return None
    return None


def stop() -> bool:
    pid = running_pid()
    if pid is not None:
        os.kill(pid, signal.SIGTERM)
    return pid is not None


def read_text(args: list[str]) -> str:
    if args:
        return " ".join(args)
    try:
        mode = os.fstat(sys.stdin.fileno()).st_mode
    except (OSError, ValueError):
        mode = 0
    if stat.S_ISFIFO(mode) or stat.S_ISREG(mode):
        return sys.stdin.read()
    for cmd in (["wl-paste", "--primary", "--no-newline"], ["wl-paste", "--no-newline"]):
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if res.returncode == 0 and res.stdout.strip():
            return res.stdout
    return ""


def _to_f32_bytes(audio: _TorchTensor | _AudioArray) -> bytes:
    arr = cast(_TorchTensor, audio).numpy() if hasattr(audio, "numpy") else cast(_AudioArray, audio)
    return arr.astype("float32").tobytes()


def speak(text: str) -> None:
    kokoro = cast(_KokoroMod, importlib.import_module("kokoro"))
    pipeline = kokoro.KPipeline(lang_code=VOICE[0], repo_id="hexgrad/Kokoro-82M")
    player = subprocess.Popen(
        ["pw-play", "--raw", "--format", "f32", "--rate", str(RATE), "--channels", "1", "-"],
        stdin=subprocess.PIPE,
    )

    def bye(*_args: object) -> None:
        player.kill()
        sys.exit(0)

    signal.signal(signal.SIGTERM, bye)
    pipe = player.stdin
    if pipe is None:
        player.wait()
        return
    try:
        for _, _, audio in pipeline(text, voice=VOICE, speed=SPEED):
            if audio is not None:
                pipe.write(_to_f32_bytes(audio))
                pipe.flush()
        pipe.close()
        player.wait()
    except BrokenPipeError:
        pass


def _speak_with_pidfile(text: str, *, toggle: bool) -> None:
    stop()
    RUN.mkdir(parents=True, exist_ok=True)
    PIDFILE.write_text(str(os.getpid()), encoding="utf-8")
    try:
        if toggle:
            notify("Speaking", text[:120])
        speak(text)
    finally:
        if running_pid() == os.getpid():
            PIDFILE.unlink(missing_ok=True)


def main() -> None:
    args = sys.argv[1:]
    if args[:1] == ["stop"]:
        stop()
        return
    toggle = args[:1] == ["toggle"]
    if toggle and stop():
        return
    text = read_text(args[1:] if toggle else args).strip()
    if not text:
        notify("Text to speech", "nothing selected")
        sys.exit(1)
    _speak_with_pidfile(text, toggle=toggle)


if __name__ == "__main__":
    main()

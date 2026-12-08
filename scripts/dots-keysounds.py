#!/usr/bin/env python3
"""Key sounds player (modules/keysounds.nix): clicks for each tick from the relay's socket.

    dots-keysounds            play (the user service runs this)
    dots-keysounds --test     play a few clicks and exit
"""

from __future__ import annotations

import contextlib
import math
import os
import random
import socket
import struct
import subprocess
import sys
import time

RATE = 48000
MAX_PLAYING = 6
SOCK = os.environ.get("DOTS_KEYSOUNDS_SOCKET", "/run/dots-keysounds/tick")


def volume() -> float:
    try:
        return max(0.0, min(1.0, float(os.environ.get("DOTS_KEYSOUNDS_VOLUME", "0.35"))))
    except ValueError:
        return 0.35


def make_click(rng: random.Random, vol: float) -> bytes:
    """~22 ms: filtered noise burst over a short low sine."""
    n = int(RATE * 0.022)
    pitch = rng.uniform(0.85, 1.2)
    thump_hz = 140 * pitch
    lp = 0.0
    out: list[int] = []
    for i in range(n):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        lp += 0.45 * (noise - lp)
        top = (noise - lp) * math.exp(-t * 520 * pitch)
        thump = math.sin(2 * math.pi * thump_hz * t) * math.exp(-t * 180)
        s = (0.55 * top + 0.6 * thump) * vol
        out.append(int(max(-1.0, min(1.0, s)) * 32767))
    return struct.pack(f"<{n}h", *out)


def player() -> subprocess.Popen[bytes]:
    """pw-cat reading raw samples from our pipe."""
    return subprocess.Popen(
        [
            "pw-cat", "--playback", "--raw", "--rate", str(RATE), "--channels", "1",
            "--format", "s16", "--media-role", "Notification", "-",
        ],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
    )


def play_clicks(
    playing: list[subprocess.Popen[bytes]],
    clicks: list[bytes],
    rng: random.Random,
    count: int = 1,
) -> None:
    playing[:] = [p for p in playing if p.poll() is None]
    if len(playing) >= MAX_PLAYING:
        return
    try:
        proc = player()
    except OSError as exc:
        print(f"dots-keysounds: can't start pw-cat: {exc}", file=sys.stderr)
        return
    playing.append(proc)
    pipe = proc.stdin
    if pipe is None:
        return
    try:
        pipe.write(b"".join(rng.choice(clicks) for _ in range(count)))
    except OSError:
        pass
    finally:
        with contextlib.suppress(OSError):
            pipe.close()


def _drain_socket(
    sock: socket.socket,
    playing: list[subprocess.Popen[bytes]],
    clicks: list[bytes],
    rng: random.Random,
) -> None:
    while True:
        data = sock.recv(64)
        if not data:
            return
        play_clicks(playing, clicks, rng, min(len(data), 4))


def _run_test(playing: list[subprocess.Popen[bytes]], clicks: list[bytes], rng: random.Random) -> int:
    for _ in range(6):
        play_clicks(playing, clicks, rng)
        time.sleep(0.12)
    for p in playing:
        p.wait(timeout=5)
    return 0


def _serve_loop(playing: list[subprocess.Popen[bytes]], clicks: list[bytes], rng: random.Random) -> int:
    backoff = 1.0
    told = False
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(SOCK)
                backoff = 1.0
                _drain_socket(s, playing, clicks, rng)
        except PermissionError:
            if not told:
                print(
                    "dots-keysounds: can't open the relay's socket yet; log out and back in "
                    "so the dots-keysounds group applies",
                    file=sys.stderr,
                )
                told = True
        except (FileNotFoundError, ConnectionRefusedError):
            pass
        except OSError as exc:
            print(f"dots-keysounds: {exc}", file=sys.stderr)
        time.sleep(backoff)
        backoff = min(backoff * 2, 30.0)


def main(argv: list[str]) -> int:
    rng = random.Random()
    clicks = [make_click(rng, volume()) for _ in range(8)]
    playing: list[subprocess.Popen[bytes]] = []
    if argv[1:] == ["--test"]:
        return _run_test(playing, clicks, rng)
    return _serve_loop(playing, clicks, rng)


if __name__ == "__main__":
    sys.exit(main(sys.argv))

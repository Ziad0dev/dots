#!/usr/bin/env python3
"""Key sounds player (modules/keysounds.nix): clicks for each tick from the
relay's socket. The click is made here (a short filtered noise burst over a
low thump, a little different each time), so there's no sample file.

    dots-keysounds            play (the user service runs this)
    dots-keysounds --test     play a few clicks and exit

DOTS_KEYSOUNDS_VOLUME (0 to 1, default 0.35) sets the loudness. Audio goes
through `pw-cat`, written only when there is a click, so an idle player keeps
no stream busy beyond PipeWire's own.
"""
import math
import os
import random
import socket
import struct
import subprocess
import sys
import time

RATE = 48000
SOCK = os.environ.get("DOTS_KEYSOUNDS_SOCKET", "/run/dots-keysounds/tick")


def volume() -> float:
    try:
        return max(0.0, min(1.0, float(os.environ.get("DOTS_KEYSOUNDS_VOLUME", "0.35"))))
    except ValueError:
        return 0.35


def make_click(rng: random.Random, vol: float) -> bytes:
    """~22 ms: a bright, quickly decaying noise burst (the key top) over a
    short low sine (the bottom-out), both pitched a little at random."""
    n = int(RATE * 0.022)
    pitch = rng.uniform(0.85, 1.2)
    thump_hz = 140 * pitch
    lp, out = 0.0, []
    for i in range(n):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        lp += 0.45 * (noise - lp)  # a soft low-pass: less hiss
        top = (noise - lp) * math.exp(-t * 520 * pitch)
        thump = math.sin(2 * math.pi * thump_hz * t) * math.exp(-t * 180)
        s = (0.55 * top + 0.6 * thump) * vol
        out.append(int(max(-1.0, min(1.0, s)) * 32767))
    return struct.pack(f"<{n}h", *out)


def player() -> subprocess.Popen:
    """pw-cat reading raw samples from our pipe (stdin is always a pipe)."""
    return subprocess.Popen(
        # --raw: headerless samples (without it pw-cat hands stdin to
        # libsndfile, which refuses raw PCM and exits)
        ["pw-cat", "--playback", "--raw", "--rate", str(RATE), "--channels", "1",
         "--format", "s16", "--media-role", "Notification", "-"],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
    )


def main(argv: list[str]) -> int:
    rng = random.Random()
    vol = volume()
    clicks = [make_click(rng, vol) for _ in range(8)]
    out = player()

    def play() -> None:
        nonlocal out
        pipe = out.stdin
        if pipe is None:
            return
        try:
            pipe.write(rng.choice(clicks))
            pipe.flush()
        except (BrokenPipeError, OSError):
            try:
                pipe.close()
            except OSError:
                pass
            if out.poll() is None:
                out.terminate()
                try:
                    out.wait(timeout=1)
                except subprocess.TimeoutExpired:
                    out.kill()
                    out.wait()
            out = player()

    if argv[1:] == ["--test"]:
        for _ in range(6):
            play()
            time.sleep(0.12)
        if out.stdin is not None:
            out.stdin.close()
        out.wait(timeout=5)
        return 0

    backoff = 1.0
    told = False
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(SOCK)
                backoff = 1.0
                while True:
                    data = s.recv(64)
                    if not data:
                        break
                    for _ in data[:4]:  # a burst is at most a few clicks
                        play()
        except PermissionError:
            # the dots-keysounds group reaches the session only after a new login
            if not told:
                print("dots-keysounds: can't open the relay's socket yet; log out and back in "
                      "so the dots-keysounds group applies", file=sys.stderr)
                told = True
        except (FileNotFoundError, ConnectionRefusedError):
            pass
        except OSError as e:
            print(f"dots-keysounds: {e}", file=sys.stderr)
        # the relay restarted or isn't up yet
        time.sleep(backoff)
        backoff = min(backoff * 2, 30.0)


if __name__ == "__main__":
    sys.exit(main(sys.argv))

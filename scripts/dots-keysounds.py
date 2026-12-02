#!/usr/bin/env python3
"""Key sounds player (modules/keysounds.nix): clicks for each tick from the
relay's socket. The click is made here (a short filtered noise burst over a
low thump, a little different each time), so there's no sample file.

    dots-keysounds            play (the user service runs this)
    dots-keysounds --test     play a few clicks and exit

DOTS_KEYSOUNDS_VOLUME (0 to 1, default 0.35) sets the loudness. Each click
(or burst of clicks) gets its own short `pw-cat`: the samples go in, stdin is
closed, and it plays to the end and exits, so nothing stays open while idle.

Never keep one `pw-cat` on an idle pipe: in --raw mode it blocks reading
stdin, stops answering PipeWire, and that stalls the daemon's work queue,
so no program on the machine can start a stream (no sound anywhere, and
Discord's voice watchdog relaunches it every two minutes).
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
# short-lived pw-cat processes alive at once; more clicks than this are dropped
MAX_PLAYING = 6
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
    playing: list[subprocess.Popen] = []

    def play(count: int = 1) -> None:
        playing[:] = [p for p in playing if p.poll() is None]
        if len(playing) >= MAX_PLAYING:
            return  # typing faster than clicks finish: drop one, don't pile up
        try:
            p = player()
        except OSError as e:
            print(f"dots-keysounds: can't start pw-cat: {e}", file=sys.stderr)
            return
        playing.append(p)
        pipe = p.stdin
        if pipe is None:
            return
        try:
            # a few KB, far below the pipe buffer, so this never blocks
            pipe.write(b"".join(rng.choice(clicks) for _ in range(count)))
        except OSError:
            pass  # pw-cat already gone: this click is lost, the next one starts fresh
        finally:
            try:
                pipe.close()  # EOF: pw-cat drains and exits
            except OSError:
                pass

    if argv[1:] == ["--test"]:
        for _ in range(6):
            play()
            time.sleep(0.12)
        for p in playing:
            p.wait(timeout=5)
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
                    play(min(len(data), 4))  # a burst is at most a few clicks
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

"""Media utilities: ffmpeg palette GIF converter and clipboard URL player/downloader."""

from __future__ import annotations

import getopt
import os
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import run_cmd, spawn_detached, which

GIF_USAGE = "usage: dots-gif <video> [-s start] [-t seconds] [-f fps] [-w width] [-o out.gif]"
CLIP_USAGE = "usage: dots-media-clip [play|download]"


@dataclass(frozen=True, slots=True)
class GifHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class GifErrorCmd:
    message: str
    kind: Literal["error"] = "error"


@dataclass(frozen=True, slots=True)
class GifConvertCmd:
    in_file: str
    out_file: str
    start: str
    duration: str
    fps: int
    width: int
    kind: Literal["convert"] = "convert"


type GifCommand = GifHelpCmd | GifErrorCmd | GifConvertCmd


@dataclass(frozen=True, slots=True)
class ClipActionCmd:
    action: Literal["play", "download", "help"]
    kind: Literal["known"] = "known"


@dataclass(frozen=True, slots=True)
class ClipUnknownCmd:
    raw: str
    kind: Literal["unknown"] = "unknown"


type ClipCommand = ClipActionCmd | ClipUnknownCmd


def _default_gif_out(in_arg: str) -> str:
    stem, dot, ext = in_arg.rpartition(".")
    if dot and "/" not in ext and stem and not stem.endswith("/"):
        return f"{stem}.gif"
    return f"{in_arg}.gif"


def _parse_pos_int(raw: str) -> int | None:
    if not raw.isdigit():
        return None
    val = int(raw)
    return val if val > 0 else None


def _apply_gif_opts(
    opts: list[tuple[str, str]],
    default_out: str,
) -> tuple[str, str, str, str, str]:
    values: dict[str, str] = {"-s": "", "-t": "", "-f": "15", "-w": "720", "-o": default_out}
    for flag, val in opts:
        values[flag] = val
    return values["-s"], values["-t"], values["-f"], values["-w"], values["-o"]


def _build_gif_cmd(in_arg: str, opts: list[tuple[str, str]]) -> GifCommand:
    start, dur, fps_raw, width_raw, out_arg = _apply_gif_opts(opts, _default_gif_out(in_arg))
    if Path(out_arg).resolve() == Path(in_arg).resolve():
        return GifErrorCmd(f"dots-gif: refusing to overwrite the input ({in_arg}); pass -o")
    fps = _parse_pos_int(fps_raw)
    width = _parse_pos_int(width_raw)
    if fps is None or width is None:
        return GifErrorCmd(GIF_USAGE)
    return GifConvertCmd(in_file=in_arg, out_file=out_arg, start=start, duration=dur, fps=fps, width=width)


def _parse_gif(argv: list[str]) -> GifCommand:
    if argv and argv[0] in ("-h", "--help"):
        return GifHelpCmd()
    if not argv or not Path(argv[0]).is_file():
        return GifErrorCmd(f"dots-gif: no such file: {argv[0]}" if argv else GIF_USAGE)
    try:
        opts, _ = getopt.getopt(argv[1:], "s:t:f:w:o:")
    except getopt.GetoptError:
        return GifErrorCmd(GIF_USAGE)
    return _build_gif_cmd(argv[0], opts)


def _human_file_size(path: str) -> str:
    if which("du") is not None:
        res = run_cmd(["du", "-h", "--", path], check=False)
        if res.code == 0 and res.stdout:
            return res.stdout.split("\t", 1)[0].strip()
    size = float(Path(path).stat().st_size)
    for unit in ("B", "K", "M", "G"):
        if size < 1024.0 or unit == "G":
            return f"{int(size)}{unit}" if unit == "B" else f"{size:.1f}{unit}"
        size /= 1024.0
    return "0B"


def _convert_gif(cfg: GifConvertCmd) -> int:
    trim: list[str] = []
    if cfg.start:
        trim.extend(["-ss", cfg.start])
    if cfg.duration:
        trim.extend(["-t", cfg.duration])
    filters = f"fps={cfg.fps},scale={cfg.width}:-1:flags=lanczos"
    safe = ["-protocol_whitelist", "file"]
    with tempfile.TemporaryDirectory() as tmp_dir:
        palette = f"{tmp_dir}/palette.png"
        pass1 = [
            "ffmpeg", "-v", "error", "-stats", *trim, *safe, "-i", f"file:{cfg.in_file}",
            "-vf", f"{filters},palettegen=stats_mode=diff", "-y", f"file:{palette}",
        ]
        res1 = subprocess.run(pass1, check=False)
        if res1.returncode != 0:
            return res1.returncode
        lavfi = f"{filters} [x]; [x][1:v] paletteuse=dither=sierra2_4a:diff_mode=rectangle"
        pass2 = [
            "ffmpeg", "-v", "error", "-stats", *trim, *safe, "-i", f"file:{cfg.in_file}",
            *safe, "-i", f"file:{palette}", "-lavfi", lavfi, "-loop", "0", "-y",
            f"file:{cfg.out_file}",
        ]
        res2 = subprocess.run(pass2, check=False)
        if res2.returncode != 0:
            return res2.returncode
    print(f"{cfg.out_file} ({_human_file_size(cfg.out_file)})")
    return 0


def run_gif(argv: list[str]) -> int:
    cmd = _parse_gif(argv)
    match cmd:
        case GifHelpCmd():
            print(GIF_USAGE)
            return 0
        case GifErrorCmd(message=message):
            print(message, file=sys.stderr)
            return 1
        case GifConvertCmd():
            return _convert_gif(cmd)
        case _ as unreachable:
            assert_never(unreachable)


def _notify_media(summary: str, body: str, *, critical: bool = False) -> None:
    if which("notify-send") is None:
        return
    cmd = ["notify-send", "-a", "dots-media"]
    if critical:
        cmd.extend(["-u", "critical"])
    cmd.extend(["--", summary, body])
    subprocess.run(cmd, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def _clipboard_http_url() -> str:
    res = run_cmd(["wl-paste", "--no-newline"], check=False)
    raw = res.stdout if res.code == 0 else ""
    first_line = raw.split("\n", 1)[0]
    return first_line if first_line.startswith(("http://", "https://")) else ""


def _videos_downloads_dir() -> Path:
    base = ""
    if which("xdg-user-dir") is not None:
        res = run_cmd(["xdg-user-dir", "VIDEOS"], check=False)
        base = res.stdout.strip() if res.code == 0 else ""
    root = Path(base) if base else (Path.home() / "Videos")
    target = root / "Downloads"
    target.mkdir(parents=True, exist_ok=True)
    return target


def _run_yt_dlp(url: str, dl_dir: Path) -> None:
    try:
        yt_cmd = [
            "yt-dlp", "--no-playlist", "-P", str(dl_dir),
            "-o", "%(title).150B [%(id)s].%(ext)s", "--", url,
        ]
        ok = subprocess.run(yt_cmd, check=False).returncode == 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    msg = f"saved to {dl_dir}" if ok else f"download failed: {url}"
    _notify_media("yt-dlp", msg, critical=not ok)


def _spawn_download_worker(url: str, dl_dir: Path) -> None:
    pid = os.fork()
    if pid != 0:
        os.waitpid(pid, 0)
        return
    os.setsid()
    if os.fork() != 0:
        os._exit(0)
    devnull = os.open(os.devnull, os.O_RDWR)
    for target_fd in (0, 1, 2):
        os.dup2(devnull, target_fd)
    if devnull > 2:
        os.close(devnull)
    try:
        _run_yt_dlp(url, dl_dir)
    finally:
        os._exit(0)


def _parse_clip(argv: list[str]) -> ClipCommand:
    raw = argv[0] if argv else "play"
    table: dict[str, ClipCommand] = {
        "-h": ClipActionCmd(action="help"),
        "--help": ClipActionCmd(action="help"),
        "play": ClipActionCmd(action="play"),
        "download": ClipActionCmd(action="download"),
    }
    return table.get(raw, ClipUnknownCmd(raw=raw))


def _dispatch_clip(action: Literal["play", "download", "help"], url: str) -> int:
    if action == "play":
        _notify_media("mpv", url)
        spawn_detached(["mpv", "--force-window=immediate", "--", url])
    elif action == "download":
        dl_dir = _videos_downloads_dir()
        _notify_media("yt-dlp", f"downloading {url}")
        _spawn_download_worker(url, dl_dir)
    return 0


def run_media_clip(argv: list[str]) -> int:
    cmd = _parse_clip(argv)
    if isinstance(cmd, ClipActionCmd) and cmd.action == "help":
        print(CLIP_USAGE)
        return 0
    url = _clipboard_http_url()
    if not url:
        _notify_media("Media", "clipboard has no http(s) URL", critical=True)
        return 1
    match cmd:
        case ClipActionCmd(action=action):
            return _dispatch_clip(action, url)
        case ClipUnknownCmd(raw=raw):
            _notify_media("Media", f"unknown mode: {raw}", critical=True)
            return 2
        case _ as unreachable:
            assert_never(unreachable)

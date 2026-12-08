"""Desktop and microphone song recognition via PipeWire + songrec (port of scripts/dots-songrec.sh)."""

from __future__ import annotations

from datetime import datetime
import json
import os
import signal
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import CmdSpec, JsonValue, parse_json, run_cmd, which, xdg_state_home

USAGE = "usage: dots-songrec [desktop|mic|history [n]]"
SYNC_HINT = "string:x-canonical-private-synchronous:dots-songrec"

type AudioSourceKind = Literal["desktop", "mic"]


@dataclass(frozen=True, slots=True)
class ListenCmd:
    source: AudioSourceKind
    kind: Literal["listen"] = "listen"


@dataclass(frozen=True, slots=True)
class HistoryCmd:
    limit: int
    kind: Literal["history"] = "history"


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class InvalidCmd:
    kind: Literal["invalid"] = "invalid"


type SongrecCommand = ListenCmd | HistoryCmd | HelpCmd | InvalidCmd


@dataclass(frozen=True, slots=True)
class RecognizedTrack:
    title: str
    artist: str
    url: str


def _escape_markup(text: str) -> str:
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _notify(
    summary: str,
    body: str,
    *,
    urgency: Literal["normal", "critical"] = "normal",
    timeout_ms: int = 0,
) -> None:
    if which("notify-send") is None:
        return
    cmd = ["notify-send", "-a", "dots-songrec", "-h", SYNC_HINT]
    if urgency == "critical":
        cmd.extend(["-u", "critical"])
    if timeout_ms > 0:
        cmd.extend(["-t", str(timeout_ms)])
    cmd.extend(["--", summary, body])
    subprocess.run(cmd, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def _wpctl_node_name(endpoint: Literal["@DEFAULT_AUDIO_SINK@", "@DEFAULT_AUDIO_SOURCE@"]) -> str:
    res = run_cmd(["wpctl", "inspect", endpoint], check=False)
    if res.code != 0:
        return ""
    for line in res.stdout.splitlines():
        if "node.name = " in line:
            parts = line.split('"')
            return parts[1] if len(parts) >= 2 else ""
    return ""


def _record_seconds() -> int:
    raw = os.environ.get("DOTS_SONGREC_SECONDS") or "10"
    try:
        val = int(raw)
    except ValueError:
        return 10
    return val if val > 0 else 10


def _record_wav(cmd: list[str], seconds: int) -> None:
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    try:
        proc.wait(timeout=seconds)
    except subprocess.TimeoutExpired:
        proc.send_signal(signal.SIGINT)
        try:
            proc.wait(timeout=3.0)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def _capture_source(source: AudioSourceKind, wav_path: Path, seconds: int) -> bool:
    if source == "mic":
        target = _wpctl_node_name("@DEFAULT_AUDIO_SOURCE@")
        if not target:
            _notify("Song recognition", "no microphone found", urgency="critical")
            return False
        _notify("Listening", f"microphone, {seconds}s", timeout_ms=seconds * 1000)
        _record_wav(["pw-record", "--target", target, str(wav_path)], seconds)
        return True
    target = _wpctl_node_name("@DEFAULT_AUDIO_SINK@")
    if not target:
        _notify("Song recognition", "no audio output found", urgency="critical")
        return False
    _notify("Listening", f"desktop audio, {seconds}s", timeout_ms=seconds * 1000)
    rec_cmd = [
        "pw-record",
        "--target",
        target,
        "-P",
        "{ stream.capture.sink = true }",
        str(wav_path),
    ]
    _record_wav(rec_cmd, seconds)
    return True


def _parse_songrec_json(raw: str) -> RecognizedTrack | None:
    try:
        parsed: JsonValue = parse_json(raw)
    except json.JSONDecodeError:
        return None
    if not isinstance(parsed, dict):
        return None
    track = parsed.get("track")
    if not isinstance(track, dict):
        return RecognizedTrack(title="", artist="", url="")
    title_val = track.get("title")
    artist_val = track.get("subtitle")
    url_val = track.get("url")
    return RecognizedTrack(
        title=title_val if isinstance(title_val, str) else "",
        artist=artist_val if isinstance(artist_val, str) else "",
        url=url_val if isinstance(url_val, str) else "",
    )


def _recognize_wav(wav_path: Path) -> RecognizedTrack | None:
    try:
        res = run_cmd(
            ["songrec", "audio-file-to-recognized-song", str(wav_path)],
            check=False,
            spec=CmdSpec(timeout=30.0),
        )
    except subprocess.TimeoutExpired:
        return None
    if res.code != 0:
        return None
    return _parse_songrec_json(res.stdout)


def _record_match(history_file: Path, track: RecognizedTrack) -> None:
    history_file.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    stamp = datetime.now().astimezone().isoformat(timespec="seconds")
    line = f"{stamp}\t{track.artist}\t{track.title}\t{track.url}\n".encode()
    fd = os.open(history_file, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(fd, "wb") as fh:
        fh.write(line)
    run_cmd(["wl-copy"], check=False, spec=CmdSpec(input_text=f"{track.artist} - {track.title}"))
    print(f"{track.artist} - {track.title}\n{track.url}")
    _notify(_escape_markup(track.title), f"{_escape_markup(track.artist)}  (copied)")


def _finish_recognition(track: RecognizedTrack | None, history_file: Path) -> int:
    if track is None:
        _notify("Song recognition", "songrec failed (network?)", urgency="critical")
        return 1
    if not track.title:
        _notify("Song recognition", "no match")
        return 2
    _record_match(history_file, track)
    return 0


def _listen(source: AudioSourceKind, history_file: Path) -> int:
    run_base = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
    fd, tmp_name = tempfile.mkstemp(dir=run_base, prefix="dots-songrec.", suffix=".wav")
    os.close(fd)
    wav_path = Path(tmp_name)
    try:
        if not _capture_source(source, wav_path, _record_seconds()):
            return 1
        if not wav_path.is_file() or wav_path.stat().st_size == 0:
            _notify("Song recognition", "nothing was recorded", urgency="critical")
            return 1
        track = _recognize_wav(wav_path)
    finally:
        wav_path.unlink(missing_ok=True)
    return _finish_recognition(track, history_file)


def _show_history(history_file: Path, limit: int) -> int:
    if not history_file.is_file() or limit <= 0:
        return 0
    rows: list[str] = []
    for raw_line in history_file.read_text(encoding="utf-8", errors="replace").splitlines():
        cols = raw_line.split("\t")
        ts = cols[0][:16] if cols else ""
        artist = cols[1] if len(cols) > 1 else ""
        title = cols[2] if len(cols) > 2 else ""
        rows.append(f"{ts}  {artist} - {title}")
    for formatted in rows[-limit:]:
        print(formatted)
    return 0


def _parse_command(argv: list[str]) -> SongrecCommand:
    first = argv[0] if argv else ""
    simple: dict[str, SongrecCommand] = {
        "": ListenCmd(source="desktop"),
        "desktop": ListenCmd(source="desktop"),
        "mic": ListenCmd(source="mic"),
        "-h": HelpCmd(),
        "--help": HelpCmd(),
    }
    if first in simple:
        return simple[first]
    if first == "history":
        raw_n = argv[1] if len(argv) > 1 else "20"
        return HistoryCmd(limit=int(raw_n)) if raw_n.isdigit() else InvalidCmd()
    return InvalidCmd()


def run_songrec(argv: list[str]) -> int:
    cmd = _parse_command(argv)
    history_file = xdg_state_home() / "dots" / "songrec" / "history.tsv"
    match cmd:
        case ListenCmd(source=source):
            return _listen(source, history_file)
        case HistoryCmd(limit=limit):
            return _show_history(history_file, limit)
        case HelpCmd():
            print(USAGE)
            return 0
        case InvalidCmd():
            print(USAGE, file=sys.stderr)
            return 1
        case _ as unreachable:
            assert_never(unreachable)

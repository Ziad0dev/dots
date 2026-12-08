"""Shared typed primitives for dots_cli subcommands."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import NoReturn

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None


class CliError(Exception):
    """Expected CLI failure with an explicit exit code and stderr message."""

    def __init__(self, message: str, code: int = 1) -> None:
        super().__init__(message)
        self.message = message
        self.code = code


@dataclass(frozen=True, slots=True)
class CmdSpec:
    """Optional execution knobs for run_cmd (keeps parameter count <= 5)."""

    input_text: str | None = None
    cwd: Path | None = None
    env: Mapping[str, str] | None = None
    timeout: float | None = None


@dataclass(frozen=True, slots=True)
class CmdResult:
    """Captured result of an external subprocess invocation."""

    code: int
    stdout: str
    stderr: str


def die(message: str, code: int = 1) -> NoReturn:
    """Abort the current subcommand with an error message and exit code."""
    raise CliError(message, code)


def which(program: str) -> str | None:
    """Locate an executable on PATH."""
    return shutil.which(program)


def require_cmd(program: str) -> str:
    """Locate an executable on PATH or abort cleanly."""
    found = shutil.which(program)
    if found is None:
        die(f"missing required command: {program}", code=127)
    return found


def run_cmd(
    cmd: Sequence[str],
    *,
    check: bool = True,
    capture: bool = True,
    spec: CmdSpec | None = None,
) -> CmdResult:
    """Run an external command without a shell."""
    opts = spec or CmdSpec()
    merged_env = dict(os.environ, **opts.env) if opts.env is not None else None
    proc = subprocess.run(
        list(cmd),
        input=opts.input_text,
        cwd=opts.cwd,
        env=merged_env,
        timeout=opts.timeout,
        capture_output=capture,
        text=True,
        check=False,
    )
    out = proc.stdout or ""
    err = proc.stderr or ""
    if check and proc.returncode != 0:
        detail = err.strip() or out.strip() or f"exit {proc.returncode}"
        die(f"{cmd[0]} failed: {detail}", code=proc.returncode or 1)
    return CmdResult(code=proc.returncode, stdout=out, stderr=err)


def spawn_detached(cmd: Sequence[str], *, cwd: Path | None = None) -> None:
    """Spawn a detached background process with stdio redirected to /dev/null."""
    subprocess.Popen(
        list(cmd),
        cwd=cwd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def exec_cmd(cmd: Sequence[str]) -> NoReturn:
    """Replace the current process with an external command."""
    argv = list(cmd)
    if not argv:
        die("exec_cmd called with empty argv", code=2)
    os.execvp(argv[0], argv)


def xdg_config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))


def xdg_state_home() -> Path:
    return Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state"))


def xdg_cache_home() -> Path:
    return Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))


def xdg_data_home() -> Path:
    return Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share"))


def runtime_dir() -> Path:
    raw = os.environ.get("XDG_RUNTIME_DIR")
    return Path(raw) if raw else Path(f"/run/user/{os.getuid()}")


def dots_dir() -> Path:
    raw = os.environ.get("DOTS_DIR") or os.environ.get("DOTS_REPO")
    return Path(raw) if raw else (Path.home() / "dots")


def atomic_write_bytes(path: Path, data: bytes, mode: int = 0o644) -> None:
    """Atomically write bytes to path via a sibling temporary file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(data)
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    except BaseException:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def atomic_write_text(path: Path, content: str, mode: int = 0o644) -> None:
    """Atomically write UTF-8 text to path."""
    atomic_write_bytes(path, content.encode("utf-8"), mode=mode)


def atomic_symlink(target: Path | str, link_path: Path) -> None:
    """Atomically create or replace a symlink at link_path pointing to target."""
    link_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=link_path.parent, prefix=f".{link_path.name}.", suffix=".lnk")
    os.close(fd)
    os.unlink(tmp_name)
    os.symlink(str(target), tmp_name)
    try:
        os.replace(tmp_name, link_path)
    except BaseException:
        if os.path.lexists(tmp_name):
            os.unlink(tmp_name)
        raise


def parse_json(raw: str) -> JsonValue:
    """Parse JSON text into a strictly typed recursive JsonValue."""
    val: JsonValue = json.loads(raw)
    return val


def dump_json(data: JsonValue, *, indent: int | None = 2) -> str:
    """Serialize a JsonValue to a JSON string."""
    return json.dumps(data, indent=indent, sort_keys=True)


@dataclass(frozen=True, slots=True)
class NotifyOpts:
    urgency: str = "normal"
    icon: str = ""
    app_name: str = "dots"
    expire_ms: int = 0


def notify(summary: str, body: str = "", *, opts: NotifyOpts | None = None) -> None:
    """Send a desktop notification via notify-send if available."""
    if shutil.which("notify-send") is None:
        return
    cfg = opts or NotifyOpts()
    cmd = ["notify-send", "-a", cfg.app_name, "-u", cfg.urgency]
    if cfg.icon:
        cmd.extend(["-i", cfg.icon])
    if cfg.expire_ms > 0:
        cmd.extend(["-t", str(cfg.expire_ms)])
    cmd.append("--")
    cmd.append(summary)
    if body:
        cmd.append(body)
    subprocess.run(cmd, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

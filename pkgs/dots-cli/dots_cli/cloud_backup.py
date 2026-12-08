"""Offsite non-sensitive media backup via rclone (ports scripts/dots-cloud-backup.sh)."""

from __future__ import annotations

import fcntl
import json
import os
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .cloud_backup_oauth import (
    has_custom_client_id,
    has_sops_files,
    is_nonempty_readable,
    prompt_creds,
    read_creds_from_files,
    read_creds_from_json,
    update_rclone_oauth,
)
from .common import CliError, CmdSpec, JsonValue, die, parse_json, run_cmd, xdg_config_home, xdg_state_home

GIB = 1073741824
USAGE = "usage: dots-cloud-backup [run|dry-run|status|set-client [client_secret.json]]"
DEFAULT_SOURCES: tuple[str, ...] = (
    "/mnt/media/music", "/mnt/media/playlists", "/mnt/media/wallpapers", "/mnt/media/books",
    "/mnt/media/bookD", "/mnt/media/callib", "/mnt/media/papers", "/mnt/media/images",
)
RCLONE_EXCLUDES: tuple[str, ...] = (
    "--exclude", "*.part", "--exclude", "*.tmp", "--exclude", "*.aria2", "--exclude", "*.bak",
    "--exclude", ".Trash-*/**", "--exclude", "Thumbs.db", "--exclude", ".DS_Store",
)


@dataclass(frozen=True, slots=True)
class CloudConfig:
    remote: str
    dest: str
    bwlimit: str
    min_free_gib: int
    rclone_conf: Path
    client_id_file: Path
    client_secret_file: Path
    lock_file: Path
    sources: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class RunBackupCmd:
    kind: Literal["run"]
    dry: bool


@dataclass(frozen=True, slots=True)
class StatusCmd:
    kind: Literal["status"] = "status"


@dataclass(frozen=True, slots=True)
class SetClientCmd:
    kind: Literal["set-client"]
    json_file: str


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


type CloudCommand = RunBackupCmd | StatusCmd | SetClientCmd | HelpCmd


def _load_config() -> CloudConfig:
    raw_src = os.environ.get("DOTS_CLOUD_SOURCES")
    sources = tuple(s for s in raw_src.splitlines() if s.strip()) if raw_src is not None else DEFAULT_SOURCES
    raw_min = os.environ.get("DOTS_CLOUD_MIN_FREE_GIB", "250")
    rt_raw = os.environ.get("XDG_RUNTIME_DIR")
    lock_dir = Path(rt_raw) if rt_raw else (xdg_state_home() / "dots")
    id_default = "/run/secrets/rclone-gdrive-client-id"
    sec_default = "/run/secrets/rclone-gdrive-client-secret"
    return CloudConfig(
        remote=os.environ.get("DOTS_CLOUD_REMOTE") or "gdrive",
        dest=os.environ.get("DOTS_CLOUD_DEST") or "dots-backup",
        bwlimit=os.environ.get("DOTS_CLOUD_BWLIMIT") or "20M",
        min_free_gib=int(raw_min) if raw_min.isdigit() else 0,
        rclone_conf=xdg_config_home() / "rclone" / "rclone.conf",
        client_id_file=Path(os.environ.get("DOTS_CLOUD_CLIENT_ID_FILE") or id_default),
        client_secret_file=Path(os.environ.get("DOTS_CLOUD_CLIENT_SECRET_FILE") or sec_default),
        lock_file=lock_dir / "cloud-backup.lock",
        sources=sources,
    )


def _parse_command(argv: list[str]) -> CloudCommand:
    sub = argv[0] if argv else "run"
    simple: dict[str, CloudCommand] = {
        "run": RunBackupCmd(kind="run", dry=False),
        "dry-run": RunBackupCmd(kind="run", dry=True),
        "status": StatusCmd(),
        "-h": HelpCmd(),
        "--help": HelpCmd(),
        "help": HelpCmd(),
    }
    if sub in simple:
        return simple[sub]
    if sub == "set-client":
        return SetClientCmd(kind="set-client", json_file=argv[1] if len(argv) > 1 else "")
    return die(f"unknown command: {sub} (expected run, dry-run, status, or set-client)")


def _remote_listed(remote: str) -> bool:
    res = run_cmd(["rclone", "listremotes"], check=False)
    return res.code == 0 and f"{remote}:" in res.stdout.splitlines()


def _has_configured_remote(cfg: CloudConfig) -> bool:
    return is_nonempty_readable(cfg.rclone_conf) and _remote_listed(cfg.remote)


def _require_remote(cfg: CloudConfig) -> None:
    if not is_nonempty_readable(cfg.rclone_conf):
        die(f"no rclone config at {cfg.rclone_conf} — run: rclone config (create a '{cfg.remote}' remote)")
    if not _remote_listed(cfg.remote):
        die(f"rclone remote '{cfg.remote}:' not found — run: rclone config")


def _sync_sops_client(cfg: CloudConfig) -> None:
    if has_sops_files(cfg.client_id_file, cfg.client_secret_file) and _has_configured_remote(cfg):
        creds = read_creds_from_files(cfg.client_id_file, cfg.client_secret_file)
        update_rclone_oauth(cfg.rclone_conf, cfg.remote, creds)


def _query_free_bytes(remote: str) -> int | None:
    res = run_cmd(["rclone", "about", "--json", f"{remote}:"], check=False, spec=CmdSpec(timeout=60.0))
    parsed: JsonValue = None
    if res.code == 0:
        try:
            parsed = parse_json(res.stdout)
        except json.JSONDecodeError:
            parsed = None
    free = parsed.get("free") if isinstance(parsed, dict) else None
    return free if (isinstance(free, int) and not isinstance(free, bool) and free >= 0) else None


def _check_quota(cfg: CloudConfig) -> bool:
    if cfg.min_free_gib <= 0:
        return True
    free = _query_free_bytes(cfg.remote)
    if free is not None and free < cfg.min_free_gib * GIB:
        print(
            f"dots-cloud-backup: remote {cfg.remote}: has {free // GIB} GiB free"
            f" (< {cfg.min_free_gib} GiB reserve); stopping",
            file=sys.stderr,
        )
        return False
    return True


def _probe_remote(remote: str) -> None:
    res = run_cmd(["rclone", "lsd", "--max-depth", "1", f"{remote}:"], check=False)
    if res.code == 0:
        return
    probe_err = (res.stderr or res.stdout).rstrip("\n")
    if probe_err:
        print(probe_err, file=sys.stderr)
    if "SERVICE_DISABLED" in probe_err or "accessNotConfigured" in probe_err:
        die("Google Drive API is disabled on this OAuth project — enable it via the URL above, then retry")
    if any(tok in probe_err for tok in ("unauthorized_client", "invalid_grant", "couldn't fetch token")):
        die(f"OAuth token rejected for '{remote}:' — run: dots-cloud-backup set-client")
    die(f"cannot reach '{remote}:' (check network/API status, or run: dots-cloud-backup set-client)")


def _copy_one_source(cfg: CloudConfig, src: str, common_flags: list[str]) -> bool:
    if src.startswith("/mnt/media/") and not os.path.ismount("/mnt/media"):
        print(f"dots-cloud-backup: /mnt/media is not mounted; skipping {src}", file=sys.stderr)
        return True
    src_path = Path(src)
    if not src_path.is_dir():
        print(f"dots-cloud-backup: missing source {src}; skipping", file=sys.stderr)
        return True
    name = src_path.name
    print(f">> {src} -> {cfg.remote}:{cfg.dest}/{name}", flush=True)
    cmd = ["rclone", "copy", *common_flags, "--", src, f"{cfg.remote}:{cfg.dest}/{name}"]
    return subprocess.run(cmd, check=False).returncode == 0


def _copy_all_sources(cfg: CloudConfig, *, dry: bool) -> int:
    flags = [
        "--use-mmap", "--max-backlog", "10000", "--transfers", "4", "--checkers", "8",
        "--bwlimit", cfg.bwlimit, "--drive-stop-on-upload-limit",
        "--stats-one-line", "--stats", "30s", *RCLONE_EXCLUDES,
    ]
    if dry:
        flags.extend(["--dry-run", "-v"])
    rc = 0
    for src in cfg.sources:
        if not _check_quota(cfg):
            break
        if not _copy_one_source(cfg, src, flags):
            rc = 1
    return rc


def _cmd_run(cfg: CloudConfig, *, dry: bool) -> int:
    _require_remote(cfg)
    cfg.lock_file.parent.mkdir(parents=True, exist_ok=True)
    with cfg.lock_file.open("wb") as lock_fh:
        try:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("dots-cloud-backup: another run is already active", file=sys.stderr)
            return 0
        _sync_sops_client(cfg)
        if not has_custom_client_id(cfg.remote):
            print(
                f"dots-cloud-backup: warning: remote '{cfg.remote}:' uses rclone's shared"
                " client_id — add rclone-gdrive-client-{id,secret} to sops or run:"
                " dots-cloud-backup set-client [client_secret.json]",
                file=sys.stderr,
            )
        _probe_remote(cfg.remote)
        return _copy_all_sources(cfg, dry=dry)


def _cmd_set_client(cfg: CloudConfig, json_file: str) -> int:
    _require_remote(cfg)
    if json_file:
        creds = read_creds_from_json(Path(json_file))
    elif has_sops_files(cfg.client_id_file, cfg.client_secret_file):
        creds = read_creds_from_files(cfg.client_id_file, cfg.client_secret_file)
    else:
        creds = prompt_creds()
    update_rclone_oauth(cfg.rclone_conf, cfg.remote, creds)
    run_cmd(["rclone", "config", "update", cfg.remote, "token", "", "--non-interactive"], check=False)
    print(f"Updated [{cfg.remote}] OAuth client_id/client_secret in {cfg.rclone_conf}.")
    print(f"Re-authorizing {cfg.remote}: with the new OAuth client...", flush=True)
    return subprocess.run(["rclone", "config", "reconnect", f"{cfg.remote}:"], check=False).returncode


def _print_oauth_status(cfg: CloudConfig) -> None:
    if has_sops_files(cfg.client_id_file, cfg.client_secret_file):
        print("oauth client: custom (sops)")
    elif has_custom_client_id(cfg.remote):
        print("oauth client: custom")
    else:
        print(
            "oauth client: shared (deprecated — add rclone-gdrive-client-{id,secret}"
            " to sops or run: dots-cloud-backup set-client [client_secret.json])"
        )


def _cmd_status(cfg: CloudConfig) -> int:
    print(f"remote: {cfg.remote}:{cfg.dest} (bwlimit {cfg.bwlimit})")
    if _has_configured_remote(cfg):
        _sync_sops_client(cfg)
        _print_oauth_status(cfg)
        sys.stdout.flush()
        subprocess.run(["rclone", "about", f"{cfg.remote}:"], check=False)
    else:
        print(f'status: not configured yet (run: rclone config and add remote "{cfg.remote}")')
    print("\nsources:")
    for src in cfg.sources:
        if Path(src).is_dir():
            res = run_cmd(["du", "-sh", "--", src], check=False)
            print(res.stdout.rstrip("\n") if res.code == 0 else f"  {src} (unreadable)")
        else:
            print(f"  {src} (missing)")
    return 0


def _dispatch(cfg: CloudConfig, cmd: CloudCommand) -> int:
    match cmd:
        case RunBackupCmd(dry=dry):
            return _cmd_run(cfg, dry=dry)
        case StatusCmd():
            return _cmd_status(cfg)
        case SetClientCmd(json_file=json_file):
            return _cmd_set_client(cfg, json_file)
        case HelpCmd():
            print(USAGE)
            return 0
        case _ as unreachable:
            assert_never(unreachable)


def run_cloud_backup(argv: list[str]) -> int:
    """Entrypoint for dots-cloud-backup."""
    try:
        return _dispatch(_load_config(), _parse_command(argv))
    except CliError as err:
        if err.message:
            print(f"dots-cloud-backup: {err.message}", file=sys.stderr)
        return err.code

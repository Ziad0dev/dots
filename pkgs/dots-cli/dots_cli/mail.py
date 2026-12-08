"""Local-first terminal email helper (ports scripts/dots-mail.sh)."""

from __future__ import annotations

import fcntl
import os
import re
import subprocess
import sys
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import CliError, NotifyOpts, atomic_write_text, exec_cmd, notify, run_cmd, xdg_config_home
from .mail_templates import (
    AERC_ACCOUNTS_TEMPLATE,
    MAIL_USAGE,
    MBSYNCRC_TEMPLATE,
    MSMTPRC_TEMPLATE,
    render_next_steps,
    render_notmuch_config,
)

ACCOUNTS: tuple[str, ...] = ("gmail", "proton", "custom")
CHANNEL_RE = re.compile(r"^[ \t]*Channel[ \t]+", re.MULTILINE)

type MailAction = Literal["init", "sync", "status", "open", "help"]


@dataclass(frozen=True, slots=True)
class MailPaths:
    cfg_dir: Path
    maildir: Path
    lock_file: Path


@dataclass(frozen=True, slots=True)
class ActionCmd:
    kind: Literal["action"]
    action: MailAction


@dataclass(frozen=True, slots=True)
class UnknownCmd:
    kind: Literal["unknown"] = "unknown"


type MailCommand = ActionCmd | UnknownCmd


def _load_paths() -> MailPaths:
    rt_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
    return MailPaths(
        cfg_dir=xdg_config_home() / "dots-local" / "mail",
        maildir=Path.home() / "Maildir",
        lock_file=rt_dir / "dots-mail-sync.lock",
    )


def _parse_command(argv: list[str]) -> MailCommand:
    sub = argv[0] if argv else "help"
    table: dict[str, MailAction] = {
        "init": "init",
        "sync": "sync",
        "status": "status",
        "open": "open",
        "-h": "help",
        "--help": "help",
        "help": "help",
    }
    action = table.get(sub)
    return ActionCmd(kind="action", action=action) if action is not None else UnknownCmd()


def _write_if_missing(path: Path, content: str) -> None:
    if path.exists() or path.is_symlink():
        print(f"dots-mail: keeping existing {path}")
        return
    atomic_write_text(path, content, mode=0o600)
    print(f"dots-mail: created {path}")


def _cmd_init(paths: MailPaths) -> int:
    paths.cfg_dir.mkdir(parents=True, exist_ok=True)
    for acct in ACCOUNTS:
        (paths.maildir / acct).mkdir(parents=True, exist_ok=True)
    os.chmod(paths.cfg_dir, 0o700)
    os.chmod(paths.maildir, 0o700)
    _write_if_missing(paths.cfg_dir / "mbsyncrc", MBSYNCRC_TEMPLATE)
    _write_if_missing(paths.cfg_dir / "msmtprc", MSMTPRC_TEMPLATE)
    _write_if_missing(paths.cfg_dir / "aerc-accounts.conf", AERC_ACCOUNTS_TEMPLATE)
    _write_if_missing(paths.cfg_dir / "notmuch-config", render_notmuch_config(paths.maildir))
    print(render_next_steps(paths.cfg_dir))
    return 0


def _notmuch_count(query: str) -> int:
    res = run_cmd(["notmuch", "count", query], check=False)
    raw = res.stdout.strip()
    return int(raw) if res.code == 0 and raw.isdigit() else 0


def _index_and_notify(paths: MailPaths, before: int) -> None:
    if not (paths.cfg_dir / "notmuch-config").is_file():
        return
    run_cmd(["notmuch", "new", "--quiet"], check=False)
    after = _notmuch_count("tag:unread")
    diff = after - before
    if diff > 0:
        notify(
            "New mail",
            f"{diff} new unread message(s) ({after} total)",
            opts=NotifyOpts(app_name="dots-mail", icon="mail-unread"),
        )


def _cmd_sync(paths: MailPaths) -> int:
    mbsyncrc = paths.cfg_dir / "mbsyncrc"
    if not mbsyncrc.is_file() or mbsyncrc.stat().st_size == 0:
        print(f"dots-mail: {mbsyncrc} not configured — run: dots-mail init", file=sys.stderr)
        return 1
    if not CHANNEL_RE.search(mbsyncrc.read_text(encoding="utf-8")):
        return 0
    paths.lock_file.parent.mkdir(parents=True, exist_ok=True)
    with paths.lock_file.open("wb") as lock_fh:
        try:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        has_db = (paths.cfg_dir / "notmuch-config").is_file() and (paths.maildir / ".notmuch").is_dir()
        before = _notmuch_count("tag:unread") if has_db else 0
        rc = subprocess.run(["mbsync", "-c", str(mbsyncrc), "-a"], check=False).returncode
        if rc == 0:
            _index_and_notify(paths, before)
        return rc


def _unit_state(unit: str) -> str:
    res = run_cmd(["systemctl", "--user", "is-active", unit], check=False)
    state = res.stdout.strip()
    return state if state else "inactive"


def _cmd_status(paths: MailPaths) -> int:
    print(f"protonmail-bridge: {_unit_state('protonmail-bridge.service')}")
    print(f"sync timer:        {_unit_state('dots-mail-sync.timer')}")
    if not (paths.maildir / ".notmuch").is_dir():
        print("notmuch database not initialized yet (run: dots-mail init && dots-mail sync)")
        return 0
    print(f"unread total:      {_notmuch_count('tag:unread')}")
    for acct in ACCOUNTS:
        if (paths.maildir / acct).is_dir():
            cnt = _notmuch_count(f"path:{acct}/** and tag:unread")
            label = f"{acct}:"
            print(f"  {label:<16s} {cnt} unread")
    return 0


def _cmd_open(_paths: MailPaths) -> int:
    exec_cmd(["aerc"])


def _cmd_help(_paths: MailPaths) -> int:
    print(MAIL_USAGE)
    return 0


DISPATCH: dict[MailAction, Callable[[MailPaths], int]] = {
    "init": _cmd_init,
    "sync": _cmd_sync,
    "status": _cmd_status,
    "open": _cmd_open,
    "help": _cmd_help,
}


def run_mail(argv: list[str]) -> int:
    """Entrypoint for dots-mail."""
    try:
        paths = _load_paths()
        cmd = _parse_command(argv)
        match cmd:
            case ActionCmd(action=action):
                return DISPATCH[action](paths)
            case UnknownCmd():
                print(MAIL_USAGE, file=sys.stderr)
                return 2
            case _ as unreachable:
                assert_never(unreachable)
    except CliError as err:
        if err.message:
            print(f"dots-mail: {err.message}", file=sys.stderr)
        return err.code

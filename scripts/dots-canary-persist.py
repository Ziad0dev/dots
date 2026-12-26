#!/usr/bin/env python3
"""Persistence and Nix-store integrity checker for dots-canary (modules/canary.nix).

Scans user and system persistence locations for files not backed by /nix/store,
and verifies /nix/store is mounted read-only.
"""

from __future__ import annotations

import argparse
import contextlib
import json
import os
import sys
from pathlib import Path
from typing import TypedDict


class Finding(TypedDict):
    path: str
    kind: str
    detail: str
    ino: int
    mtime_ns: int
    target: str


USER_PERSIST_DIRS = (
    ".config/systemd/user",
    ".local/share/systemd/user",
    ".config/autostart",
    ".config/fish/conf.d",
)
USER_SHELL_FILES = (
    ".bashrc",
    ".bash_profile",
    ".profile",
    ".zshrc",
    ".config/fish/config.fish",
)
SYSTEM_UNIT_DIRS = ("/etc/systemd/system", "/etc/systemd/user")
SYSTEM_CRON_PATHS = (
    "/etc/crontab",
    "/etc/cron.d",
    "/etc/cron.daily",
    "/etc/cron.hourly",
    "/etc/cron.weekly",
    "/etc/cron.monthly",
)
LINGER_DIR = "/var/lib/systemd/linger"
STORE_PREFIX = "/nix/store/"


def _parse_allow_lines(lines: list[str], home: Path) -> set[str]:
    out: set[str] = set()
    for raw in lines:
        s = raw.strip()
        if s and not s.startswith("#"):
            out.add(str(home / s[2:]) if s.startswith("~/") else s)
    return out


def load_allowlist(home: Path, extra_paths: list[str]) -> set[str]:
    lines = os.environ.get("DOTS_CANARY_PERSIST_ALLOW", "").splitlines() + list(extra_paths)
    local_file = home / ".config/dots-local/canary-persist-allow"
    with contextlib.suppress(OSError):
        lines.extend(local_file.read_text(encoding="utf-8").splitlines())
    return _parse_allow_lines(lines, home)


def _is_store_backed_symlink(path: Path) -> tuple[bool, str]:
    try:
        os.readlink(path)
    except OSError:
        return (False, "")
    resolved = os.path.realpath(path)
    ok = resolved == "/dev/null" or resolved.startswith(STORE_PREFIX)
    return (ok, resolved)


def _check_symlink(path: Path, st: os.stat_result, allowed: set[str], findings: list[Finding], allowed_hits: list[str]) -> None:
    ok, target = _is_store_backed_symlink(path)
    if ok:
        return
    p_str = str(path)
    if p_str in allowed or target in allowed:
        allowed_hits.append(p_str)
        return
    findings.append({
        "path": p_str,
        "kind": "non-store-symlink",
        "detail": f"symlink points outside /nix/store -> {target}",
        "ino": st.st_ino,
        "mtime_ns": st.st_mtime_ns,
        "target": target,
    })


def _check_entry(path: Path, allowed: set[str], findings: list[Finding], allowed_hits: list[str]) -> None:
    try:
        st = path.lstat()
    except OSError:
        return
    if path.is_symlink():
        _check_symlink(path, st, allowed, findings, allowed_hits)
        return
    if path.is_dir():
        return
    p_str = str(path)
    if p_str in allowed:
        allowed_hits.append(p_str)
        return
    findings.append({
        "path": p_str,
        "kind": "regular-file",
        "detail": "regular file not managed by /nix/store",
        "ino": st.st_ino,
        "mtime_ns": st.st_mtime_ns,
        "target": "",
    })


def _walk_dir(root: Path, allowed: set[str], findings: list[Finding], allowed_hits: list[str]) -> None:
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        dp = Path(dirpath)
        kept: list[str] = []
        for d in dirnames:
            sub = dp / d
            if sub.is_symlink():
                _check_entry(sub, allowed, findings, allowed_hits)
            else:
                kept.append(d)
        dirnames[:] = kept
        for f in filenames:
            _check_entry(dp / f, allowed, findings, allowed_hits)


def _scan_dir(root: Path, allowed: set[str], findings: list[Finding], allowed_hits: list[str], checked: list[str]) -> None:
    checked.append(str(root))
    if not root.exists() and not root.is_symlink():
        return
    if root.is_symlink() or not root.is_dir():
        _check_entry(root, allowed, findings, allowed_hits)
        return
    _walk_dir(root, allowed, findings, allowed_hits)


def _check_linger(allowed: set[str], findings: list[Finding], allowed_hits: list[str], checked: list[str]) -> None:
    linger = Path(LINGER_DIR)
    checked.append(LINGER_DIR)
    try:
        entries = sorted(linger.iterdir()) if linger.is_dir() else []
    except OSError:
        return
    for entry in entries:
        p_str = str(entry)
        if p_str in allowed:
            allowed_hits.append(p_str)
            continue
        try:
            st = entry.lstat()
        except OSError:
            continue
        findings.append({
            "path": p_str,
            "kind": "systemd-linger",
            "detail": f"unexpected systemd linger enabled for {entry.name}",
            "ino": st.st_ino,
            "mtime_ns": st.st_mtime_ns,
            "target": "",
        })


def _check_nix_store_ro(findings: list[Finding], checked: list[str]) -> None:
    checked.append("/nix/store (ro mount)")
    try:
        mounts = Path("/proc/mounts").read_text(encoding="utf-8").splitlines()
    except OSError:
        return
    store_opts = [line.split()[3].split(",") for line in mounts if len(line.split()) >= 4 and line.split()[1] == "/nix/store"]
    if store_opts and not any("ro" in opts for opts in store_opts):
        findings.append({
            "path": "/nix/store",
            "kind": "writable-nix-store",
            "detail": "/nix/store is mounted read-write instead of read-only",
            "ino": 0,
            "mtime_ns": 0,
            "target": "rw",
        })


def _audit_user(home: Path, allowed: set[str], findings: list[Finding], allowed_hits: list[str], checked: list[str]) -> None:
    for rel in USER_PERSIST_DIRS:
        _scan_dir(home / rel, allowed, findings, allowed_hits, checked)
    for rel in USER_SHELL_FILES:
        p = home / rel
        checked.append(str(p))
        if p.exists() or p.is_symlink():
            _check_entry(p, allowed, findings, allowed_hits)


def _audit_system(allowed: set[str], findings: list[Finding], allowed_hits: list[str], checked: list[str]) -> None:
    for sys_dir in SYSTEM_UNIT_DIRS:
        _scan_dir(Path(sys_dir), allowed, findings, allowed_hits, checked)
    for cron_path in SYSTEM_CRON_PATHS:
        p = Path(cron_path)
        if p.exists() or p.is_symlink():
            _scan_dir(p, allowed, findings, allowed_hits, checked)
    _check_linger(allowed, findings, allowed_hits, checked)
    _check_nix_store_ro(findings, checked)


def run_audit(
    *,
    home: Path | None,
    include_user: bool,
    include_system: bool,
    extra_allow: list[str],
) -> tuple[list[Finding], list[str], list[str]]:
    findings: list[Finding] = []
    allowed_hits: list[str] = []
    checked: list[str] = []
    resolved_home = home if home is not None else Path.home()
    allowed = load_allowlist(resolved_home, extra_allow)
    if include_user:
        _audit_user(resolved_home, allowed, findings, allowed_hits, checked)
    if include_system:
        _audit_system(allowed, findings, allowed_hits, checked)
    return findings, sorted(set(allowed_hits)), checked


def _print_text_report(findings: list[Finding], allowed_hits: list[str]) -> None:
    if not findings:
        print("Persistence audit: clean (all checked entries are backed by /nix/store or allowlisted)")
    else:
        print(f"Persistence audit: {len(findings)} unexpected item(s) found:")
        for item in findings:
            print(f"  [{item['kind']}] {item['path']} — {item['detail']}")
        print(
            "\nReview these paths. To allowlist intentional local entries, add them to\n"
            "  ~/.config/dots-local/canary-persist-allow  (one path per line)\n"
            "or set dots.canary.allowedPersistencePaths in your NixOS config."
        )
    if allowed_hits:
        print(f"\nAllowlisted ({len(allowed_hits)}):")
        for p in allowed_hits:
            print(f"  {p}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Audit persistence paths for non-/nix/store entries.")
    parser.add_argument("--json", action="store_true", help="Emit JSON output.")
    parser.add_argument("--user-only", action="store_true", help="Check user paths only.")
    parser.add_argument("--system-only", action="store_true", help="Check system paths only.")
    parser.add_argument("--home", type=Path, default=None, help="Override $HOME.")
    parser.add_argument("--allow", action="append", default=[], help="Extra allowlisted path.")
    args = parser.parse_args(argv)

    findings, allowed_hits, checked = run_audit(
        home=args.home,
        include_user=not args.system_only,
        include_system=not args.user_only,
        extra_allow=args.allow,
    )
    if args.json:
        print(json.dumps({"findings": findings, "allowed": allowed_hits, "checked": checked}))
    else:
        _print_text_report(findings, allowed_hits)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())

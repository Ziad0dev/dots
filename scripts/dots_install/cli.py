"""CLI entry point for dots-install."""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Literal, cast

from dots_install.detect import detect_hardware, detect_target_system, list_disks
from dots_install.install import (
    check_safety,
    execute_darwin_install,
    execute_install,
    prepare_darwin_repo,
    prepare_repo,
)
from dots_install.models import GpuChoice, InstallOptions, InstallPlan, TargetSystem
from dots_install.prompts import choose_disk, choose_hostname, confirm_wipe, read_secret

DEFAULT_REPO_URL = "https://github.com/Ziad0dev/dots.git"
DEFAULT_USERNAME = "ziad0dev"
DEFAULT_TIMEZONE = "Europe/Stockholm"
PRESERVE_ENV = "DOTS_YES,DOTS_DISK_PASSWORD,DOTS_USER_PASSWORD,DOTS_ALLOW_WINDOWS"


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="dots-install",
        description="Auto-install NixOS onto a new machine using disko and dots.",
    )
    parser.add_argument("--hostname", help="Hostname for the new machine (scaffolds hosts/<name>/)")
    parser.add_argument("--disk", help="Target disk path (e.g. /dev/nvme0n1 or /dev/disk/by-path/...)")
    parser.add_argument("--gpu", choices=("auto", "nvidia", "amd", "intel", "generic"), default="auto")
    parser.add_argument("--lan-interface", help="Override detected LAN interface for dots.lanInterface")
    parser.add_argument("--timezone", default=DEFAULT_TIMEZONE, help=f"Timezone (default: {DEFAULT_TIMEZONE})")
    parser.add_argument("--swap", default=None, help="Optional encrypted swap partition size (e.g. 8G)")
    parser.add_argument("--impermanence", action="store_true", help="Enable root-on-tmpfs with /persist")
    parser.add_argument("--username", default=DEFAULT_USERNAME, help=f"Username (default: {DEFAULT_USERNAME})")
    parser.add_argument("--repo", type=Path, default=None, help="Use an existing local dots checkout")
    parser.add_argument("--repo-url", default=DEFAULT_REPO_URL, help="Git URL to clone when no local repo")
    parser.add_argument("--age-key", type=Path, default=None, help="SOPS host age key to copy to target")
    parser.add_argument("--disk-password-file", type=Path, default=None, help="File with LUKS passphrase")
    parser.add_argument("--user-password-file", type=Path, default=None, help="File with login password")
    parser.add_argument("--yes", action="store_true", help="Skip interactive disk-wipe confirmation")
    parser.add_argument("--allow-windows", action="store_true", help="Allow wiping a disk with Windows")
    parser.add_argument("--force-host", action="store_true", help="Overwrite existing hosts/<hostname>/")
    parser.add_argument("--dry-run", action="store_true", help="Scaffold host and print plan without wiping")
    parser.add_argument("--scaffold-only", action="store_true", help="Only generate hosts/<hostname>/ files")
    parser.add_argument("--no-copy-repo", action="store_true", help="Skip copying dots into /mnt/home/<user>/dots")
    parser.add_argument("--reboot", action="store_true", help="Reboot automatically when finished")
    return parser


def _parse_args(argv: list[str] | None) -> InstallOptions:
    ns = _build_parser().parse_args(argv)
    gpu_val = cast(GpuChoice, str(ns.gpu))
    return InstallOptions(
        hostname=ns.hostname,
        disk=ns.disk,
        gpu=gpu_val,
        lan_interface=ns.lan_interface,
        timezone=str(ns.timezone),
        swap=ns.swap,
        impermanence=bool(ns.impermanence),
        username=str(ns.username),
        repo_dir=ns.repo,
        repo_url=str(ns.repo_url),
        age_key=ns.age_key,
        disk_password_file=ns.disk_password_file,
        user_password_file=ns.user_password_file,
        yes=bool(ns.yes),
        allow_windows=bool(ns.allow_windows),
        force_host=bool(ns.force_host),
        dry_run=bool(ns.dry_run),
        scaffold_only=bool(ns.scaffold_only),
        no_copy_repo=bool(ns.no_copy_repo),
        reboot=bool(ns.reboot),
    )


def _ensure_root(opts: InstallOptions) -> None:
    if opts.dry_run or opts.scaffold_only or os.geteuid() == 0:
        return
    wrapper = os.environ.get("DOTS_INSTALL_BIN")
    cmd = [wrapper, *sys.argv[1:]] if wrapper else [sys.executable, "-I", *sys.argv]
    os.execvp("sudo", ["sudo", f"--preserve-env={PRESERVE_ENV}", *cmd])


def _resolve_plan(opts: InstallOptions) -> InstallPlan:
    disks = list_disks()
    auto_disk = opts.yes or os.environ.get("DOTS_YES") == "1"
    disk = choose_disk(opts.disk, disks, auto_default=auto_disk)
    hostname = choose_hostname(opts.hostname)
    hardware = detect_hardware(opts.gpu, opts.lan_interface)

    is_passive = opts.dry_run or opts.scaffold_only
    disk_pw = (
        ""
        if is_passive
        else read_secret("LUKS disk passphrase", opts.disk_password_file, "DOTS_DISK_PASSWORD")
    )
    user_pw = (
        ""
        if is_passive
        else read_secret(f"Login password for {opts.username}", opts.user_password_file, "DOTS_USER_PASSWORD")
    )
    return InstallPlan(
        hostname=hostname,
        username=opts.username,
        disk=disk,
        hardware=hardware,
        timezone=opts.timezone,
        swap=opts.swap,
        impermanence=opts.impermanence,
        age_key=opts.age_key,
        disk_password=disk_pw,
        user_password=user_pw,
    )


def _run_darwin(opts: InstallOptions, target_sys: TargetSystem) -> None:
    hostname = choose_hostname(opts.hostname, default="mac")
    repo_dir = prepare_darwin_repo(opts)
    execute_darwin_install(repo_dir, hostname, target_sys, opts)


def _run_linux(opts: InstallOptions) -> None:
    _ensure_root(opts)
    temp_repo: Path | None = None
    try:
        plan = _resolve_plan(opts)
        if not (opts.dry_run or opts.scaffold_only):
            check_safety(plan, opts)
            confirm_wipe(plan.disk, opts)
        repo_dir, is_temp = prepare_repo(opts)
        if is_temp:
            temp_repo = repo_dir.parent
        execute_install(repo_dir, plan, opts)
    finally:
        if temp_repo is not None and temp_repo.exists():
            shutil.rmtree(temp_repo, ignore_errors=True)


def main(argv: list[str] | None = None) -> Literal[0, 1]:
    """Run dots-install."""
    opts = _parse_args(argv)
    try:
        target_sys = detect_target_system()
        if target_sys.endswith("-darwin"):
            _run_darwin(opts, target_sys)
        else:
            _run_linux(opts)
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError, KeyboardInterrupt) as err:
        print(f"dots-install: {err}", file=sys.stderr)
        return 1
    return 0

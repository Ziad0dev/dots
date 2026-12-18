"""Interactive prompts and secret input helpers for dots-install."""

from __future__ import annotations

import getpass
import os
from pathlib import Path

from dots_install.detect import find_disk, rank_disks
from dots_install.models import DiskInfo, InstallOptions
from dots_install.scaffold import validate_hostname


def _format_disk(index: int, disk: DiskInfo, *, is_default: bool) -> str:
    flags: list[str] = []
    if disk.is_nvme:
        flags.append("M.2 NVMe")
    if is_default:
        flags.append("default")
    if disk.mounted:
        flags.append("MOUNTED")
    if disk.has_windows:
        flags.append("WINDOWS")
    tag = f"  [{', '.join(flags)}]" if flags else ""
    return (
        f"  [{index}] {disk.dev_path:12s} {disk.size_gib:7.1f} GiB  "
        f"{disk.transport:6s}  {disk.model}{tag}"
    )


def _resolve_disk_input(raw: str, disks: list[DiskInfo]) -> DiskInfo:
    if raw.isdigit():
        num = int(raw)
        if 1 <= num <= len(disks):
            return disks[num - 1]
        raise ValueError(f"selection out of range: {num}")
    matched = find_disk(raw, disks)
    if matched is None:
        raise ValueError(f"disk not found: {raw}")
    return matched


def choose_disk(spec: str | None, disks: list[DiskInfo], *, auto_default: bool) -> DiskInfo:
    """Resolve the target disk, preferring the detected M.2 NVMe SSD by default."""
    ranked = rank_disks(disks)
    if not ranked:
        raise RuntimeError("no writable block disks detected")
    if spec is not None:
        return _resolve_disk_input(spec, ranked)
    default_disk = ranked[0]
    if auto_default:
        return default_disk
    print("Available disks (M.2 NVMe preferred by default):")
    for idx, disk in enumerate(ranked, start=1):
        print(_format_disk(idx, disk, is_default=(idx == 1)))
    raw = input(f"Select target disk [1 = {default_disk.dev_path}]: ").strip()
    return default_disk if not raw else _resolve_disk_input(raw, ranked)


def choose_hostname(raw: str | None, *, default: str | None = None) -> str:
    """Resolve hostname from CLI flag or prompt."""
    if raw is not None:
        return validate_hostname(raw)
    hint = f" [{default}]" if default else " (e.g. thinkpad, desktop2)"
    answer = input(f"Machine hostname{hint}: ").strip()
    return validate_hostname(answer or (default or ""))


def read_secret(
    label: str,
    file_path: Path | None,
    env_var: str,
) -> str:
    """Read a passphrase from a file, environment variable, or double-checked prompt."""
    if file_path is not None:
        secret = file_path.read_text(encoding="utf-8").rstrip("\r\n")
        if not secret:
            raise ValueError(f"{label} file is empty: {file_path}")
        return secret
    if (env_val := os.environ.get(env_var, "")) != "":
        return env_val
    first = getpass.getpass(f"{label}: ")
    if not first:
        raise ValueError(f"{label} cannot be empty")
    second = getpass.getpass(f"Confirm {label.lower()}: ")
    if first != second:
        raise ValueError(f"{label} entries did not match")
    return first


def confirm_wipe(disk: DiskInfo, opts: InstallOptions) -> None:
    """Require explicit confirmation before wiping the target disk."""
    if opts.yes or os.environ.get("DOTS_YES") == "1":
        return
    expected = f"yes, wipe {disk.dev_path}"
    print(f"\nWARNING: ALL DATA ON {disk.dev_path} ({disk.size_gib:.1f} GiB, {disk.model}) WILL BE DESTROYED.")
    answer = input(f"Type '{expected}' to continue: ").strip()
    if answer != expected:
        raise RuntimeError("installation aborted by user")

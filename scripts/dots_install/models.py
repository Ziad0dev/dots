"""Data models for the dots NixOS installer."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Literal

type GpuVendor = Literal["nvidia", "amd", "intel", "generic"]
type GpuChoice = Literal["auto", "nvidia", "amd", "intel", "generic"]
type TargetSystem = Literal["x86_64-linux", "aarch64-linux", "aarch64-darwin", "x86_64-darwin"]
type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None


@dataclass(frozen=True, slots=True)
class DiskInfo:
    """Detected block disk candidate."""

    dev_path: str
    by_path: str | None
    size_bytes: int
    model: str
    transport: str
    mounted: bool
    has_windows: bool

    @property
    def is_nvme(self) -> bool:
        """True if this disk is an M.2 / PCIe NVMe SSD."""
        return self.transport.lower() == "nvme" or self.dev_path.startswith("/dev/nvme")

    @property
    def config_device(self) -> str:
        """Stable device path for disko (prefers by-path over kernel name)."""
        return self.by_path if self.by_path is not None else self.dev_path

    @property
    def size_gib(self) -> float:
        """Disk size in GiB."""
        return self.size_bytes / (1024**3)


@dataclass(frozen=True, slots=True)
class HardwareProfile:
    """Detected hardware properties of the target machine."""

    system: TargetSystem
    gpu: GpuVendor
    lan_interface: str
    is_laptop: bool
    is_uefi: bool


@dataclass(frozen=True, slots=True)
class InstallOptions:
    """Parsed CLI options."""

    hostname: str | None
    disk: str | None
    gpu: GpuChoice
    lan_interface: str | None
    timezone: str
    swap: str | None
    impermanence: bool
    username: str
    repo_dir: Path | None
    repo_url: str
    age_key: Path | None
    disk_password_file: Path | None
    user_password_file: Path | None
    yes: bool
    allow_windows: bool
    force_host: bool
    dry_run: bool
    scaffold_only: bool
    no_copy_repo: bool
    reboot: bool


@dataclass(frozen=True, slots=True)
class InstallPlan:
    """Resolved parameters for an installation run."""

    hostname: str
    username: str
    disk: DiskInfo
    hardware: HardwareProfile
    timezone: str
    swap: str | None
    impermanence: bool
    age_key: Path | None
    disk_password: str
    user_password: str

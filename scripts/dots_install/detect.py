"""Hardware, disk, GPU, NIC, and safety detection for target machines."""

from __future__ import annotations

import json
import os
import platform
import subprocess
from pathlib import Path

from dots_install.models import DiskInfo, GpuChoice, GpuVendor, HardwareProfile, JsonValue, TargetSystem

SYS_PCI_DIR = Path("/sys/bus/pci/devices")
SYS_NET_DIR = Path("/sys/class/net")
SYS_POWER_DIR = Path("/sys/class/power_supply")
BY_PATH_DIR = Path("/dev/disk/by-path")
EFI_DIR = Path("/sys/firmware/efi")
CHASSIS_TYPE_FILE = Path("/sys/class/dmi/id/chassis_type")

LAPTOP_CHASSIS_TYPES: frozenset[str] = frozenset({"8", "9", "10", "11", "14", "31", "32"})
SKIP_DISK_PREFIXES: tuple[str, ...] = ("loop", "zram", "ram", "sr", "fd")
WINDOWS_PART_TYPES: frozenset[str] = frozenset({
    "e3c9e316-0b5c-4db8-817d-f92df00215ae",  # Microsoft Reserved
    "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7",  # Microsoft Basic Data
})


def _parse_json(raw: str) -> JsonValue:
    val: JsonValue = json.loads(raw)
    return val


def _as_str(val: JsonValue, default: str = "") -> str:
    return val if isinstance(val, str) else default


def _as_int(val: JsonValue, default: int = 0) -> int:
    if isinstance(val, bool):
        return default
    if isinstance(val, int):
        return val
    if isinstance(val, str) and val.isdigit():
        return int(val)
    return default


def _as_bool(val: JsonValue) -> bool:
    return val is True or val == 1 or val == "1"


def _resolve_by_path(dev_path: str) -> str | None:
    if not BY_PATH_DIR.is_dir():
        return None
    target = os.path.realpath(dev_path)
    for entry in sorted(BY_PATH_DIR.iterdir()):
        if "-part" in entry.name:
            continue
        if os.path.realpath(entry) == target:
            return str(entry)
    return None


def _node_mounted(node: dict[str, JsonValue]) -> bool:
    mountpoints = node.get("mountpoints")
    if isinstance(mountpoints, list) and any(isinstance(m, str) and m for m in mountpoints):
        return True
    mp = node.get("mountpoint")
    if isinstance(mp, str) and mp:
        return True
    children = node.get("children")
    if not isinstance(children, list):
        return False
    return any(isinstance(c, dict) and _node_mounted(c) for c in children)


def _node_has_windows(node: dict[str, JsonValue]) -> bool:
    fstype = _as_str(node.get("fstype")).lower()
    parttype = _as_str(node.get("parttype")).lower()
    if fstype == "ntfs" or parttype in WINDOWS_PART_TYPES:
        return True
    children = node.get("children")
    if not isinstance(children, list):
        return False
    return any(isinstance(c, dict) and _node_has_windows(c) for c in children)


def _disk_from_lsblk(item: dict[str, JsonValue]) -> DiskInfo | None:
    name = _as_str(item.get("name"))
    dtype = _as_str(item.get("type"))
    if dtype != "disk" or not name or name.startswith(SKIP_DISK_PREFIXES):
        return None
    if _as_bool(item.get("ro")):
        return None
    dev_path = f"/dev/{name}"
    return DiskInfo(
        dev_path=dev_path,
        by_path=_resolve_by_path(dev_path),
        size_bytes=_as_int(item.get("size")),
        model=_as_str(item.get("model")).strip() or "unknown",
        transport=_as_str(item.get("tran")).strip() or "unknown",
        mounted=_node_mounted(item),
        has_windows=_node_has_windows(item),
    )


def list_disks() -> list[DiskInfo]:
    """Return writable block disks discovered via lsblk."""
    proc = subprocess.run(
        [
            "lsblk",
            "-J",
            "-b",
            "-o",
            "NAME,SIZE,MODEL,TRAN,RO,TYPE,FSTYPE,PARTTYPE,MOUNTPOINTS",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    root = _parse_json(proc.stdout or "{}")
    devices = root.get("blockdevices") if isinstance(root, dict) else None
    if not isinstance(devices, list):
        return []
    disks: list[DiskInfo] = []
    for item in devices:
        if isinstance(item, dict) and (disk := _disk_from_lsblk(item)) is not None:
            disks.append(disk)
    return disks


def detect_target_system() -> TargetSystem:
    """Detect the Nix system triple for the running machine."""
    os_name = platform.system().lower()
    arch = platform.machine().lower()
    is_arm = arch in {"aarch64", "arm64"}
    if os_name == "darwin":
        return "aarch64-darwin" if is_arm else "x86_64-darwin"
    if os_name == "linux":
        return "aarch64-linux" if is_arm else "x86_64-linux"
    raise RuntimeError(f"unsupported OS/architecture: {os_name}/{arch}")


def rank_disks(disks: list[DiskInfo]) -> list[DiskInfo]:
    """Order disks with unmounted, non-Windows M.2 NVMe SSDs first."""
    return sorted(
        disks,
        key=lambda d: (d.mounted, d.has_windows, not d.is_nvme, -d.size_bytes, d.dev_path),
    )


def pick_default_disk(disks: list[DiskInfo]) -> DiskInfo | None:
    """Return the preferred default disk (M.2 NVMe SSD when available)."""
    ranked = rank_disks(disks)
    return ranked[0] if ranked else None


def find_disk(spec: str, disks: list[DiskInfo]) -> DiskInfo | None:
    """Match a user-supplied disk path (kernel name or by-path) against detected disks."""
    resolved = os.path.realpath(spec)
    for disk in disks:
        if spec in (disk.dev_path, disk.by_path) or os.path.realpath(disk.dev_path) == resolved:
            return disk
    return None


def _read_sys_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="ignore").strip().lower()
    except OSError:
        return ""


GPU_PRIORITY: tuple[tuple[str, GpuVendor], ...] = (
    ("0x10de", "nvidia"),
    ("0x1002", "amd"),
    ("0x8086", "intel"),
)


def detect_gpu() -> GpuVendor:
    """Detect primary GPU vendor from PCI sysfs (display class 0x03xxxx)."""
    if not SYS_PCI_DIR.is_dir():
        return "generic"
    vendors = {
        _read_sys_text(dev / "vendor")
        for dev in SYS_PCI_DIR.iterdir()
        if _read_sys_text(dev / "class").startswith("0x03")
    }
    for pci_id, name in GPU_PRIORITY:
        if pci_id in vendors:
            return name
    return "generic"


def _default_route_iface() -> str | None:
    try:
        proc = subprocess.run(
            ["ip", "-j", "route", "show", "default"],
            capture_output=True,
            text=True,
            check=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return None
    loaded = _parse_json(proc.stdout or "[]")
    if not isinstance(loaded, list):
        return None
    for entry in loaded:
        if isinstance(entry, dict) and isinstance((dev := entry.get("dev")), str) and dev:
            return dev
    return None


def detect_lan_interface() -> str:
    """Detect the active default-route interface or first physical NIC."""
    if (default_dev := _default_route_iface()) is not None:
        return default_dev
    if SYS_NET_DIR.is_dir():
        names = sorted(p.name for p in SYS_NET_DIR.iterdir())
        for prefix in ("en", "eth", "wl"):
            for name in names:
                if name.startswith(prefix):
                    return name
    return "eth0"


def detect_is_laptop() -> bool:
    """Return True if the machine has a battery or laptop DMI chassis type."""
    if SYS_POWER_DIR.is_dir() and any(
        p.name.startswith("BAT") for p in SYS_POWER_DIR.iterdir()
    ):
        return True
    return _read_sys_text(CHASSIS_TYPE_FILE) in LAPTOP_CHASSIS_TYPES


def detect_hardware(gpu_choice: GpuChoice, lan_override: str | None) -> HardwareProfile:
    """Collect hardware characteristics of the target machine."""
    target_sys = detect_target_system()
    gpu: GpuVendor = detect_gpu() if gpu_choice == "auto" else gpu_choice
    lan = lan_override if lan_override else detect_lan_interface()
    return HardwareProfile(
        system=target_sys,
        gpu=gpu,
        lan_interface=lan,
        is_laptop=detect_is_laptop(),
        is_uefi=EFI_DIR.is_dir(),
    )

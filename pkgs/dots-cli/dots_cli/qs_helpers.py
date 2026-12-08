"""QuickShell DNS switcher and streaming thumbnail generator (qs-dns, qs-thumb)."""

from __future__ import annotations

import hashlib
import os
import re
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import run_cmd, which, xdg_cache_home

DNS_USAGE = "usage: qs-dns status | set auto | set <v4,...> [v6,...] [host]"
DNS_SET_USAGE = "usage: qs-dns set auto | <v4,...> [v6,...] [host]"
THUMB_USAGE = "usage: qs-thumb SRC DST [WxH]"
HOST_RE = re.compile(r"^[A-Za-z0-9.-]+$")
IPV4_LIST_RE = re.compile(r"^[0-9.,]+$")
IPV6_LIST_RE = re.compile(r"^[0-9a-fA-F:,]+$")
BOX_RE = re.compile(r"^([0-9]+)x([0-9]+)$")
VIDEO_EXTS = frozenset({".mp4", ".webm", ".mkv", ".mov", ".m4v"})


@dataclass(frozen=True, slots=True)
class DnsHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class DnsStatusCmd:
    kind: Literal["status"] = "status"


@dataclass(frozen=True, slots=True)
class DnsSetAutoCmd:
    kind: Literal["set_auto"] = "set_auto"


@dataclass(frozen=True, slots=True)
class DnsSetPinnedCmd:
    v4: str
    v6: str
    host: str
    kind: Literal["set_pinned"] = "set_pinned"


@dataclass(frozen=True, slots=True)
class DnsErrorCmd:
    message: str
    kind: Literal["error"] = "error"


type DnsCommand = DnsHelpCmd | DnsStatusCmd | DnsSetAutoCmd | DnsSetPinnedCmd | DnsErrorCmd


@dataclass(frozen=True, slots=True)
class ThumbHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class ThumbInvalidCmd:
    kind: Literal["invalid"] = "invalid"


@dataclass(frozen=True, slots=True)
class ThumbRunCmd:
    src: str
    dst: str
    bw: int
    bh: int
    kind: Literal["run"] = "run"


type ThumbCommand = ThumbHelpCmd | ThumbInvalidCmd | ThumbRunCmd


def _tag_host(addr_list: str, host: str) -> str:
    if not (host and addr_list):
        return addr_list
    return f"{addr_list.replace(',', f'#{host},')}#{host}"


def _validate_dns_ips(v4: str, v6: str, host: str) -> DnsCommand:
    if not IPV4_LIST_RE.fullmatch(v4):
        return DnsErrorCmd(f"invalid IPv4 DNS list: {v4}")
    if v6 and not IPV6_LIST_RE.fullmatch(v6):
        return DnsErrorCmd(f"invalid IPv6 DNS list: {v6}")
    return DnsSetPinnedCmd(v4=_tag_host(v4, host), v6=_tag_host(v6, host), host=host)


def _parse_dns_set(rest: list[str]) -> DnsCommand:
    v4 = rest[0] if rest else ""
    v6 = rest[1] if len(rest) > 1 else ""
    host = rest[2] if len(rest) > 2 else ""
    if not v4:
        return DnsErrorCmd(DNS_SET_USAGE)
    if host and not HOST_RE.fullmatch(host):
        return DnsErrorCmd(f"invalid TLS hostname: {host}")
    return DnsSetAutoCmd() if v4 == "auto" else _validate_dns_ips(v4, v6, host)


def _parse_dns(argv: list[str]) -> DnsCommand:
    sub = argv[0] if argv else ""
    if sub in ("-h", "--help"):
        return DnsHelpCmd()
    if sub == "status":
        return DnsStatusCmd()
    if sub == "set":
        return _parse_dns_set(argv[1:])
    return DnsErrorCmd(DNS_USAGE)


def _default_route_iface() -> str:
    res = run_cmd(["ip", "route", "get", "1.1.1.1"], check=False)
    if res.code != 0:
        return ""
    tokens = res.stdout.split()
    for idx, tok in enumerate(tokens[:-1]):
        if tok == "dev":
            return tokens[idx + 1]
    return ""


def _active_nm_uuid(iface: str) -> str:
    res = run_cmd(["nmcli", "-t", "-f", "UUID,DEVICE", "connection", "show", "--active"], check=False)
    if res.code != 0:
        return ""
    for line in res.stdout.splitlines():
        uuid, sep, dev = line.rpartition(":")
        if sep and dev == iface:
            return uuid
    return ""


def _resolve_active_profile() -> tuple[str, str] | None:
    iface = _default_route_iface()
    if not iface:
        print("offline", file=sys.stderr)
        return None
    uuid = _active_nm_uuid(iface)
    if not uuid:
        print(f"{iface} is not managed by NetworkManager", file=sys.stderr)
        return None
    return iface, uuid


def _dns_status(iface: str, uuid: str) -> int:
    ignore = run_cmd(["nmcli", "-g", "ipv4.ignore-auto-dns", "connection", "show", "uuid", uuid], check=False).stdout.strip()
    raw_v4 = run_cmd(["nmcli", "-g", "ipv4.dns", "connection", "show", "uuid", uuid], check=False).stdout.strip()
    v4 = re.sub(r"#[^,]*", "", raw_v4)
    res_ctl = run_cmd(["resolvectl", "dns", iface], check=False).stdout.strip()
    inuse = re.sub(r"#\S*", "", re.sub(r"^[^:]*: *", "", res_ctl))
    mode = "manual" if (ignore == "yes" and bool(v4)) else "auto"
    print(f"{iface}\t{mode}\t{v4}\t{inuse}")
    return 0


def _apply_dns(iface: str, uuid: str, v4_val: str, v6_val: str, *, auto_mode: bool) -> int:
    v6_method = run_cmd(["nmcli", "-g", "ipv6.method", "connection", "show", "uuid", uuid], check=False).stdout.strip()
    touch6 = v6_method in ("auto", "dhcp", "manual")
    ignore_flag = "no" if auto_mode else "yes"
    mod_args = ["ipv4.dns", "" if auto_mode else v4_val, "ipv4.ignore-auto-dns", ignore_flag]
    if touch6:
        mod_args.extend(["ipv6.dns", "" if auto_mode else v6_val, "ipv6.ignore-auto-dns", ignore_flag])
    if run_cmd(["nmcli", "connection", "modify", "uuid", uuid, *mod_args], check=False).code != 0:
        return 1
    if run_cmd(["nmcli", "device", "reapply", iface], check=False).code != 0:
        return 1
    run_cmd(["resolvectl", "flush-caches"], check=False)
    return 0


def _dispatch_dns(cmd: DnsStatusCmd | DnsSetAutoCmd | DnsSetPinnedCmd, iface: str, uuid: str) -> int:
    match cmd:
        case DnsStatusCmd():
            return _dns_status(iface, uuid)
        case DnsSetAutoCmd():
            return _apply_dns(iface, uuid, "", "", auto_mode=True)
        case DnsSetPinnedCmd(v4=v4, v6=v6):
            return _apply_dns(iface, uuid, v4, v6, auto_mode=False)
        case _ as unreachable:
            assert_never(unreachable)


def run_qs_dns(argv: list[str]) -> int:
    cmd = _parse_dns(argv)
    if isinstance(cmd, DnsHelpCmd):
        print(DNS_USAGE)
        return 0
    if isinstance(cmd, DnsErrorCmd):
        print(cmd.message, file=sys.stderr)
        return 1
    profile = _resolve_active_profile()
    return 1 if profile is None else _dispatch_dns(cmd, profile[0], profile[1])


def _parse_thumb(argv: list[str]) -> ThumbCommand:
    if argv and argv[0] in ("-h", "--help"):
        return ThumbHelpCmd()
    src = argv[0] if argv else ""
    dst = argv[1] if len(argv) > 1 else ""
    box = argv[2] if len(argv) > 2 else "512x512"
    match_box = BOX_RE.fullmatch(box) if (src and dst) else None
    if match_box is None:
        return ThumbInvalidCmd()
    bw, bh = int(match_box.group(1)), int(match_box.group(2))
    return ThumbRunCmd(src=src, dst=dst, bw=bw, bh=bh) if (bw > 0 and bh > 0) else ThumbInvalidCmd()


def _video_still(video_path: Path) -> Path | None:
    frames_dir = xdg_cache_home() / "quickshell" / "wallpaper-frames"
    digest = hashlib.md5(str(video_path).encode("utf-8"), usedforsecurity=False).hexdigest()[:16]
    out_frame = frames_dir / f"{digest}.jpg"
    if out_frame.is_file() and out_frame.stat().st_size > 0 and video_path.stat().st_mtime <= out_frame.stat().st_mtime:
        return out_frame
    frames_dir.mkdir(parents=True, exist_ok=True)
    fd, tmp_raw = tempfile.mkstemp(dir=frames_dir, prefix=".frame.", suffix=".jpg")
    os.close(fd)
    tmp_path = Path(tmp_raw)
    try:
        for offset in ("1", "0"):
            ff_cmd = [
                "ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-protocol_whitelist", "file",
                "-ss", offset, "-i", str(video_path), "-frames:v", "1", "-pix_fmt", "yuvj420p",
                "-q:v", "2", str(tmp_path),
            ]
            if run_cmd(ff_cmd, check=False).code == 0 and tmp_path.is_file() and tmp_path.stat().st_size > 0:
                os.replace(tmp_path, out_frame)
                return out_frame
    finally:
        tmp_path.unlink(missing_ok=True)
    return None


def _vips_thumb(src: Path, tmp_dst: Path, bw: int, bh: int) -> bool:
    if which("vipsthumbnail") is None or which("vipsheader") is None:
        return False
    w_raw = run_cmd(["vipsheader", "-f", "width", "--", str(src)], check=False).stdout.strip()
    h_raw = run_cmd(["vipsheader", "-f", "height", "--", str(src)], check=False).stdout.strip()
    if not (w_raw.isdigit() and h_raw.isdigit()):
        return False
    w_px, h_px = int(w_raw), int(h_raw)
    if w_px <= 0 or h_px <= 0:
        return False
    size = f"100000x{bh}" if (w_px * bh >= h_px * bw) else f"{bw}x100000"
    res = run_cmd(["vipsthumbnail", "--size", size, "-o", f"{tmp_dst}[Q=82,keep=none]", "--", str(src)], check=False)
    return res.code == 0 and tmp_dst.is_file() and tmp_dst.stat().st_size > 0


def _magick_thumb(src: Path, tmp_dst: Path, bw: int, bh: int) -> bool:
    cmd = [
        "magick", "-limit", "memory", "256MiB", "-limit", "map", "512MiB",
        "-define", f"jpeg:size={bw * 2}x{bh * 2}", f"{src}[0]",
        "-auto-orient", "-strip", "-thumbnail", f"{bw}x{bh}^", "-quality", "82", str(tmp_dst),
    ]
    res = run_cmd(cmd, check=False)
    return res.code == 0 and tmp_dst.is_file() and tmp_dst.stat().st_size > 0


def _resolve_thumb_paths(src_raw: str, dst_raw: str) -> tuple[Path, Path] | None:
    try:
        src = Path(src_raw).resolve(strict=True)
        raw_dst = Path(dst_raw)
        if not raw_dst.name or raw_dst.name in (".", ".."):
            return None
        raw_dst.parent.mkdir(parents=True, exist_ok=True)
        dst_dir = raw_dst.parent.resolve(strict=True)
    except OSError:
        return None
    if src.suffix.lower() in VIDEO_EXTS:
        still = _video_still(src)
        if still is None or not still.is_file():
            return None
        src = still.resolve(strict=True)
    return src, dst_dir / raw_dst.name


def _write_thumb(src_path: Path, dst_path: Path, bw: int, bh: int) -> int:
    try:
        fd, tmp_raw = tempfile.mkstemp(dir=dst_path.parent, prefix=".qs-thumb.", suffix=".jpg")
        os.close(fd)
    except OSError:
        return 1
    tmp_path = Path(tmp_raw)
    try:
        ok = _vips_thumb(src_path, tmp_path, bw, bh) or _magick_thumb(src_path, tmp_path, bw, bh)
        if not ok:
            return 1
        os.replace(tmp_path, dst_path)
        return 0
    except OSError:
        return 1
    finally:
        tmp_path.unlink(missing_ok=True)


def _generate_thumb(cfg: ThumbRunCmd) -> int:
    resolved = _resolve_thumb_paths(cfg.src, cfg.dst)
    if resolved is None:
        return 1
    return _write_thumb(resolved[0], resolved[1], cfg.bw, cfg.bh)


def run_qs_thumb(argv: list[str]) -> int:
    cmd = _parse_thumb(argv)
    match cmd:
        case ThumbHelpCmd():
            print(THUMB_USAGE)
            return 0
        case ThumbInvalidCmd():
            return 1
        case ThumbRunCmd():
            return _generate_thumb(cmd)
        case _ as unreachable:
            assert_never(unreachable)

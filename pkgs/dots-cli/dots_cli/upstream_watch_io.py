"""Watch spec discovery and bash helper prelude for dots-upstream-watch."""

from __future__ import annotations

import contextlib
import json
import os
import re
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

from .common import JsonValue, atomic_write_text, parse_json

MAX_READ_BYTES = 524288
SLUG_RE = re.compile(r"[^A-Za-z0-9._-]+")

BASH_PRELUDE = """\
read_bounded() { dd if="$1" iflag=nofollow,nonblock bs=64k count=8 status=none 2>/dev/null; }
slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'; }
store() {
    local f="$statedir/$1" t
    t=$(mktemp "$statedir/.tmp.XXXXXX") || return 1
    if printf '%s\\n' "$2" >"$t"; then
        mv -f "$t" "$f" || { rm -f "$t"; return 1; }
    else
        rm -f "$t"; return 1
    fi
}
recall() {
    local f="$statedir/$1"
    [ -f "$f" ] && [ ! -L "$f" ] || return 0
    read_bounded "$f" | tr -d '[:space:]'
}
raw() { curl -fsSL --proto '=https' --proto-redir '=https' --max-time 20 "https://raw.githubusercontent.com/$1/$2/$3"; }
remote_ref() { git ls-remote "$1" "$2" 2>/dev/null | awk 'NR==1 {print $1}'; }
moved() {
    local key now was
    key="ref.$(slug "$1")"; now="$2"
    [ -n "$now" ] || return 2
    was=$(recall "$key")
    [ "$was" = "$now" ] || store "$key" "$now"
    [ -n "$was" ] && [ "$was" != "$now" ]
}
export -f read_bounded slug store recall raw remote_ref moved
"""

type WatchMode = Literal["json", "status", "notify"]
type WatchState = Literal["landed", "waiting", "error"]


@dataclass(frozen=True, slots=True)
class WatchSpec:
    name: str
    description: str
    url: str
    check_exe: Path | None = None
    check_script: str = ""


@dataclass(frozen=True, slots=True)
class WatchRow:
    name: str
    description: str
    url: str
    state: WatchState
    detail: str


def slug(name: str) -> str:
    return SLUG_RE.sub("_", name)


def read_bounded(path: Path, *, allow_symlink: bool = False) -> str:
    flags = os.O_RDONLY | os.O_NONBLOCK | (0 if allow_symlink else os.O_NOFOLLOW)
    try:
        fd = os.open(path, flags)
    except OSError:
        return ""
    try:
        chunks: list[bytes] = []
        remaining = MAX_READ_BYTES
        while remaining > 0:
            buf = os.read(fd, min(65536, remaining))
            if not buf:
                break
            chunks.append(buf)
            remaining -= len(buf)
        return b"".join(chunks).decode("utf-8", errors="replace")
    except OSError:
        return ""
    finally:
        os.close(fd)


def recall(statedir: Path, key: str) -> str:
    target = statedir / key
    if target.is_symlink() or not target.is_file():
        return ""
    return "".join(read_bounded(target).split())


def store(statedir: Path, key: str, value: str) -> None:
    with contextlib.suppress(OSError):
        atomic_write_text(statedir / key, f"{value}\n")


def _spec_from_json_entry(name: str, obj: JsonValue) -> WatchSpec | None:
    if not isinstance(obj, dict):
        return None
    desc = obj.get("description")
    url = obj.get("url")
    chk = obj.get("check")
    chk_str = chk if isinstance(chk, str) else ""
    chk_path = Path(chk_str) if chk_str.startswith("/") else None
    is_exe = chk_path is not None and chk_path.is_file() and os.access(chk_path, os.X_OK)
    return WatchSpec(
        name=name,
        description=(desc if isinstance(desc, str) else "").removesuffix("\n"),
        url=(url if isinstance(url, str) else "").removesuffix("\n"),
        check_exe=chk_path if is_exe else None,
        check_script="" if is_exe else chk_str,
    )


def _specs_from_list(items: list[JsonValue]) -> list[WatchSpec]:
    specs: list[WatchSpec] = []
    for item in items:
        if isinstance(item, dict) and isinstance((nm := item.get("name")), str):
            sp = _spec_from_json_entry(nm, item)
            if sp is not None:
                specs.append(sp)
    return specs


def _load_json_specs(raw_cfg: str) -> list[WatchSpec] | None:
    cfg_path = Path(raw_cfg)
    text = read_bounded(cfg_path, allow_symlink=True) if cfg_path.is_file() else raw_cfg
    try:
        parsed = parse_json(text)
    except json.JSONDecodeError:
        return None
    if isinstance(parsed, dict):
        return [sp for k, v in sorted(parsed.items()) if (sp := _spec_from_json_entry(k, v)) is not None]
    return _specs_from_list(parsed) if isinstance(parsed, list) else None


def _load_dir_specs(watchdir: Path) -> list[WatchSpec]:
    specs: list[WatchSpec] = []
    for sub in sorted(watchdir.iterdir(), key=lambda p: p.name):
        if not sub.is_dir():
            continue
        desc = read_bounded(sub / "description", allow_symlink=True).removesuffix("\n")
        url = read_bounded(sub / "url", allow_symlink=True).removesuffix("\n")
        chk = sub / "check"
        exe = chk if (chk.is_file() and os.access(chk, os.X_OK)) else None
        specs.append(WatchSpec(name=sub.name, description=desc, url=url, check_exe=exe))
    return specs


def discover_watches() -> list[WatchSpec] | None:
    raw_dir = os.environ.get("DOTS_UPSTREAM_WATCHES", "")
    if raw_dir and Path(raw_dir).is_dir():
        return _load_dir_specs(Path(raw_dir))
    raw_cfg = os.environ.get("DOTS_UPSTREAM_WATCH_CONFIG", "")
    return _load_json_specs(raw_cfg) if raw_cfg else None

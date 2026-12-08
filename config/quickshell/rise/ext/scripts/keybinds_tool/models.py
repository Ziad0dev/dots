"""Shared constants, data types, and JSON helpers for keybinds_tool."""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import cast

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type JsonObj = dict[str, JsonValue]
type Span = tuple[int, int]
type EditPiece = tuple[int, int, str]

SHELL_DIR = Path(__file__).resolve().parent.parent.parent
PROBE = SHELL_DIR / "scripts" / "keybinds-probe.lua"
HOME = Path.home()
HYPR_DIR = Path(
    os.environ.get("QS_KEYBINDS_HYPR_DIR")
    or Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "hypr"
)
BACKUP_DIR = Path(
    os.environ.get("QS_KEYBINDS_BACKUP_DIR")
    or Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "quickshell" / "keybinds"
)
# Set by tests: never ask the running Hyprland anything.
NO_HYPRCTL = bool(os.environ.get("QS_KEYBINDS_NO_HYPRCTL"))
KEEP_BACKUPS = 30

MOD_BITS: dict[str, int] = {
    "SHIFT": 1,
    "CAPS": 2,
    "CTRL": 4,
    "ALT": 8,
    "MOD2": 16,
    "MOD3": 32,
    "SUPER": 64,
    "MOD5": 128,
}
MOD_ALIASES: dict[str, str] = {
    "CONTROL": "CTRL",
    "CTL": "CTRL",
    "MOD1": "ALT",
    "WIN": "SUPER",
    "LOGO": "SUPER",
    "META": "SUPER",
    "MOD4": "SUPER",
    "LOCK": "CAPS",
}
MOD_ORDER: tuple[str, ...] = ("SUPER", "CTRL", "ALT", "SHIFT", "CAPS", "MOD2", "MOD3", "MOD5")

# The bind options the editor manages. Any other key in an options table is kept as written.
FLAGS: tuple[str, ...] = (
    "locked",
    "repeating",
    "release",
    "long_press",
    "non_consuming",
    "transparent",
    "ignore_mods",
    "dont_inhibit",
    "click",
    "drag",
    "submap_universal",
    "allow_input_capture",
)

KEY_NAME = re.compile(r"^[\w:.\-]+$")
IDENT = frozenset("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")
CALL_RE = re.compile(r"hl\s*\.\s*bind\s*\(")
BANNER = re.compile(r"^\s*(-{4,}|-{2,}\s*[A-Z0-9][A-Z0-9 &/+.'-]*?\s*-{2,})\s*$")
NOTE = re.compile(r"^\s*--+\s*(NOTE|TODO|FIXME|XXX|HACK)\b", re.I)
KIND_ORDER: dict[str, int] = {"add": 0, "edit": 1, "delete": 2}


@dataclass(frozen=True, slots=True)
class BindCall:
    """A parsed `hl.bind(...)` call site in a Lua source file."""

    start: int
    close: int
    args: tuple[Span, ...]
    line: int
    end_line: int
    raw: str


@dataclass(frozen=True, slots=True)
class ActionDesc:
    """Human-readable description and editor preset for a dispatcher."""

    title: str
    category: str
    glyph: str
    app: str = ""
    preset: str = "lua"
    param: str | None = None

    def to_json(self) -> JsonObj:
        """Convert to the JSON fields expected by Quickshell."""
        return {
            "title": self.title,
            "category": self.category,
            "glyph": self.glyph,
            "app": self.app,
            "preset": self.preset,
            "param": self.param,
        }


def out(obj: JsonObj) -> None:
    """Write a single JSON object line to stdout."""
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")


def sha256(text: str) -> str:
    """Return the hex SHA-256 digest of UTF-8 text."""
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def parse_json_value(raw: str) -> JsonValue:
    """Parse JSON text into a typed JsonValue."""
    return cast(JsonValue, json.loads(raw))


def as_dict(val: JsonValue) -> JsonObj:
    """Narrow a JsonValue to a dict, or return an empty dict."""
    return val if isinstance(val, dict) else {}


def as_list(val: JsonValue) -> list[JsonValue]:
    """Narrow a JsonValue to a list, or return an empty list."""
    return val if isinstance(val, list) else []


def as_str(val: JsonValue, default: str = "") -> str:
    """Narrow a JsonValue to str, falling back to default."""
    return val if isinstance(val, str) else default


def as_int(val: JsonValue, default: int = 0) -> int:
    """Narrow a JsonValue to int (rejecting bool), falling back to default."""
    return val if isinstance(val, int) and not isinstance(val, bool) else default

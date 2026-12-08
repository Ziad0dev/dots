"""HTTP helpers, constants, and typed JSON utilities for lkml-tracker."""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta

USER_AGENT = "lkml-tracker/0.2 (+https://github.com/Ziad0dev/LKML)"
KERNEL_RELEASES = "https://www.kernel.org/releases.json"
NIXPKGS_KERNELS = (
    "https://raw.githubusercontent.com/NixOS/nixpkgs/master/"
    "pkgs/os-specific/linux/kernel/kernels-org.json"
)
PROMETHEUS = "https://prometheus.nixos.org/api/v1/query"
GITHUB = "https://api.github.com"
DISCOURSE = "https://discourse.nixos.org"
ZIGGIT = "https://ziggit.dev"
ZIG_INDEX = "https://ziglang.org/download/index.json"
CODEBERG = "https://codeberg.org/api/v1"
REPOLOGY = "https://repology.org/api/v1/project"
TINYGRAD = "/repos/tinygrad/tinygrad"
BOUNTY_SHEET = (
    "https://docs.google.com/spreadsheets/d/"
    "1WKHbT-7KOgjEawq5h5Ic1qUWzpfAzuD_J06N1JwOCGs/edit?usp=sharing"
)
LKML_WINDOW = timedelta(hours=24)
MIN_REFRESH = 30  # seconds: ?refresh=1 can't hit an upstream more often than this
RETRY_AFTER = 60  # seconds to wait after a failed fetch before trying that source again
MAX_RESPONSE_BYTES = 16 << 20

# seconds each source stays cached
TTL: dict[str, int] = {
    "system": 60,
    "kernel": 900,
    "channels": 600,
    "lkml": 1200,
    "kernel-prs": 600,
    "discourse": 600,
    "nix": 3600,
    "zig": 1800,
    "ziggit": 900,
    "tinygrad": 1800,
}

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type JsonDict = dict[str, JsonValue]

FETCH_ERRORS = (
    OSError,
    urllib.error.URLError,
    ValueError,
    KeyError,
    TypeError,
    ET.ParseError,
)


def as_dict(val: JsonValue) -> JsonDict:
    if not isinstance(val, dict):
        raise TypeError(f"expected JSON object, got {type(val).__name__}")
    return val


def as_list(val: JsonValue) -> list[JsonValue]:
    if not isinstance(val, list):
        raise TypeError(f"expected JSON array, got {type(val).__name__}")
    return val


def as_str(val: JsonValue, default: str = "") -> str:
    return val if isinstance(val, str) else default


def as_int(val: JsonValue, default: int = 0) -> int:
    return val if isinstance(val, int) and not isinstance(val, bool) else default


def as_bool(val: JsonValue, default: bool = False) -> bool:
    return val if isinstance(val, bool) else default


def get_dict(obj: JsonDict, key: str) -> JsonDict:
    val = obj.get(key)
    return val if isinstance(val, dict) else {}


def get_list(obj: JsonDict, key: str) -> list[JsonValue]:
    val = obj.get(key)
    return val if isinstance(val, list) else []


def get(url: str, headers: dict[str, str] | None = None) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, **(headers or {})})
    with urllib.request.urlopen(req, timeout=30) as resp:
        raw: bytes = resp.read(MAX_RESPONSE_BYTES + 1)
    if len(raw) > MAX_RESPONSE_BYTES:
        raise ValueError(f"response from {url} exceeded {MAX_RESPONSE_BYTES} bytes")
    return raw


def get_json(url: str, headers: dict[str, str] | None = None) -> JsonValue:
    parsed: JsonValue = json.loads(get(url, headers))
    return parsed


def github(path: str) -> JsonValue:
    headers = {"Accept": "application/vnd.github+json"}
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return get_json(GITHUB + path, headers)


def codeberg(path: str) -> JsonValue:
    return get_json(CODEBERG + path)


def version_key(ver: str) -> tuple[int, ...]:
    return tuple(int(n) for n in re.findall(r"\d+", ver))


def repology_nixpkgs(project: str) -> str:
    """Newest version of a project in nixpkgs unstable, per repology; '' if unknown."""
    try:
        items = as_list(get_json(f"{REPOLOGY}/{project}"))
        versions = [
            as_str(as_dict(r).get("version"))
            for r in items
            if as_str(as_dict(r).get("repo")) == "nix_unstable"
        ]
    except FETCH_ERRORS as err:
        # repology is rate limited and sometimes slow; this is a nice-to-have
        print(f"repology {project}: {err}", file=sys.stderr)
        return ""
    return max(versions, key=version_key, default="")


def parse_time(iso: str) -> datetime:
    return datetime.fromisoformat(iso.replace("Z", "+00:00"))

"""Shared constants, typed JSON helpers, HTTP/aria2 download utilities."""

from __future__ import annotations

import email.utils
import hashlib
import json
import os
import re
import shutil
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

CATALOG = os.environ.get(
    "OFFLINE_KIWIX_CATALOG", "https://opds.library.kiwix.org/catalog/v2/entries"
)
BUILDS = os.environ.get(
    "OFFLINE_PROTOMAPS_BUILDS", "https://build-metadata.protomaps.dev/builds.json"
)
PLANET = os.environ.get("OFFLINE_PROTOMAPS_PLANET", "https://build.protomaps.com/{key}")
FDROID = os.environ.get("OFFLINE_FDROID_REPO", "https://f-droid.org/repo")
GEOFABRIK = os.environ.get("OFFLINE_GEOFABRIK", "https://download.geofabrik.de")
PHOTON_DUMPS = os.environ.get("OFFLINE_PHOTON_DUMPS", "https://download1.graphhopper.com/public")
PHOTON_DUMP_VERSION = "1.0"  # the dump format photon 1.x imports
ATOM = {"a": "http://www.w3.org/2005/Atom"}
FLAVOURS = ("maxi", "nopic", "mini")
USER_AGENT = "offline-sync (NixOS)"
GIB = 1 << 30
# releases are dated YYYY-MM, with a letter for a re-release (2026-11a)
DATED = re.compile(r"^(?P<book>.+)_(?P<date>\d{4}-\d{2}[a-z]?)\.zim$")

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type JsonDict = dict[str, JsonValue]

NET_ERRORS = (OSError, urllib.error.URLError, ValueError, KeyError, TypeError, ET.ParseError)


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


def load_json(text: str) -> JsonValue:
    parsed: JsonValue = json.loads(text)
    return parsed


def load_manifest(path: Path) -> dict[str, str]:
    if not path.exists():
        return {}
    raw = as_dict(load_json(path.read_text(encoding="utf-8")))
    return {k: as_str(v) for k, v in raw.items()}


def log(message: str) -> None:
    print(message, flush=True)


def check_http_url(url: str) -> str:
    scheme = urllib.parse.urlparse(url).scheme.lower()
    if scheme not in ("http", "https"):
        raise ValueError(f"unsupported URL scheme: {url!r}")
    return url


def fetch(url: str, attempts: int = 4, max_bytes: int = 4 << 20) -> bytes:
    check_http_url(url)
    for attempt in range(attempts):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(request, timeout=60) as response:
                data: bytes = response.read(max_bytes + 1)
            if len(data) > max_bytes:
                raise ValueError(f"response exceeded {max_bytes} bytes")
            return data
        except (OSError, urllib.error.URLError, ValueError) as error:
            if attempt == attempts - 1:
                raise
            log(f"  retrying {url} ({error})")
            time.sleep(5 * 2**attempt)
    raise AssertionError("unreachable")


def aria2(url: str, directory: Path, limit: str, *extra: str, resume: bool = True) -> bool:
    check_http_url(url)
    command = [
        "aria2c",
        f"--dir={directory}",
        f"--continue={'true' if resume else 'false'}",
        "--file-allocation=none",
        "--auto-file-renaming=false",
        "--max-connection-per-server=4",
        "--split=4",
        "--min-split-size=64M",
        "--console-log-level=error",
        "--show-console-readout=false",
        "--summary-interval=900",
        "--download-result=hide",
        f"--max-overall-download-limit={limit}",
        f"--user-agent={USER_AGENT}",
        *extra,
        "--",
        url,
    ]
    return subprocess.run(command, check=False).returncode == 0


def free_space(directory: Path) -> int:
    return shutil.disk_usage(directory).free


def write_atomic(path: Path, text: str) -> None:
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def file_hash(path: Path, algorithm: str) -> str:
    digest = hashlib.new(algorithm)
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def _probe_remote_mtime(url: str, target: Path) -> tuple[bool, float | None]:
    """Return (already_current, remote_mtime) via HTTP HEAD."""
    if not target.exists():
        return False, None
    try:
        request = urllib.request.Request(url, method="HEAD", headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(request, timeout=60) as response:
            size = int(response.headers.get("Content-Length") or 0)
            stamp = response.headers.get("Last-Modified")
        if not stamp:
            return False, None
        modified = email.utils.parsedate_to_datetime(stamp).timestamp()
        stat = target.stat()
        up_to_date = abs(stat.st_mtime - modified) < 2 and (not size or stat.st_size == size)
        return up_to_date, modified
    except (OSError, urllib.error.URLError, ValueError, TypeError):
        return False, None


def _download_newer(url: str, target: Path, limit: str, sha256: str | None) -> bool:
    check_http_url(url)
    up_to_date, modified = _probe_remote_mtime(url, target)
    if up_to_date:
        return True
    part = target.with_name(target.name + ".part")
    part.unlink(missing_ok=True)
    part.with_name(part.name + ".aria2").unlink(missing_ok=True)
    extra = [f"--out={part.name}", "--allow-overwrite=true", "--remote-time=true"]
    if sha256:
        extra.append(f"--checksum=sha-256={sha256}")
    if not aria2(url, target.parent, limit, *extra, resume=False):
        part.unlink(missing_ok=True)
        part.with_name(part.name + ".aria2").unlink(missing_ok=True)
        return False
    if modified is not None:
        os.utime(part, (modified, modified))
    os.replace(part, target)
    return True


def download(
    url: str, target: Path, limit: str, sha256: str | None = None, newer: bool = False
) -> bool:
    """Download `url` to `target`, checked against `sha256` when given."""
    target.parent.mkdir(parents=True, exist_ok=True)
    if newer:
        return _download_newer(url, target, limit, sha256)
    extra = [f"--out={target.name}"]
    if sha256:
        extra.append(f"--checksum=sha-256={sha256}")
    return aria2(url, target.parent, limit, *extra, resume=True)


def forget(manifest: dict[str, str], keep: dict[str, str], root: Path) -> None:
    """Delete files a manifest lists that `keep` no longer does."""
    for key, path in sorted(manifest.items()):
        if keep.get(key) != path and (root / path).exists():
            log(f"  removing {path} (no longer configured)")
            (root / path).unlink()

"""Configuration loading, content JSON cache, timezone helpers, and typed JSON utilities."""

from __future__ import annotations

import contextlib
import json
import os
import sys
import threading
from datetime import UTC, date, datetime
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STATIC = os.path.join(ROOT, "static")
STATIC_REAL = os.path.realpath(STATIC)
DB_PATH = os.environ.get("DB_PATH", os.path.join(ROOT, "data.db"))
CONFIG_PATH = os.environ.get("CONFIG_PATH", os.path.join(ROOT, "config.json"))
CONTENT_DIR = os.environ.get("CONTENT_DIR", os.path.join(ROOT, "content"))

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None
type JsonDict = dict[str, JsonValue]

_cfg: JsonDict | None = None
_cfg_stamp: float | None = None
_cfg_lock = threading.Lock()
_last_good: dict[str, JsonValue] = {}


def as_dict(val: JsonValue) -> JsonDict:
    return val if isinstance(val, dict) else {}


def as_list(val: JsonValue) -> list[JsonValue]:
    return val if isinstance(val, list) else []


def as_str(val: JsonValue, default: str = "") -> str:
    return val if isinstance(val, str) else default


def as_int(val: JsonValue, default: int = 0) -> int:
    return val if isinstance(val, int) and not isinstance(val, bool) else default


def as_float(val: JsonValue) -> float | None:
    if isinstance(val, bool):
        return None
    if isinstance(val, (int, float)):
        return float(val)
    return None


def as_bool(val: JsonValue, default: bool = False) -> bool:
    return val if isinstance(val, bool) else default


def _coerce_env(current: JsonValue, env: str) -> JsonValue:
    if isinstance(current, bool):
        return env.strip().lower() in ("1", "true", "yes", "on")
    if isinstance(current, float):
        return float(env)
    if isinstance(current, int):
        return int(env)
    return env


def load_config() -> JsonDict:
    with open(CONFIG_PATH, encoding="utf-8") as fh:
        raw: JsonValue = json.load(fh)
    cfg = dict(as_dict(raw))
    for key, current in list(cfg.items()):
        env = os.environ.get("SITE_" + key.upper())
        if env is not None:
            cfg[key] = _coerce_env(current, env)
    return cfg


def get_cfg() -> JsonDict:
    global _cfg, _cfg_stamp
    with _cfg_lock:
        if _cfg is None:
            _cfg = load_config()
            _cfg_stamp = os.path.getmtime(CONFIG_PATH)
        return _cfg


def refresh_config() -> None:
    """Pick up config.json edits without a restart."""
    global _cfg, _cfg_stamp
    try:
        stamp = os.path.getmtime(CONFIG_PATH)
    except OSError:
        return
    with _cfg_lock:
        if _cfg is not None and stamp == _cfg_stamp:
            return
        with contextlib.suppress(OSError, ValueError):
            _cfg = load_config()
            _cfg_stamp = stamp


def load_json(name: str, default: JsonValue) -> JsonValue:
    """A broken content file costs that one file, never the page."""
    path = os.path.join(CONTENT_DIR, name)
    if not os.path.exists(path):
        return default
    try:
        with open(path, encoding="utf-8") as fh:
            value: JsonValue = json.load(fh)
    except (ValueError, OSError) as err:
        sys.stderr.write(f"!! {name} is broken, using the last good copy: {err}\n")
        return _last_good.get(name, default)
    _last_good[name] = value
    return value


def tz(name: str) -> ZoneInfo | None:
    try:
        return ZoneInfo(name)
    except (ZoneInfoNotFoundError, ValueError, KeyError):
        return None


def her_now() -> datetime:
    return datetime.now(tz(as_str(get_cfg().get("her_timezone"))))


def her_today() -> date:
    return her_now().date()


def day_index() -> int:
    start = date.fromisoformat(as_str(get_cfg().get("start_date")))
    return (her_today() - start).days


def utc_now_iso() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def str_field(data: JsonDict, key: str, default: str = "") -> str | None:
    val = data.get(key)
    if val is None:
        return default
    if not isinstance(val, str):
        return None
    return val.strip()

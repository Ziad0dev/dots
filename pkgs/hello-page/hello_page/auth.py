"""Authentication, signed cookies, constant-time comparison, and rate limiting."""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import threading
import time

from hello_page.config import as_str, get_cfg

_PROCESS_SECRET = secrets.token_bytes(32)
ADMIN_SESSION_TTL = 7 * 24 * 3600  # 7 days
_auth_lock = threading.Lock()
_auth_ip_fails: dict[str, tuple[int, float]] = {}  # ip -> (fail_count, blocked_until)
_auth_global_count = 0
_auth_global_until = 0.0


def signing_secret() -> bytes:
    cfg = get_cfg()
    secret = as_str(cfg.get("cookie_secret")).strip()
    if secret and secret != "change-me":
        return secret.encode("utf-8")
    pw = as_str(cfg.get("admin_password")).strip()
    if pw and pw != "change-me":
        return pw.encode("utf-8")
    return _PROCESS_SECRET


def same_secret(a: object, b: object) -> bool:
    """Constant-time equality for two strings, safe for non-ASCII inputs."""
    return hmac.compare_digest(
        str(a).encode("utf-8", "replace"), str(b).encode("utf-8", "replace")
    )


def cookie_value() -> str:
    mac = hmac.new(signing_secret(), b"guest", hashlib.sha256).digest()
    return base64.urlsafe_b64encode(mac).decode().rstrip("=")


def make_admin_token(now: float | None = None) -> str:
    exp = int((now if now is not None else time.time()) + ADMIN_SESSION_TTL)
    payload = str(exp)
    mac = hmac.new(signing_secret(), f"admin:{payload}".encode(), hashlib.sha256).digest()
    sig = base64.urlsafe_b64encode(mac).decode().rstrip("=")
    return f"{payload}.{sig}"


def verify_admin_token(token: object, now: float | None = None) -> bool:
    if not isinstance(token, str) or "." not in token:
        return False
    payload, _, sig = token.partition(".")
    if not payload.isdigit():
        return False
    if int(payload) < int(now if now is not None else time.time()):
        return False
    mac = hmac.new(signing_secret(), f"admin:{payload}".encode(), hashlib.sha256).digest()
    expected = base64.urlsafe_b64encode(mac).decode().rstrip("=")
    return same_secret(sig, expected)


def guest_gate_on() -> bool:
    return bool(as_str(get_cfg().get("guest_token")).strip())


def admin_auth_enabled() -> bool:
    wanted = as_str(get_cfg().get("admin_password"))
    return bool(wanted) and wanted != "change-me"


def check_password(given: object) -> bool:
    if not admin_auth_enabled() or not isinstance(given, str):
        return False
    return same_secret(given, as_str(get_cfg().get("admin_password")))


def auth_blocked(ip: str) -> bool:
    now = time.monotonic()
    with _auth_lock:
        if now < _auth_global_until:
            return True
        entry = _auth_ip_fails.get(ip)
        return bool(entry and now < entry[1])


def record_auth_failure(ip: str) -> None:
    global _auth_global_count, _auth_global_until
    now = time.monotonic()
    with _auth_lock:
        if len(_auth_ip_fails) > 1000:
            for key in [k for k, v in _auth_ip_fails.items() if v[1] <= now]:
                del _auth_ip_fails[key]
        count = _auth_ip_fails.get(ip, (0, 0.0))[0] + 1
        delay = min(300.0, 0.5 * (2 ** min(count - 1, 9)))
        _auth_ip_fails[ip] = (count, now + delay)
        _auth_global_count += 1
        if _auth_global_count >= 5:
            gdelay = min(60.0, 0.5 * (2 ** min(_auth_global_count - 5, 7)))
            _auth_global_until = max(_auth_global_until, now + gdelay)


def record_auth_success(ip: str) -> None:
    global _auth_global_count, _auth_global_until
    with _auth_lock:
        _auth_ip_fails.pop(ip, None)
        _auth_global_count = 0
        _auth_global_until = 0.0

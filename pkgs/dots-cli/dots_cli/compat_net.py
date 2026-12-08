"""Network and shell-control shims for dots-compat."""

from __future__ import annotations

import subprocess
import sys
import urllib.error
import urllib.request

from .common import exec_cmd, parse_json, require_cmd, run_cmd, xdg_state_home


def _systemctl_active(unit: str, *, user: bool) -> bool:
    cmd = ["systemctl", "--user", "is-active", "--quiet", unit] if user else ["systemctl", "is-active", "--quiet", unit]
    try:
        return run_cmd(cmd, check=False).code == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def _http_get_text(url: str, *, timeout: float, headers: dict[str, str] | None = None) -> str | None:
    req = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.read(1_048_576).decode("utf-8", errors="replace")
    except (OSError, urllib.error.URLError, TimeoutError, ValueError):
        return None


def shim_qbt(_args: list[str]) -> int:
    base = "http://192.168.15.1:8081"
    raw_info = _http_get_text(f"{base}/api/v2/transfer/info", timeout=2.0)
    if not raw_info:
        print("off")
        return 0
    try:
        info = parse_json(raw_info)
    except ValueError:
        info = {}
    dl = info.get("dl_info_speed", 0) if isinstance(info, dict) else 0
    up = info.get("up_info_speed", 0) if isinstance(info, dict) else 0
    raw_torrents = _http_get_text(f"{base}/api/v2/torrents/info?filter=downloading", timeout=2.0)
    count = 0
    if raw_torrents:
        try:
            parsed = parse_json(raw_torrents)
            count = len(parsed) if isinstance(parsed, list) else 0
        except ValueError:
            count = 0
    print(f"{count} {dl or 0} {up or 0}")
    return 0


def shim_weather(_args: list[str]) -> int:
    text = _http_get_text(
        "https://wttr.in?format=%l:+%c+%t+%w",
        timeout=3.0,
        headers={"User-Agent": "curl/8.0"},
    )
    if text:
        sys.stdout.write(text)
    return 0


def _shell_notifications(action: str) -> int:
    if action == "ping":
        print("ok")
        return 0
    if action == "status":
        state = xdg_state_home() / "dots" / "notifications.json"
        if state.is_file():
            sys.stdout.write(state.read_text(encoding="utf-8", errors="replace"))
        else:
            sys.stdout.write('{"dnd":false}\n')
        return 0
    return 1


def shim_shell(args: list[str]) -> int:
    sub = args[0] if args else ""
    arg2 = args[1] if len(args) > 1 else ""
    if sub == "lock":
        require_cmd("dots-lock")
        exec_cmd(["dots-lock"])
    if sub == "restart":
        return subprocess.run(["systemctl", "--user", "restart", "quickshell"], check=False).returncode
    if sub == "notifications":
        return _shell_notifications(arg2)
    if sub == "idle":
        if arg2 != "status":
            return 1
        print("on" if _systemctl_active("hypridle.service", user=True) else "off")
    return 0

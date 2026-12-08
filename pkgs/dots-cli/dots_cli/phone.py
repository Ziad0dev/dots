"""Desktop phone integration via KDE Connect, scrcpy, QR, and Quick Share (ports scripts/dots-phone.sh)."""

from __future__ import annotations

import json
import os
import re
import shutil
import sys
import tempfile
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, NoReturn, assert_never

from .common import CliError, CmdSpec, NotifyOpts, atomic_write_text, exec_cmd, notify, parse_json, run_cmd

WIFI_ESCAPE_RE = re.compile(r'([\\;,: "])'.replace(" ", ""))
USAGE = """\
usage: dots-phone COMMAND
  ring | send [FILE...] | send-clipboard | sms | pair      KDE Connect (Android, iPhone)
  mirror | webcam [back|front|stop]                        scrcpy (Android)
  qr [TEXT] | wifi-qr                                      QR codes (any phone)
  quickshare                                               Android Quick Share"""

type PhoneAction = Literal[
    "ring", "send", "send-clipboard", "sms", "pair",
    "mirror", "webcam", "qr", "wifi-qr", "quickshare",
]


@dataclass(frozen=True, slots=True)
class ActionCmd:
    kind: Literal["action"]
    action: PhoneAction
    args: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class UnknownCmd:
    kind: Literal["unknown"]
    name: str


type PhoneCommand = ActionCmd | HelpCmd | UnknownCmd


def _phone_notify(summary: str, body: str = "") -> None:
    notify(summary, body, opts=NotifyOpts(app_name="Phone", icon="phone"))


def _phone_die(summary: str, detail: str = "") -> NoReturn:
    _phone_notify(summary, detail)
    msg = f"{summary} {detail}".rstrip()
    print(f"dots-phone: {msg}", file=sys.stderr)
    raise CliError("", code=1)


def _parse_command(argv: list[str]) -> PhoneCommand:
    if not argv or argv[0] in ("", "-h", "--help", "help"):
        return HelpCmd()
    sub, rest = argv[0], tuple(argv[1:])
    actions: dict[str, PhoneAction] = {
        "ring": "ring",
        "send": "send",
        "send-clipboard": "send-clipboard",
        "sms": "sms",
        "pair": "pair",
        "mirror": "mirror",
        "webcam": "webcam",
        "qr": "qr",
        "wifi-qr": "wifi-qr",
        "quickshare": "quickshare",
    }
    act = actions.get(sub)
    if act is not None:
        return ActionCmd(kind="action", action=act, args=rest)
    return UnknownCmd(kind="unknown", name=sub)


def _list_kde_devices() -> list[tuple[str, str]]:
    res = run_cmd(["kdeconnect-cli", "--list-available", "--id-name-only"], check=False)
    pairs: list[tuple[str, str]] = []
    for line in res.stdout.splitlines():
        if line.strip():
            dev_id, _, dev_name = line.partition(" ")
            pairs.append((dev_id, dev_name or dev_id))
    return pairs


def _kde_device() -> str | None:
    pairs = _list_kde_devices()
    if not pairs:
        _phone_die(
            "No phone connected",
            "Open KDE Connect on the phone (same network) and pair it: dots-phone pair",
        )
    if len(pairs) == 1:
        return pairs[0][0]
    menu_input = "\n".join(name for _, name in pairs) + "\n"
    pick_res = run_cmd(
        ["fuzzel", "--dmenu", "--prompt", "Phone \u203a ", "--lines", str(len(pairs))],
        check=False,
        spec=CmdSpec(input_text=menu_input),
    )
    picked = pick_res.stdout.strip()
    if pick_res.code != 0 or not picked:
        return None
    by_name = {name: dev_id for dev_id, name in pairs}
    return by_name.get(picked)


def _adb_ready() -> None:
    if run_cmd(["adb", "get-state"], check=False).code != 0:
        _phone_die(
            "No Android phone over adb",
            "Plug it in with USB debugging on (Developer options),"
            " or pair Wireless debugging: adb pair, then adb connect",
        )


def _clipboard_text() -> str:
    res = run_cmd(["wl-paste", "--no-newline", "--type", "text"], check=False)
    return res.stdout if res.code == 0 else ""


def _show_qr(text: str) -> None:
    if not text:
        _phone_die("Nothing to encode", "Copy something first, or: dots-phone qr TEXT")
    tmp_base = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    qr_dir = Path(tempfile.mkdtemp(prefix="dots-qr.", dir=tmp_base))
    try:
        png = qr_dir / "dots-qr.png"
        run_cmd(
            ["qrencode", "--size", "12", "--margin", "2", "--output", str(png)],
            spec=CmdSpec(input_text=text),
        )
        run_cmd(["imv", str(png)], check=False, capture=False)
    finally:
        shutil.rmtree(qr_dir, ignore_errors=True)


def _wifi_escape(val: str) -> str:
    return WIFI_ESCAPE_RE.sub(r"\\\1", val)


def _cmd_ring(_args: tuple[str, ...]) -> int:
    dev_id = _kde_device()
    if dev_id:
        run_cmd(["kdeconnect-cli", "--device", dev_id, "--ring"], capture=False)
    return 0


def _pick_files_zenity() -> list[str]:
    res = run_cmd(
        ["zenity", "--file-selection", "--multiple", "--separator=\n", "--title", "Send to phone"],
        check=False,
    )
    if res.code != 0 or not res.stdout.strip():
        return []
    return [ln for ln in res.stdout.splitlines() if ln]


def _cmd_send(args: tuple[str, ...]) -> int:
    dev_id = _kde_device()
    if not dev_id:
        return 0
    files = list(args) if args else _pick_files_zenity()
    if not files:
        return 0
    for item in files:
        p = Path(item)
        if not p.exists():
            _phone_die("No such file", item)
        run_cmd(["kdeconnect-cli", "--device", dev_id, "--share", str(p.resolve())], capture=False)
    _phone_notify("Sent to phone", f"{len(files)} file(s)")
    return 0


def _cmd_send_clipboard(_args: tuple[str, ...]) -> int:
    text = _clipboard_text()
    if not text:
        _phone_die("The clipboard has no text")
    dev_id = _kde_device()
    if not dev_id:
        return 0
    run_cmd(["kdeconnect-cli", "--device", dev_id, "--share-text", text], capture=False)
    _phone_notify("Clipboard sent to phone")
    return 0


def _cmd_sms(_args: tuple[str, ...]) -> int:
    exec_cmd(["kdeconnect-sms"])


def _cmd_pair(_args: tuple[str, ...]) -> int:
    exec_cmd(["kdeconnect-app"])


def _cmd_mirror(_args: tuple[str, ...]) -> int:
    _adb_ready()
    exec_cmd(["scrcpy", "--stay-awake", "--window-title", "Phone"])


def _cmd_webcam(args: tuple[str, ...]) -> int:
    unit = "dots-phone-webcam"
    active = run_cmd(["systemctl", "--user", "is-active", "--quiet", unit], check=False).code == 0
    arg = args[0] if args else ""
    if active or arg == "stop":
        run_cmd(["systemctl", "--user", "stop", unit], check=False)
        _phone_notify("Phone camera off")
        return 0
    facing = arg or "back"
    if facing not in ("back", "front"):
        _phone_die("webcam: back, front or stop")
    dev = os.environ.get("DOTS_PHONE_WEBCAM") or "/dev/video42"
    if not Path(dev).exists():
        _phone_die(
            f"No {dev}",
            "The v4l2loopback module loads at boot (modules/phone.nix): reboot after the switch",
        )
    _adb_ready()
    run_cmd(
        [
            "systemd-run", "--user", "--quiet", "--collect", f"--unit={unit}",
            "scrcpy", "--video-source=camera", f"--camera-facing={facing}",
            "--no-audio", "--no-window", f"--v4l2-sink={dev}",
        ],
        capture=False,
    )
    _phone_notify("Phone camera on", 'Pick "Phone camera" in the app; dots-phone webcam again stops it')
    return 0


def _cmd_qr(args: tuple[str, ...]) -> int:
    text = args[0] if (args and args[0]) else _clipboard_text()
    _show_qr(text)
    return 0


def _active_wifi_connection() -> str:
    res = run_cmd(["nmcli", "-t", "-f", "TYPE,NAME", "connection", "show", "--active"], check=False)
    for line in res.stdout.splitlines():
        if line.startswith("802-11-wireless:"):
            return line.removeprefix("802-11-wireless:").replace(r"\:", ":").replace(r"\\", "\\")
    return ""


def _cmd_wifi_qr(_args: tuple[str, ...]) -> int:
    conn = _active_wifi_connection()
    if not conn:
        _phone_die("Not on Wi-Fi", "This computer has no active Wi-Fi connection to share")
    ssid = run_cmd(["nmcli", "-g", "802-11-wireless.ssid", "connection", "show", "--", conn]).stdout.rstrip("\n")
    psk = run_cmd(
        ["nmcli", "--show-secrets", "-g", "802-11-wireless-security.psk", "connection", "show", "--", conn]
    ).stdout.rstrip("\n")
    esc_ssid = _wifi_escape(ssid)
    payload = (
        f"WIFI:T:WPA;S:{esc_ssid};P:{_wifi_escape(psk)};;"
        if psk
        else f"WIFI:T:nopass;S:{esc_ssid};;"
    )
    _show_qr(payload)
    return 0


def _rquickshare_running() -> bool:
    my_pid = os.getpid()
    proc_root = Path("/proc")
    if not proc_root.is_dir():
        return run_cmd(["pgrep", "-x", "rquickshare"], check=False).code == 0
    for entry in proc_root.iterdir():
        if entry.name.isdigit() and int(entry.name) != my_pid:
            try:
                if (entry / "comm").read_text(encoding="utf-8").strip() == "rquickshare":
                    return True
            except OSError:
                continue
    return False


def _write_rquickshare_port(settings_file: Path, port: int) -> None:
    settings_file.parent.mkdir(parents=True, exist_ok=True)
    data: dict[str, object] | None = None
    if settings_file.is_file() and settings_file.stat().st_size > 0:
        try:
            loaded = parse_json(settings_file.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                if loaded.get("port") != port:
                    shutil.copy2(settings_file, settings_file.with_name(f"{settings_file.name}.bak"))
                loaded["port"] = port
                atomic_write_text(settings_file, json.dumps(loaded, indent=2) + "\n")
                return
        except (OSError, json.JSONDecodeError):
            data = None
    if data is None:
        atomic_write_text(settings_file, json.dumps({"port": port}, indent=2) + "\n")


def _cmd_quickshare(_args: tuple[str, ...]) -> int:
    if _rquickshare_running():
        _phone_notify("Quick Share is already running", "It's in the tray")
        return 0
    raw_port = os.environ.get("DOTS_QUICKSHARE_PORT") or "53320"
    if not raw_port.isdigit():
        _phone_die("Bad DOTS_QUICKSHARE_PORT", raw_port)
    settings = Path.home() / ".local" / "share" / "dev.mandre.rquickshare" / ".settings.json"
    _write_rquickshare_port(settings, int(raw_port))
    exec_cmd(["rquickshare"])
    return 0


DISPATCH: dict[PhoneAction, Callable[[tuple[str, ...]], int]] = {
    "ring": _cmd_ring, "send": _cmd_send, "send-clipboard": _cmd_send_clipboard,
    "sms": _cmd_sms, "pair": _cmd_pair, "mirror": _cmd_mirror,
    "webcam": _cmd_webcam, "qr": _cmd_qr, "wifi-qr": _cmd_wifi_qr, "quickshare": _cmd_quickshare,
}


def run_phone(argv: list[str]) -> int:
    """Entrypoint for dots-phone."""
    try:
        cmd = _parse_command(argv)
        match cmd:
            case ActionCmd(action=action, args=args):
                return DISPATCH[action](args)
            case HelpCmd():
                print(USAGE)
                return 0
            case UnknownCmd(name=name):
                print(f"dots-phone: unknown command '{name}' (dots-phone --help)", file=sys.stderr)
                return 2
            case _ as unreachable:
                assert_never(unreachable)
    except CliError as err:
        if err.message:
            print(f"dots-phone: {err.message}", file=sys.stderr)
        return err.code

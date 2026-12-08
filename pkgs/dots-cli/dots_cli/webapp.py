"""Manage websites installed as standalone desktop apps (dots-webapp)."""

from __future__ import annotations

import http.client
import os
import re
import ssl
import sys
import urllib.parse
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    atomic_write_bytes,
    atomic_write_text,
    die,
    exec_cmd,
    require_cmd,
    xdg_data_home,
)

USAGE = (
    "usage: dots-webapp "
    "{install NAME URL [ICON-URL] | remove NAME | list | open NAME | add | pick-remove}"
)
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._+-]{0,39}$")
HTTPS_URL_RE = re.compile(r"^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[^\s]*)?$")
LOCAL_HTTP_RE = re.compile(r"^http://(localhost|127\.0\.0\.1)(:[0-9]+)?(/[^\s]*)?$")
ICON_URL_RE = re.compile(r"^https://[^\s]+$")
SVG_TAG_RE = re.compile(rb"<svg[\s>]", re.IGNORECASE)
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
MAX_ICON_BYTES = 2_000_000


@dataclass(frozen=True, slots=True)
class InstallCmd:
    name: str
    url: str
    icon_url: str
    kind: Literal["install"] = "install"


@dataclass(frozen=True, slots=True)
class NamedCmd:
    action: Literal["remove", "open"]
    name: str
    kind: Literal["named"] = "named"


@dataclass(frozen=True, slots=True)
class SimpleCmd:
    action: Literal["list", "add", "pick-remove"]
    kind: Literal["simple"] = "simple"


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


type WebappCmd = InstallCmd | NamedCmd | SimpleCmd | HelpCmd


def _https_get_once(url: str, ctx: ssl.SSLContext) -> tuple[int, str, bytes]:
    parsed = urllib.parse.urlsplit(url)
    if parsed.scheme != "https" or not parsed.hostname:
        die("couldn't download the icon")
    path = parsed.path or "/"
    if parsed.query:
        path = f"{path}?{parsed.query}"
    conn = http.client.HTTPSConnection(parsed.hostname, parsed.port or 443, timeout=20.0, context=ctx)
    try:
        conn.request("GET", path, headers={"User-Agent": "dots-webapp/1.0"})
        resp = conn.getresponse()
        loc = resp.getheader("Location") or ""
        data = resp.read(MAX_ICON_BYTES + 1) if resp.status == 200 else b""
        return resp.status, loc, data
    finally:
        conn.close()


def _download_https_bytes(url: str) -> bytes:
    ctx = ssl.create_default_context()
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    current = url
    for _ in range(6):
        try:
            status, loc, payload = _https_get_once(current, ctx)
        except (OSError, http.client.HTTPException, TimeoutError, ValueError):
            die("couldn't download the icon")
        if status == 200 and payload and len(payload) <= MAX_ICON_BYTES:
            return payload
        if status in (301, 302, 303, 307, 308) and loc:
            nxt = urllib.parse.urljoin(current, loc)
            if not nxt.startswith("https://"):
                die("couldn't download the icon")
            current = nxt
            continue
        raise CliError("couldn't download the icon", 1)
    raise CliError("couldn't download the icon", 1)


def _apps_dir() -> Path:
    return xdg_data_home() / "applications"


def _icons_dir() -> Path:
    return xdg_data_home() / "icons" / "hicolor"


def _slug_of(name: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
    if not slug:
        die("the name needs letters or digits")
    return slug[:40]


def _desktop_of(name: str) -> Path:
    return _apps_dir() / f"dots-webapp-{_slug_of(name)}.desktop"


def _valid_url(url: str) -> bool:
    return bool(HTTPS_URL_RE.match(url) or LOCAL_HTTP_RE.match(url))


def _desktop_field(path: Path, key: str) -> str:
    prefix = f"{key}="
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith(prefix):
            return line[len(prefix) :]
    return ""


def _detect_icon_kind(data: bytes) -> tuple[str, str]:
    if data.startswith(PNG_MAGIC):
        return ("256x256/apps", "png")
    head = data[:4096]
    if b"\x00" not in head and SVG_TAG_RE.search(head):
        return ("scalable/apps", "svg")
    raise CliError("the icon is not a PNG or SVG", 1)


def _fetch_icon(url: str, slug: str) -> str:
    if not ICON_URL_RE.match(url):
        die("the icon address must be https")
    data = _download_https_bytes(url)
    subdir, ext = _detect_icon_kind(data)
    base = _icons_dir()
    target = base / subdir / f"dots-webapp-{slug}.{ext}"
    other_sub = "scalable/apps" if ext == "png" else "256x256/apps"
    other_ext = "svg" if ext == "png" else "png"
    atomic_write_bytes(target, data, mode=0o644)
    (base / other_sub / f"dots-webapp-{slug}.{other_ext}").unlink(missing_ok=True)
    return f"dots-webapp-{slug}"


def _cmd_install(name: str, url: str, icon_url: str) -> int:
    if not name or not url:
        die("usage: dots-webapp install NAME URL [ICON-URL]")
    if not NAME_RE.match(name):
        die("keep the name to letters, digits, spaces and . _ + -")
    if not _valid_url(url):
        die("the address must be https:// (or http:// on this machine)")
    slug = _slug_of(name)
    desktop = _desktop_of(name)
    if desktop.is_file():
        existing = _desktop_field(desktop, "Name")
        if existing != name:
            die(f'"{existing}" already uses that name; remove it first')
    icon = _fetch_icon(icon_url, slug) if icon_url else "web-browser"
    entry = (
        "[Desktop Entry]\n"
        "Type=Application\n"
        f"Name={name}\n"
        f"Comment=Web app: {url}\n"
        f"Exec=dots-webapp open {slug}\n"
        f"Icon={icon}\n"
        "Categories=Network;WebBrowser;\n"
        "StartupNotify=true\n"
        f"X-Dots-Url={url}\n"
    )
    atomic_write_text(desktop, entry, mode=0o644)
    return 0


def _cmd_remove(name: str) -> int:
    if not name:
        die("usage: dots-webapp remove NAME")
    slug = _slug_of(name)
    desktop = _desktop_of(name)
    if not desktop.is_file():
        die(f"no web app called {name}")
    desktop.unlink(missing_ok=True)
    (_icons_dir() / "256x256/apps" / f"dots-webapp-{slug}.png").unlink(missing_ok=True)
    (_icons_dir() / "scalable/apps" / f"dots-webapp-{slug}.svg").unlink(missing_ok=True)
    return 0


def _installed_names() -> list[str]:
    apps = _apps_dir()
    if not apps.is_dir():
        return []
    names: list[str] = []
    for path in sorted(apps.glob("dots-webapp-*.desktop")):
        if path.is_file() and (val := _desktop_field(path, "Name")):
            names.append(val)
    return names


def _cmd_open(name: str) -> int:
    if not name:
        die("usage: dots-webapp open NAME")
    desktop = _desktop_of(name)
    if not desktop.is_file():
        die(f"no web app called {name}")
    url = _desktop_field(desktop, "X-Dots-Url")
    if not _valid_url(url):
        die(f"{desktop} has no valid X-Dots-Url")
    browser = os.environ.get("DOTS_WEBAPP_BROWSER") or "helium"
    require_cmd(browser)
    exec_cmd([browser, f"--app={url}"])


def _prompt(text: str, *, optional: bool = False) -> str | None:
    try:
        return input(text)
    except (EOFError, KeyboardInterrupt):
        return "" if optional else None


def _finish_terminal() -> None:
    print()
    _prompt("Enter closes this window.", optional=True)


def _cmd_add() -> int:
    print("A website as an app: its own launcher entry, icon and window.\n")
    name = _prompt("Name (e.g. YouTube Music): ")
    if not name:
        return 0
    url = _prompt("Address (https://\u2026): ")
    if url is None:
        return 0
    print("Icon: an https PNG or SVG address, e.g. from")
    print("  https://github.com/homarr-labs/dashboard-icons (Enter skips)")
    icon = _prompt("Icon address: ", optional=True) or ""
    try:
        _cmd_install(name, url, icon)
        print(f'Installed: "{name}" is in the launcher and the dock\'s app list.')
    except CliError as err:
        print(f"dots-webapp: {err.message}", file=sys.stderr)
    _finish_terminal()
    return 0


def _cmd_pick_remove() -> int:
    items = _installed_names()
    if not items:
        print("No web apps installed.")
        _finish_terminal()
        return 0
    for idx, label in enumerate(items, start=1):
        print(f"{idx:3d}  {label}")
    print()
    choice = _prompt("Remove which (number, Enter cancels): ")
    if choice and choice.isdigit() and 1 <= int(choice) <= len(items):
        target = items[int(choice) - 1]
        try:
            _cmd_remove(target)
            print(f'Removed "{target}".')
        except CliError as err:
            print(f"dots-webapp: {err.message}", file=sys.stderr)
        _finish_terminal()
    return 0


def _parse_cmd(argv: list[str]) -> WebappCmd:
    if not argv:
        raise CliError(USAGE, 1)
    sub = argv[0]
    a1 = argv[1] if len(argv) > 1 else ""
    table: dict[str, WebappCmd] = {
        "-h": HelpCmd(),
        "--help": HelpCmd(),
        "remove": NamedCmd("remove", a1),
        "open": NamedCmd("open", a1),
        "launch": NamedCmd("open", a1),
        "list": SimpleCmd("list"),
        "add": SimpleCmd("add"),
        "pick-remove": SimpleCmd("pick-remove"),
    }
    if sub in table:
        return table[sub]
    if sub in ("install", "create"):
        return InstallCmd(name=a1, url=argv[2] if len(argv) > 2 else "", icon_url=argv[3] if len(argv) > 3 else "")
    raise CliError(USAGE, 1)


def _exec_simple(action: Literal["list", "add", "pick-remove"]) -> int:
    if action == "list":
        for item in _installed_names():
            print(item)
        return 0
    return _cmd_add() if action == "add" else _cmd_pick_remove()


def _execute(cmd: WebappCmd) -> int:
    match cmd:
        case HelpCmd():
            print(USAGE)
            rc = 0
        case InstallCmd(name=n, url=u, icon_url=ic):
            rc = _cmd_install(n, u, ic)
        case NamedCmd(action=act, name=n):
            rc = _cmd_remove(n) if act == "remove" else _cmd_open(n)
        case SimpleCmd(action=act):
            rc = _exec_simple(act)
        case _ as unreachable:
            assert_never(unreachable)
    return rc


def run_webapp(argv: list[str]) -> int:
    """Entrypoint for dots-webapp."""
    try:
        return _execute(_parse_cmd(argv))
    except CliError as err:
        if err.message:
            print(f"dots-webapp: {err.message}", file=sys.stderr)
        return err.code

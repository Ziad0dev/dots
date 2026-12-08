"""Main dispatcher for dots-cli: `dots-cli <command> [args...]`.

Commands are imported lazily so a bar poll that runs `dots-cli qs-dns`
does not pay for importing every other subcommand.
"""

from __future__ import annotations

import importlib
import sys
from collections.abc import Callable
from typing import cast

from .common import CliError

type Handler = Callable[[list[str]], int]

# command name (what the wrapper on PATH is called) -> (module, function)
COMMANDS: dict[str, tuple[str, str]] = {
    "themectl": ("themectl", "run_themectl"),
    "dots-appearance": ("appearance", "run_appearance"),
    "dots-look": ("look", "run_look"),
    "dots-wallpapers": ("wallpapers", "run_wallpapers"),
    "dots-set-wallpaper": ("set_wallpaper", "run_set_wallpaper"),
    "zen-theme-link": ("zen_theme", "run_zen_theme_link"),
    "dots-pdf": ("pdf", "run_pdf"),
    "dots-pdfsign": ("pdfsign", "run_pdfsign"),
    "ranger-scope": ("ranger_scope", "run_ranger_scope"),
    "compat": ("compat", "run_compat"),
    "dots-ghost": ("ghost", "run_ghost"),
    "dots-menu": ("menu", "run_menu"),
    "dots-webapp": ("webapp", "run_webapp"),
    "dots-layout": ("layout", "run_layout"),
    "dots-bar-tools": ("bar_tools", "run_bar_tools"),
    "dots-cloud-backup": ("cloud_backup", "run_cloud_backup"),
    "dots-mail": ("mail", "run_mail"),
    "voxtype": ("voxtype", "run_voxtype"),
    "dots-upstream-watch": ("upstream_watch", "run_upstream_watch"),
    "dots-phone": ("phone", "run_phone"),
    "dots-daw": ("daw", "run_daw"),
    "dots-restic-snapshot": ("backups", "run_restic_snapshot"),
    "hello-page-backup": ("backups", "run_hello_page_backup"),
    "rise-upstream": ("rise_upstream", "run_rise_upstream"),
    "dots-timemachine": ("timemachine", "run_timemachine"),
    "dots-shot": ("shot", "run_shot"),
    "dots-songrec": ("songrec", "run_songrec"),
    "dots-mono": ("audio", "run_mono"),
    "dots-mic-mode": ("audio", "run_mic_mode"),
    "dots-usb-sound": ("audio", "run_usb_sound"),
    "dots-gif": ("media", "run_gif"),
    "dots-media-clip": ("media", "run_media_clip"),
    "github-inbox": ("qs_inbox", "run_github_inbox"),
    "qs-dns": ("qs_helpers", "run_qs_dns"),
    "qs-thumb": ("qs_helpers", "run_qs_thumb"),
    "find-apps": ("qs_apps", "run_find_apps"),
}


def load(name: str) -> Handler | None:
    spec = COMMANDS.get(name)
    if spec is None:
        return None
    module = importlib.import_module(f".{spec[0]}", __package__)
    fn: object = getattr(module, spec[1], None)
    return cast(Handler, fn) if callable(fn) else None


def usage() -> str:
    return "usage: dots-cli <command> [args...]\ncommands: " + " ".join(sorted(COMMANDS))


def _invoke(name: str, handler: Handler, rest: list[str]) -> int:
    try:
        return handler(rest)
    except CliError as err:
        if err.message:
            print(f"{name}: {err.message}", file=sys.stderr)
        return err.code
    except KeyboardInterrupt:
        return 130


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help", "help"):
        print(usage())
        return 0
    name, rest = argv[0], argv[1:]
    handler = load(name)
    if handler is None:
        print(f"dots-cli: unknown command: {name}\n{usage()}", file=sys.stderr)
        return 2
    return _invoke(name, handler, rest)


def cli_entry() -> None:
    sys.exit(main(sys.argv[1:]))


if __name__ == "__main__":
    cli_entry()

"""Wallpaper pack sync (dots-wallpapers)."""

from __future__ import annotations

import os
import re
import shutil
import sys
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import (
    CliError,
    CmdSpec,
    atomic_symlink,
    die,
    run_cmd,
    which,
    xdg_data_home,
    xdg_state_home,
)

WP_USAGE = "usage: dots-wallpapers {sync [dark|light|all]|status|remove}"
DEFAULT_REPO = "https://github.com/dusklinux/images"
GIT_NET_SPEC = CmdSpec(timeout=300.0)
AWWW_RE = re.compile(r"currently displaying: image: (.*)$")

type WallpaperSet = Literal["dark", "light"]
ALL_SETS: tuple[WallpaperSet, ...] = ("dark", "light")


@dataclass(frozen=True, slots=True)
class WpHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class WpSyncCmd:
    sets: tuple[WallpaperSet, ...]
    kind: Literal["sync"] = "sync"


@dataclass(frozen=True, slots=True)
class WpStatusCmd:
    kind: Literal["status"] = "status"


@dataclass(frozen=True, slots=True)
class WpRemoveCmd:
    kind: Literal["remove"] = "remove"


type WallpapersCmd = WpHelpCmd | WpSyncCmd | WpStatusCmd | WpRemoveCmd


def _query_awww_wallpaper() -> Path | None:
    if which("awww") is None:
        return None
    res = run_cmd(["awww", "query"], check=False)
    for line in res.stdout.splitlines():
        if match := AWWW_RE.search(line):
            return Path(match.group(1))
    return None


def current_wallpaper() -> Path | None:
    state = xdg_state_home() / "dots" / "theme"
    for name in ("wallpaper", "current-wallpaper", "background"):
        cand = state / name
        if cand.exists():
            return cand.resolve()
    return _query_awww_wallpaper()


def _parse_sync_sets(arg: str) -> tuple[WallpaperSet, ...]:
    mapping: dict[str, tuple[WallpaperSet, ...]] = {
        "": ("dark",),
        "dark": ("dark",),
        "light": ("light",),
        "all": ("dark", "light"),
    }
    if arg not in mapping:
        die("usage: dots-wallpapers sync [dark|light|all]")
    return mapping[arg]


def parse_wallpapers_cmd(argv: list[str]) -> WallpapersCmd:
    sub = argv[0] if argv else "status"
    if sub in ("-h", "--help"):
        return WpHelpCmd()
    if sub == "sync" and len(argv) <= 2:
        return WpSyncCmd(sets=_parse_sync_sets(argv[1] if len(argv) == 2 else ""))
    if sub == "status" and len(argv) <= 1:
        return WpStatusCmd()
    if sub == "remove" and len(argv) == 1:
        return WpRemoveCmd()
    raise CliError(WP_USAGE, 1)


def _is_valid_image(path: Path) -> bool:
    try:
        with path.open("rb") as fh:
            head = fh.read(4)
    except OSError:
        return False
    return head[:3] == b"\xff\xd8\xff" or head == b"\x89PNG"


def _prune_bad_images(cur_root: str, filenames: list[str]) -> int:
    bad = 0
    for fname in filenames:
        if fname.lower().endswith((".jpg", ".jpeg", ".png")):
            fpath = Path(cur_root) / fname
            if not _is_valid_image(fpath):
                fpath.unlink(missing_ok=True)
                bad += 1
    return bad


def _verify_images(repo_dir: Path) -> None:
    bad = 0
    for cur_root, dirnames, filenames in os.walk(repo_dir, followlinks=False):
        if ".git" in dirnames:
            dirnames.remove(".git")
        bad += _prune_bad_images(cur_root, filenames)
    if bad > 0:
        print(f"dots-wallpapers: removed {bad} files that were not really JPEG/PNG", file=sys.stderr)


def _check_no_upstream_symlinks(repo_dir: Path) -> None:
    res = run_cmd(["git", "-C", str(repo_dir), "ls-tree", "-r", "FETCH_HEAD"])
    for line in res.stdout.splitlines():
        parts = line.split(None, 1)
        if parts and parts[0] == "120000":
            die("upstream now contains symlinks; refusing to check it out")


def _link_sets(repo_dir: Path, wp_dir: Path, sets: Sequence[WallpaperSet]) -> None:
    wp_dir.mkdir(parents=True, exist_ok=True)
    for item in ALL_SETS:
        link = wp_dir / f"dusky-{item}"
        if item in sets:
            atomic_symlink(repo_dir / item, link)
        elif link.is_symlink():
            link.unlink(missing_ok=True)


def _sync_wallpapers(sets: tuple[WallpaperSet, ...]) -> int:
    repo = os.environ.get("DOTS_WALLPAPERS_REPO") or DEFAULT_REPO
    repo_dir = xdg_data_home() / "dots" / "dusky-images"
    if not (repo_dir / ".git").is_dir():
        repo_dir.parent.mkdir(parents=True, exist_ok=True)
        run_cmd(
            [
                "git", "clone", "--depth", "1", "--filter=blob:none",
                "--sparse", "--no-checkout", "-c", "core.symlinks=false",
                "--quiet", repo, str(repo_dir),
            ],
            spec=GIT_NET_SPEC,
        )
    run_cmd(["git", "-C", str(repo_dir), "config", "core.symlinks", "false"])
    run_cmd(["git", "-C", str(repo_dir), "fetch", "--depth", "1", "--quiet", "origin", "main"], spec=GIT_NET_SPEC)
    _check_no_upstream_symlinks(repo_dir)
    run_cmd(["git", "-C", str(repo_dir), "sparse-checkout", "set", *sets])
    run_cmd(["git", "-C", str(repo_dir), "reset", "--hard", "--quiet", "FETCH_HEAD"])
    _verify_images(repo_dir)
    run_cmd(["git", "-C", str(repo_dir), "reflog", "expire", "--expire=now", "--all"])
    run_cmd(["git", "-C", str(repo_dir), "gc", "--prune=now", "--quiet"])
    _link_sets(repo_dir, Path.home() / "Pictures" / "wallpapers", sets)
    return _status_wallpapers()


def _status_wallpapers() -> int:
    repo_dir = xdg_data_home() / "dots" / "dusky-images"
    wp_dir = Path.home() / "Pictures" / "wallpapers"
    if not (repo_dir / ".git").is_dir():
        print("not synced")
        return 0
    for item in ALL_SETS:
        link = wp_dir / f"dusky-{item}"
        if link.is_symlink() and link.is_dir():
            count = sum(1 for entry in link.iterdir() if entry.is_file())
            print(f"{item}: {count} images in {link}")
    du_res = run_cmd(["du", "-sh", str(repo_dir)], check=False)
    disk = du_res.stdout.split()[0] if du_res.code == 0 and du_res.stdout.split() else "0B"
    print(f"on disk: {disk}")
    return 0


def _remove_wallpapers() -> int:
    repo_dir = xdg_data_home() / "dots" / "dusky-images"
    wp_dir = Path.home() / "Pictures" / "wallpapers"
    for item in ALL_SETS:
        (wp_dir / f"dusky-{item}").unlink(missing_ok=True)
    shutil.rmtree(repo_dir, ignore_errors=True)
    print("removed")
    return 0


def run_wallpapers(argv: list[str]) -> int:
    cmd = parse_wallpapers_cmd(argv)
    match cmd:
        case WpHelpCmd():
            print(WP_USAGE)
            return 0
        case WpSyncCmd(sets=sets):
            return _sync_wallpapers(sets)
        case WpStatusCmd():
            return _status_wallpapers()
        case WpRemoveCmd():
            return _remove_wallpapers()
        case _ as unreachable:
            assert_never(unreachable)

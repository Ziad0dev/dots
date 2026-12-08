"""Git checkout time machine for ~/dots (port of scripts/dots-timemachine.sh)."""

from __future__ import annotations

import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import CmdResult, CmdSpec, atomic_write_text, dots_dir, run_cmd

TAG = "dots-timemachine"
USAGE = "usage: dots-timemachine [back|status|<commit>]"


@dataclass(frozen=True, slots=True)
class PickCmd:
    kind: Literal["pick"] = "pick"


@dataclass(frozen=True, slots=True)
class BackCmd:
    kind: Literal["back"] = "back"


@dataclass(frozen=True, slots=True)
class StatusCmd:
    kind: Literal["status"] = "status"


@dataclass(frozen=True, slots=True)
class HelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class TravelCmd:
    commit: str
    kind: Literal["travel"] = "travel"


type TmCommand = PickCmd | BackCmd | StatusCmd | HelpCmd | TravelCmd


@dataclass(frozen=True, slots=True)
class MarkState:
    branch: str
    mode: Literal["stash", "clean"]


def _err(message: str) -> int:
    print(f"dots-timemachine: {message}", file=sys.stderr)
    return 1


def _git(repo: Path, args: list[str], *, check: bool = False) -> CmdResult:
    return run_cmd(["git", *args], check=check, spec=CmdSpec(cwd=repo))


def _parse_command(argv: list[str]) -> TmCommand:
    first = argv[0] if argv else ""
    static: dict[str, TmCommand] = {
        "": PickCmd(),
        "back": BackCmd(),
        "status": StatusCmd(),
        "-h": HelpCmd(),
        "--help": HelpCmd(),
        "help": HelpCmd(),
    }
    return static.get(first, TravelCmd(commit=first))


def _read_mark(mark: Path) -> MarkState:
    lines = mark.read_text(encoding="utf-8").splitlines()
    branch = lines[0].strip() if lines else ""
    raw_mode = lines[1].strip() if len(lines) > 1 else "clean"
    mode: Literal["stash", "clean"] = "stash" if raw_mode == "stash" else "clean"
    return MarkState(branch=branch, mode=mode)


def _is_valid_commit(repo: Path, commit: str) -> bool:
    if not commit or commit.startswith("-"):
        return False
    res = _git(repo, ["rev-parse", "--verify", "--quiet", f"{commit}^{{commit}}"])
    return res.code == 0


def _head_summary(repo: Path, fmt: str) -> str:
    return _git(repo, ["log", "-1", f"--format={fmt}"], check=True).stdout.strip()


def _save_departure(repo: Path, mark: Path) -> str | None:
    branch_res = _git(repo, ["symbolic-ref", "--quiet", "--short", "HEAD"])
    branch = branch_res.stdout.strip()
    if branch_res.code != 0 or not branch:
        _err("HEAD is already detached; switch to a branch first")
        return None
    dirty = bool(_git(repo, ["status", "--porcelain"], check=True).stdout.strip())
    if dirty:
        _git(repo, ["stash", "push", "--include-untracked", "--quiet", "-m", TAG], check=True)
        atomic_write_text(mark, f"{branch}\nstash\n")
    else:
        atomic_write_text(mark, f"{branch}\nclean\n")
    return branch


def _travel(repo: Path, mark: Path, commit: str) -> int:
    if not _is_valid_commit(repo, commit):
        return _err(f"not a valid commit: {commit}")
    if mark.is_file():
        _git(repo, ["switch", "--detach", "--quiet", commit], check=True)
        print(f"now at {_head_summary(repo, '%h %s (%cr)')}")
        return 0
    branch = _save_departure(repo, mark)
    if branch is None:
        return 1
    _git(repo, ["switch", "--detach", "--quiet", commit], check=True)
    print(f"now at {_head_summary(repo, '%h %s (%cr)')}")
    print(f'run "dots-timemachine back" to return to {branch}')
    return 0


def _find_stash_ref(repo: Path) -> str:
    out = _git(repo, ["stash", "list", "--format=%gd %s"], check=True).stdout
    for line in out.splitlines():
        if TAG in line:
            parts = line.split(maxsplit=1)
            return parts[0] if parts else ""
    return ""


def _restore_stash(repo: Path) -> None:
    ref = _find_stash_ref(repo)
    if not ref:
        print(f"warning: the {TAG} stash is gone; nothing to restore", file=sys.stderr)
        return
    indexed = _git(repo, ["stash", "pop", "--index", "--quiet", ref])
    if indexed.code == 0:
        return
    plain = _git(repo, ["stash", "pop", "--quiet", ref])
    if plain.code != 0:
        msg = f"warning: could not re-apply the {TAG} stash; it is kept (git stash list)"
        print(msg, file=sys.stderr)


def _back(repo: Path, mark: Path) -> int:
    if not mark.is_file():
        return _err("not time travelling")
    state = _read_mark(mark)
    if _git(repo, ["status", "--porcelain"], check=True).stdout.strip():
        return _err("the past has uncommitted changes; commit or discard them first")
    _git(repo, ["switch", "--quiet", state.branch], check=True)
    if state.mode == "stash":
        _restore_stash(repo)
    mark.unlink(missing_ok=True)
    print(f"back on {state.branch}")
    return 0


def _pick_commit(repo: Path) -> str:
    fmt = "%C(yellow)%h%C(reset) %C(blue)%cr%C(reset) %s"
    log_res = _git(repo, ["log", "--color=always", f"--format={fmt}"])
    if log_res.code != 0 or not log_res.stdout:
        return ""
    fzf_cmd = [
        "fzf",
        "--ansi",
        "--no-sort",
        "--prompt",
        "travel to > ",
        "--preview",
        "git show --stat --color=always {1}",
        "--preview-window",
        "right,60%",
    ]
    proc = subprocess.run(
        fzf_cmd,
        input=log_res.stdout,
        cwd=repo,
        stdout=subprocess.PIPE,
        text=True,
        check=False,
    )
    if proc.returncode != 0 or not proc.stdout:
        return ""
    tokens = proc.stdout.strip().split()
    return tokens[0] if tokens else ""


def _status(repo: Path, mark: Path) -> int:
    if mark.is_file():
        state = _read_mark(mark)
        print(f"travelling: at {_head_summary(repo, '%h %s')}, home is {state.branch}")
        return 0
    print("at home")
    return 0


def _dispatch_timemachine(cmd: PickCmd | BackCmd | StatusCmd | TravelCmd, repo: Path, mark: Path) -> int:
    match cmd:
        case PickCmd():
            picked = _pick_commit(repo)
            return _travel(repo, mark, picked) if picked else 0
        case BackCmd():
            return _back(repo, mark)
        case StatusCmd():
            return _status(repo, mark)
        case TravelCmd(commit=commit):
            return _travel(repo, mark, commit)
        case _ as unreachable:
            assert_never(unreachable)


def run_timemachine(argv: list[str]) -> int:
    cmd = _parse_command(argv)
    if isinstance(cmd, HelpCmd):
        print(USAGE)
        return 0
    repo = dots_dir()
    if not repo.is_dir():
        return _err(f"no repo at {repo}")
    return _dispatch_timemachine(cmd, repo, repo / ".git" / "dots-timemachine")

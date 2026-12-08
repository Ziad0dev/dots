#!/usr/bin/env python3
"""Every program the bar and the keybinds start must be installed."""

from __future__ import annotations

import getpass
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
from collections.abc import Sequence
from pathlib import Path

REPO = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)
HOST = "nixos"
OPTIONAL: dict[str, str] = {
    "bluetoothctl": "the Bluetooth widget's; Bluetooth is off on this host",
    "iwctl": "the iwd path, taken only when NetworkManager isn't running",
    "dots": "upstream's CLI, a fallback after the dots-* shims",
}
SHELL: frozenset[str] = frozenset({
    "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac",
    "in", "function", "return", "exit", "break", "continue", "local", "export", "readonly",
    "declare", "set", "unset", "shift", "eval", "source", ".", ":", "true", "false", "test",
    "[", "[[", "]]", "]", "echo", "printf", "read", "cd", "pwd", "wait", "kill", "trap",
    "command", "type", "hash", "ulimit", "umask", "let", "alias", "{", "}", "!", "time", "shopt",
})
WRAPPERS: dict[str, tuple[frozenset[str], int]] = {
    "env": (frozenset({"-C", "--chdir", "-u", "--unset", "-S", "--split-string"}), 0),
    "systemd-run": (
        frozenset({
            "-p", "--property", "-u", "--unit", "--description", "-E", "--setenv",
            "--slice", "-M", "--machine", "--working-directory", "--uid", "--gid", "--nice",
        }),
        0,
    ),
    "nice": (frozenset({"-n", "--adjustment"}), 0),
    "timeout": (frozenset({"-s", "--signal", "-k", "--kill-after"}), 1),
    "flock": (frozenset({"-w", "--timeout", "-E", "--conflict-exit-code"}), 1),
    "sudo": (frozenset({"-u", "-g", "-C", "-D", "-h", "-p", "-r", "-t", "-U"}), 0),
    "exec": (frozenset(), 0),
    "setsid": (frozenset(), 0),
    "nohup": (frozenset(), 0),
    "uwsm-app": (frozenset(), 0),
}
PARTIAL = "\0"
STRING = r"""(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)')"""
ARRAY = re.compile(r"(?:\bcommand\s*:\s*|\.command\s*=\s*|execDetached\s*\(\s*)\[")
LUA_CALL = re.compile(r"\b(?:exec_cmd|util\.sh)\s*\(\s*(?:" + STRING + r"|\[\[(.*?)\]\])", re.DOTALL)
ENV_ASSIGN_RE = re.compile(r"^[A-Za-z_]\w*=")
PROG_NAME_RE = re.compile(r"^[\w/][\w./+-]*$")


def built_path() -> tuple[str | None, str]:
    user = os.environ.get("DOTS_USERNAME") or getpass.getuser()
    attrs = [
        f".#nixosConfigurations.{HOST}.config.system.path",
        f'.#nixosConfigurations.{HOST}.config.environment.etc."profiles/per-user/{user}".source',
    ]
    res = subprocess.run(
        ["nix", "build", "--no-link", "--print-out-paths", "--no-warn-dirty", *attrs],
        cwd=REPO, capture_output=True, text=True, check=False,
    )
    if res.returncode != 0:
        return None, "\n".join(res.stderr.strip().splitlines()[-3:])
    return ":".join(["/run/wrappers/bin", *(f"{p}/bin" for p in res.stdout.split())]), ""


def unescape(js: str) -> str:
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), js)


def _skip_wrapper(words: Sequence[str | None], i: int, takes_value: frozenset[str], before: int) -> int:
    i += 1
    while i < len(words) and (cur := words[i]) is not None and cur.startswith("-"):
        i += 1
        if cur == "--":
            break
        if cur in takes_value:
            i += 1
    while i < len(words) and (cur := words[i]) is not None and ENV_ASSIGN_RE.match(cur):
        i += 1
    return i + before


def program_at(words: Sequence[str | None]) -> tuple[int, str | None]:
    i = 0
    while i < len(words):
        w = words[i]
        if w is None or w.endswith(PARTIAL):
            return i, None
        if ENV_ASSIGN_RE.match(w):
            i += 1
        elif w in WRAPPERS:
            takes_value, before = WRAPPERS[w]
            i = _skip_wrapper(words, i, takes_value, before)
        else:
            return i, w
    return i, None


def _split_shell_commands(script: str) -> list[list[str]]:
    cleaned = re.sub(r"\d*>&\d*-?|&>>?", " ", script).replace("\n", ";")
    lexer = shlex.shlex(cleaned, posix=True, punctuation_chars=";&|()")
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:
        return []
    commands: list[list[str]] = []
    words: list[str] = []
    for tok in tokens:
        if tok and set(tok) <= set(";&|()"):
            commands.append(words)
            words = []
        else:
            words.append(tok)
    commands.append(words)
    return commands


def first_words(script: str) -> list[str]:
    guarded = set(re.findall(r"command\s+-v\s+([\w.+-]+)", script))
    guarded |= set(re.findall(r"(?:^|[;{\s])(?:function\s+)?([\w-]+)\s*\(\)\s*\{", script))
    found: list[str] = []
    prefixes = frozenset({"if", "then", "else", "elif", "while", "until", "do", "!", "{", "}"})
    for words in _split_shell_commands(script):
        while words and words[0] in prefixes:
            words = words[1:]
        i, prog = program_at(words)
        if prog is None or prog in guarded:
            continue
        if prog in ("bash", "sh") and i + 2 < len(words) and words[i + 1] == "-c":
            found.extend(first_words(words[i + 2]))
        else:
            found.append(prog)
    return found


def _consume_quoted(src: str, i: int, quote: str) -> tuple[str, int]:
    buf = quote
    i += 1
    while i < len(src):
        ch = src[i]
        buf += ch
        if ch == "\\":
            buf += src[i + 1 : i + 2]
            i += 2
            continue
        i += 1
        if ch == quote:
            break
    return buf, i


def _step_array_char(
    ch: str, depth: int, buf: str, elems: list[str]
) -> tuple[int, str, bool]:
    done = False
    if ch in "([{":
        depth += 1
        buf += ch
    elif ch in ")]}" and depth == 0:
        elems.append(buf)
        done = True
    elif ch in ")]}":
        depth -= 1
        buf += ch
    elif ch == "," and depth == 0:
        elems.append(buf)
        buf = ""
    else:
        buf += ch
    return depth, buf, done


def _raw_array_elems(src: str, start: int) -> list[str]:
    elems: list[str] = []
    buf, depth, i = "", 0, start
    while i < len(src):
        ch = src[i]
        if ch in "\"'`":
            piece, i = _consume_quoted(src, i, ch)
            buf += piece
            continue
        depth, buf, done = _step_array_char(ch, depth, buf, elems)
        if done:
            break
        i += 1
    return elems


def array_at(src: str, start: int) -> list[str | None]:
    out: list[str | None] = []
    for raw in _raw_array_elems(src, start):
        e = raw.strip()
        if not e:
            continue
        m = re.match(STRING, e)
        if m is None:
            out.append(None)
        else:
            lit = unescape(m.group(1) if m.group(1) is not None else m.group(2))
            out.append(lit if m.end() == len(e) else f"{lit}{PARTIAL}")
    return out


def _lua_programs(text: str) -> list[tuple[int, str]]:
    out: list[tuple[int, str]] = []
    for m in LUA_CALL.finditer(text):
        line = text.count("\n", 0, m.start()) + 1
        script = unescape(m.group(1) if m.group(1) is not None else m.group(2)) if (m.group(1) is not None or m.group(2) is not None) else m.group(3)
        out.extend((line, w) for w in first_words(script))
    return out


def programs(text: str, *, lua: bool) -> list[tuple[int, str]]:
    if lua:
        return _lua_programs(text)
    out: list[tuple[int, str]] = []
    for m in ARRAY.finditer(text):
        line = text.count("\n", 0, m.start()) + 1
        argv = array_at(text, m.end())
        i, prog = program_at(argv)
        if prog is None:
            continue
        if prog in ("bash", "sh") and i + 2 < len(argv) and argv[i + 1] == "-c" and (sub := argv[i + 2]) is not None:
            out.extend((line, w) for w in first_words(sub.rstrip(PARTIAL)))
        else:
            out.append((line, prog))
    return out


def _resolve_check_path() -> tuple[str | None, int]:
    if os.environ.get("CI"):
        print("command-check: skipped in CI (no desktop to build)")
        return None, 0
    if (env_path := os.environ.get("COMMAND_CHECK_PATH")) is not None:
        return env_path, 0
    if platform.system() != "Linux" or platform.machine() != "x86_64" or not shutil.which("quickshell"):
        print("command-check: skipped (the bar doesn't run on this machine)")
        return None, 0
    path, err = built_path()
    if path is None:
        print(f"command-check: couldn't build the desktop's profiles:\n{err}")
    return path, (1 if path is None else 0)


def _missing_in_file(f: Path, path: str) -> list[str]:
    missing: list[str] = []
    for line, prog in programs(f.read_text(encoding="utf-8", errors="replace"), lua=f.suffix == ".lua"):
        if prog in SHELL or prog in OPTIONAL or not PROG_NAME_RE.match(prog):
            continue
        ok = os.path.exists(prog) if prog.startswith("/") else bool(shutil.which(prog, path=path))
        entry = f"{f.relative_to(REPO)}:{line}: {prog}"
        if not ok and entry not in missing:
            missing.append(entry)
    return missing


def main() -> int:
    path, early_rc = _resolve_check_path()
    if path is None:
        return early_rc
    files = [*sorted((REPO / "config/quickshell").rglob("*.qml")), *sorted((REPO / "config/hypr").rglob("*.lua"))]
    missing: list[str] = []
    for f in files:
        missing.extend(_missing_in_file(f, path))
    for item in missing:
        print(f"command-check: not installed: {item}")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())

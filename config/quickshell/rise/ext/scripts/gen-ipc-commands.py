#!/usr/bin/env python3
"""Collect every Quickshell IPC command used by this rice into ipc-commands.json.

Sources:
  * every IpcHandler in the shell's QML (typed, zero-argument functions only;
    Quickshell does not expose untyped ones over IPC)
  * `qs ipc` / `quickshell -p` commands bound in the Hyprland config: every
    *.lua in ~/.config/hypr (hyprland.lua, quickshell.lua, ...), or
    hyprland.conf when there is no Lua config (Hyprland then ignores it)

Services/Notes.qml merges the result into the notes drawer's "IPC Toggle"
category. Run again after adding handlers or binds.

rise: scans the whole rise config (rise's own handlers and ext's), names the
config in every command (`qs -c rise ipc call …`) and reads the modular Lua
config (modules/*.lua, `local mod = util.mod`).
"""

from __future__ import annotations

import json
import os
import re
import sys
from collections.abc import Iterator
from pathlib import Path

EXT_DIR = Path(__file__).resolve().parent.parent
SHELL_DIR = EXT_DIR.parent
HYPR_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "hypr"
OUT = EXT_DIR / "ipc-commands.json"
QS = "qs -c rise ipc call"

IS_SHELL_CMD = re.compile(r"^(qs|quickshell)\s+(-c\s+\S+\s+)?(ipc\s+call|-p)\s")


def norm(cmd: str) -> str:
    return " ".join(cmd.split())


def words(camel: str) -> str:
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", camel).title()


def describe(target: str, func: str) -> str:
    verb = "Toggle" if func in ("toggle", "changeVisible") else words(func)
    return f"{verb} {words(target)}"


def block_body(src: str, start: int) -> str:
    """Text between the brace at/after `start` and its matching close."""
    open_at = src.index("{", start)
    depth = 0
    for i in range(open_at, len(src)):
        if src[i] == "{":
            depth += 1
        elif src[i] == "}":
            depth -= 1
            if depth == 0:
                return src[open_at + 1 : i]
    return src[open_at + 1 :]


def qml_commands() -> dict[str, str]:
    cmds: dict[str, str] = {}
    for path in sorted(SHELL_DIR.rglob("*.qml")):
        src = path.read_text(errors="ignore")
        for m in re.finditer(r"\bIpcHandler\s*\{", src):
            body = block_body(src, m.start())
            target = re.search(r'^\s*target:\s*"([^"]+)"', body, re.M)
            if not target:
                continue
            for fn in re.finditer(r"\bfunction\s+(\w+)\s*\(\s*\)\s*:\s*\w+", body):
                cmd = f"{QS} {target.group(1)} {fn.group(1)}"
                cmds[cmd] = describe(target.group(1), fn.group(1))
    return cmds


def _eval_lua_expr(expr: str, env: dict[str, str]) -> str | None:
    out: list[str] = []
    for raw in expr.split(".."):
        part = raw.strip()
        lit = re.fullmatch(r'"([^"]*)"', part)
        if lit:
            out.append(lit.group(1))
        elif part in env:
            out.append(env[part])
        else:
            return None
    return "".join(out)


def lua_binds(path: Path) -> Iterator[tuple[str, str]]:
    src = path.read_text(errors="ignore")
    env: dict[str, str] = dict(
        re.findall(r'^\s*local\s+(\w+)\s*=\s*"([^"]*)"', src, re.M)
    )
    env.update(
        {v: "SUPER" for v in re.findall(r"^\s*local\s+(\w+)\s*=\s*util\.mod\b", src, re.M)}
    )
    for m in re.finditer(
        r"hl\.bind\((.+?),\s*hl\.dsp\.exec_cmd\((.+?)\)\s*\)", src
    ):
        key, cmd = _eval_lua_expr(m.group(1), env), _eval_lua_expr(m.group(2), env)
        if key and cmd:
            yield " ".join(key.split()).replace(" + ", "+"), cmd


def conf_binds(path: Path) -> Iterator[tuple[str, str]]:
    src = path.read_text(errors="ignore")
    env: dict[str, str] = dict(
        re.findall(r"^\s*\$(\w+)\s*=\s*(.*?)\s*(?:#.*)?$", src, re.M)
    )

    def _sub(s: str) -> str:
        return re.sub(r"\$(\w+)", lambda v: env.get(v.group(1), v.group(0)), s)

    for m in re.finditer(
        r"^\s*bind\w*\s*=\s*([^,]*),\s*([^,]*),\s*exec\s*,\s*(.+)$", src, re.M
    ):
        mods, key, cmd = (_sub(g).strip() for g in m.groups())
        yield "+".join([*mods.split(), key]), cmd


def hypr_binds() -> Iterator[tuple[str, str]]:
    if (HYPR_DIR / "hyprland.lua").exists():
        for path in sorted(HYPR_DIR.rglob("*.lua")):
            yield from lua_binds(path)
    elif (HYPR_DIR / "hyprland.conf").exists():
        yield from conf_binds(HYPR_DIR / "hyprland.conf")


def _describe_cmd(cmd: str) -> str:
    ipc = re.match(r"qs (?:-c \S+ )?ipc call (\S+) (\S+)$", cmd)
    if ipc:
        return describe(ipc.group(1), ipc.group(2))
    return "Lock Screen" if "Lock.qml" in cmd else cmd


def main() -> None:
    cmds = qml_commands()
    keys: dict[str, list[str]] = {}
    for key, raw_cmd in hypr_binds():
        cmd = norm(raw_cmd)
        if not IS_SHELL_CMD.match(cmd):
            continue
        bucket = keys.setdefault(cmd, [])
        if key not in bucket:
            bucket.append(key)
        cmds.setdefault(cmd, _describe_cmd(cmd))

    entries: list[dict[str, str]] = []
    for cmd in sorted(cmds):
        sub = cmds[cmd]
        if keys.get(cmd):
            sub += " · " + ", ".join(keys[cmd])
        entries.append({"text": cmd, "subtext": sub})

    OUT.write_text(
        json.dumps(entries, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(f"wrote {len(entries)} commands to {OUT}", file=sys.stderr)


if __name__ == "__main__":
    main()

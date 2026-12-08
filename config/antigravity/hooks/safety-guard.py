#!/usr/bin/env python3
"""Antigravity PreToolUse safety guard.

Enforces baseline guardrails in auto permission mode without overriding
Antigravity's own sandbox prompts:
- Hard-denies privileged/destructive host commands and private key reads.
- Prompts (force_ask) before git commits/pushes/hard resets.
- Preserves prompt behavior when a command requests BypassSandbox.
"""

from __future__ import annotations

import json
import os
import re
import sys

type JsonValue = bool | int | float | str | list[JsonValue] | dict[str, JsonValue] | None

START = (
    r"(?:^|[\n;&|(`]|\$\()\s*"
    r"(?:(?:env(?:\s+\w+=\S*)*|exec|xargs(?:\s+-\S+)*|nohup|nice(?:\s+-n\s*-?\d+)?|ionice(?:\s+-\S+)*"
    r"|time|command|timeout\s+\S+|(?:ba|z|fi)?sh\s+-c)\s+['\"]?\s*)*"
)
SWITCH = r"(?:nh\s+(?:os|darwin|home)\s+switch|nixos-rebuild\s+switch|darwin-rebuild\s+switch|home-manager\s+switch)\b"
POWER = r"(?:systemctl\s+(?:reboot|poweroff|halt|kexec)|reboot|poweroff|shutdown|halt)\b"

DENY_CMD_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(START + r"(?:sudo|doas|run0|pkexec)\b", re.MULTILINE), "Never run sudo/doas autonomously."),
    (re.compile(START + SWITCH, re.MULTILINE), "Never run system/home switches autonomously; ask the user to run them."),
    (re.compile(START + POWER, re.MULTILINE), "Never reboot or shut down the host autonomously."),
    (
        re.compile(r"\brm\s+-[^\s]*r[^\s]*f[^\s]*\s+/(?:\s|$)|\brm\s+-[^\s]*f[^\s]*r[^\s]*\s+/(?:\s|$)"),
        "Refusing destructive root deletion.",
    ),
)

SUSPECT_CMD_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"(?<![\w./-])(?:sudo|doas|run0|pkexec)(?![\w-])"), "Mentions sudo/doas; confirm it isn't run."),
    (re.compile(SWITCH), "Mentions a system/home switch; confirm it isn't run."),
    (re.compile(r"(?<![\w./-])(?:reboot|poweroff|shutdown)(?![\w-])"), "Mentions reboot/shutdown; confirm it isn't run."),
)

ASK_CMD_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\bgit\s+push\b.*(?:--force|-f\b)"), "Force push requires explicit confirmation."),
    (re.compile(r"\bgit\s+reset\s+--hard\b"), "Hard git reset requires explicit confirmation."),
    (re.compile(r"\bgit\s+(?:commit|push)\b"), "Do not commit or push unless explicitly requested."),
)

SENSITIVE_PATH_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"^(?:/persist)?/var/lib/sops-nix/key\.txt$"),
    re.compile(r"/\.config/sops/age/keys\.txt$"),
    re.compile(r"/\.ssh/id_[^/]+$"),
    re.compile(r"/\.gnupg/private-keys-v1\.d/"),
)


def emit(decision: str, reason: str = "") -> None:
    out: dict[str, str] = {"decision": decision}
    if reason:
        out["reason"] = reason
    json.dump(out, sys.stdout)
    sys.stdout.write("\n")


def _check_run_command(args: dict[str, JsonValue]) -> tuple[str, str]:
    cmd = str(args.get("CommandLine") or "")
    for pat, reason in DENY_CMD_PATTERNS:
        if pat.search(cmd):
            return ("deny", reason)
    for pat, reason in (*ASK_CMD_PATTERNS, *SUSPECT_CMD_PATTERNS):
        if pat.search(cmd):
            return ("force_ask", reason)
    if args.get("BypassSandbox"):
        return ("ask", "Command requests running outside the sandbox.")
    return ("allow", "")


def _check_file_tool(args: dict[str, JsonValue]) -> tuple[str, str]:
    path = os.path.realpath(os.path.expanduser(str(args.get("Path") or "")))
    for pat in SENSITIVE_PATH_PATTERNS:
        if pat.search(path):
            return ("deny", f"Protected key material path: {path}")
    return ("allow", "")


def main() -> None:
    try:
        payload: JsonValue = json.load(sys.stdin)
    except (OSError, json.JSONDecodeError, ValueError):
        emit("ask", "Could not parse hook payload")
        return
    tool = payload.get("toolCall") if isinstance(payload, dict) else None
    if not isinstance(tool, dict):
        emit("allow")
        return
    name = tool.get("name")
    raw_args = tool.get("args")
    args: dict[str, JsonValue] = raw_args if isinstance(raw_args, dict) else {}
    if name == "run_command":
        emit(*_check_run_command(args))
    elif name in ("read_file", "write_file", "edit_file"):
        emit(*_check_file_tool(args))
    else:
        emit("allow")


if __name__ == "__main__":
    main()

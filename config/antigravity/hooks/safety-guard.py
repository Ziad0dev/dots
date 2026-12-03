#!/usr/bin/env python3
"""Antigravity PreToolUse safety guard.

Enforces baseline guardrails in auto permission mode without overriding
Antigravity's own sandbox prompts:
- Hard-denies privileged/destructive host commands and private key reads.
- Prompts (force_ask) before git commits/pushes/hard resets.
- Preserves prompt behavior when a command requests BypassSandbox.
"""

import json
import os
import re
import sys

# Where a command can start: a line start, after ; & | ( ` or $(, or after a
# wrapper that runs its arguments (env, exec, xargs, nohup, nice, ionice,
# time, command, timeout N, bash/sh/fish -c '…'). Matching only after ; & |
# let "cd x\nsudo …", "$(sudo …)" and "bash -c 'sudo …'" through.
START = (
    r"(?:^|[\n;&|(`]|\$\()\s*"
    r"(?:(?:env(?:\s+\w+=\S*)*|exec|xargs(?:\s+-\S+)*|nohup|nice(?:\s+-n\s*-?\d+)?|ionice(?:\s+-\S+)*"
    r"|time|command|timeout\s+\S+|(?:ba|z|fi)?sh\s+-c)\s+['\"]?\s*)*"
)
SWITCH = r"(?:nh\s+(?:os|darwin|home)\s+switch|nixos-rebuild\s+switch|darwin-rebuild\s+switch|home-manager\s+switch)\b"
POWER = r"(?:systemctl\s+(?:reboot|poweroff|halt|kexec)|reboot|poweroff|shutdown|halt)\b"

DENY_CMD_PATTERNS = [
    (re.compile(START + r"(?:sudo|doas|run0|pkexec)\b", re.M), "Never run sudo/doas autonomously."),
    (re.compile(START + SWITCH, re.M), "Never run system/home switches autonomously; ask the user to run them."),
    (re.compile(START + POWER, re.M), "Never reboot or shut down the host autonomously."),
    (
        re.compile(r"\brm\s+-[^\s]*r[^\s]*f[^\s]*\s+/(?:\s|$)|\brm\s+-[^\s]*f[^\s]*r[^\s]*\s+/(?:\s|$)"),
        "Refusing destructive root deletion.",
    ),
]

# The same words anywhere else (a quoted script, a variable, an alias): not
# provably a command, so ask rather than deny or allow.
SUSPECT_CMD_PATTERNS = [
    (re.compile(r"(?<![\w./-])(?:sudo|doas|run0|pkexec)(?![\w-])"), "Mentions sudo/doas; confirm it isn't run."),
    (re.compile(SWITCH), "Mentions a system/home switch; confirm it isn't run."),
    (re.compile(r"(?<![\w./-])(?:reboot|poweroff|shutdown)(?![\w-])"), "Mentions reboot/shutdown; confirm it isn't run."),
]

ASK_CMD_PATTERNS = [
    (re.compile(r"\bgit\s+push\b.*(?:--force|-f\b)"), "Force push requires explicit confirmation."),
    (re.compile(r"\bgit\s+reset\s+--hard\b"), "Hard git reset requires explicit confirmation."),
    (re.compile(r"\bgit\s+(?:commit|push)\b"), "Do not commit or push unless explicitly requested."),
]

SENSITIVE_PATH_PATTERNS = [
    re.compile(r"^(?:/persist)?/var/lib/sops-nix/key\.txt$"),
    re.compile(r"/\.config/sops/age/keys\.txt$"),
    re.compile(r"/\.ssh/id_[^/]+$"),
    re.compile(r"/\.gnupg/private-keys-v1\.d/"),
]


def emit(decision: str, reason: str = "") -> None:
    out = {"decision": decision}
    if reason:
        out["reason"] = reason
    json.dump(out, sys.stdout)
    sys.stdout.write("\n")


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        emit("ask", "Could not parse hook payload")
        return

    tool = payload.get("toolCall") or {}
    name = tool.get("name", "")
    args = tool.get("args") or {}

    if name == "run_command":
        cmd = str(args.get("CommandLine") or "")
        for pat, reason in DENY_CMD_PATTERNS:
            if pat.search(cmd):
                emit("deny", reason)
                return
        for pat, reason in ASK_CMD_PATTERNS + SUSPECT_CMD_PATTERNS:
            if pat.search(cmd):
                emit("force_ask", reason)
                return
        if args.get("BypassSandbox"):
            emit("ask", "Command requests running outside the sandbox.")
            return
        emit("allow")
        return

    if name in ("read_file", "write_file", "edit_file"):
        path = os.path.realpath(os.path.expanduser(str(args.get("Path") or "")))
        for pat in SENSITIVE_PATH_PATTERNS:
            if pat.search(path):
                emit("deny", f"Protected key material path: {path}")
                return
        emit("allow")
        return

    emit("allow")


if __name__ == "__main__":
    main()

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

DENY_CMD_PATTERNS = [
    (re.compile(r"(?:^|[;&|]\s*)(?:sudo|doas)\b"), "Never run sudo/doas autonomously."),
    (
        re.compile(r"(?:^|[;&|]\s*)(?:nh\s+(?:os|darwin|home)\s+switch|nixos-rebuild\s+switch)\b"),
        "Never run system/home switches autonomously; ask the user to run them.",
    ),
    (
        re.compile(r"(?:^|[;&|]\s*)(?:systemctl\s+(?:reboot|poweroff|halt)|reboot|poweroff|shutdown)\b"),
        "Never reboot or shut down the host autonomously.",
    ),
    (
        re.compile(r"\brm\s+-[^\s]*r[^\s]*f[^\s]*\s+/(?:\s|$)|\brm\s+-[^\s]*f[^\s]*r[^\s]*\s+/(?:\s|$)"),
        "Refusing destructive root deletion.",
    ),
]

ASK_CMD_PATTERNS = [
    (re.compile(r"\bgit\s+push\b.*(?:--force|-f\b)"), "Force push requires explicit confirmation."),
    (re.compile(r"\bgit\s+reset\s+--hard\b"), "Hard git reset requires explicit confirmation."),
    (re.compile(r"\bgit\s+(?:commit|push)\b"), "Do not commit or push unless explicitly requested."),
]

SENSITIVE_PATH_PATTERNS = [
    re.compile(r"^/var/lib/sops-nix/key\.txt$"),
    re.compile(r"/.ssh/id_[^/]+$"),
    re.compile(r"/.gnupg/private-keys-v1\.d/"),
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
        for pat, reason in ASK_CMD_PATTERNS:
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

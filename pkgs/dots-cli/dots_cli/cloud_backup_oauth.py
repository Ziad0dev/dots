"""OAuth client helpers for dots-cloud-backup (never logs or exposes secrets)."""

from __future__ import annotations

import getpass
import json
import os
import sys
from dataclasses import dataclass
from pathlib import Path

from .common import JsonValue, atomic_write_text, die, parse_json, run_cmd


@dataclass(frozen=True, slots=True)
class OAuthCreds:
    """Validated OAuth client credentials kept strictly in memory."""

    client_id: str
    client_secret: str


@dataclass(frozen=True, slots=True)
class _SectionEdit:
    lines: tuple[str, ...]
    found: bool
    changed: bool


def _valid_token(val: str) -> bool:
    return bool(val) and "\n" not in val and "\r" not in val


def make_creds(client_id: str, client_secret: str) -> OAuthCreds:
    cid = client_id.strip()
    csec = client_secret.strip()
    if not _valid_token(cid) or not _valid_token(csec):
        die("empty or invalid client_id/client_secret")
    return OAuthCreds(client_id=cid, client_secret=csec)


def is_nonempty_readable(path: Path) -> bool:
    try:
        return path.is_file() and os.access(path, os.R_OK) and path.stat().st_size > 0
    except OSError:
        return False


def has_sops_files(id_file: Path, secret_file: Path) -> bool:
    return is_nonempty_readable(id_file) and is_nonempty_readable(secret_file)


def read_creds_from_files(id_file: Path, secret_file: Path) -> OAuthCreds:
    try:
        cid = id_file.read_text(encoding="utf-8")
        csec = secret_file.read_text(encoding="utf-8")
    except OSError as exc:
        die(f"cannot read OAuth secret files: {exc}")
    return make_creds(cid, csec)


def _extract_oauth_field(root: JsonValue, field: str) -> str:
    if not isinstance(root, dict):
        return ""
    for section in ("installed", "web"):
        sub = root.get(section)
        if isinstance(sub, dict):
            val = sub.get(field)
            if isinstance(val, str) and val.strip():
                return val.strip()
    return ""


def read_creds_from_json(json_path: Path) -> OAuthCreds:
    if not os.access(json_path, os.R_OK) or not json_path.is_file():
        die(f"cannot read OAuth JSON file: {json_path}")
    try:
        parsed = parse_json(json_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        parsed = None
    cid = _extract_oauth_field(parsed, "client_id")
    csec = _extract_oauth_field(parsed, "client_secret")
    if not cid or not csec:
        die(
            f"missing client_id or client_secret in {json_path}"
            " (expected Google Cloud Desktop OAuth JSON)"
        )
    return make_creds(cid, csec)


def prompt_creds() -> OAuthCreds:
    sys.stderr.write("Google OAuth client_id: ")
    sys.stderr.flush()
    cid = sys.stdin.readline().rstrip("\r\n")
    if sys.stdin.isatty():
        csec = getpass.getpass("Google OAuth client_secret (hidden): ", stream=sys.stderr)
    else:
        sys.stderr.write("Google OAuth client_secret (hidden): \n")
        sys.stderr.flush()
        csec = sys.stdin.readline().rstrip("\r\n")
    if not cid.strip() or not csec.strip():
        die("both client_id and client_secret are required")
    return make_creds(cid, csec)


def has_custom_client_id(remote: str) -> bool:
    res = run_cmd(["rclone", "config", "dump"], check=False)
    parsed: JsonValue = None
    if res.code == 0:
        try:
            parsed = parse_json(res.stdout)
        except json.JSONDecodeError:
            parsed = None
    if not isinstance(parsed, dict):
        return False
    entry = parsed.get(remote)
    if not isinstance(entry, dict):
        return True
    cid = entry.get("client_id")
    return entry.get("type") != "drive" or (isinstance(cid, str) and len(cid) > 0)


def _rewrite_target_section(body: list[str], creds: OAuthCreds) -> tuple[list[str], bool]:
    desired = {"client_id": creds.client_id, "client_secret": creds.client_secret}
    seen: set[str] = set()
    out: list[str] = []
    changed = False
    for line in body:
        key, sep, val = line.strip().partition("=")
        k = key.strip()
        if sep and k in desired:
            seen.add(k)
            changed = changed or (val.strip() != desired[k])
            out.append(f"{k} = {desired[k]}\n")
        else:
            out.append(line)
    if out and not out[-1].endswith("\n"):
        out[-1] += "\n"
    for k in ("client_id", "client_secret"):
        if k not in seen:
            out.append(f"{k} = {desired[k]}\n")
            changed = True
    return out, changed


def _split_ini_sections(lines: list[str]) -> list[tuple[str, list[str]]]:
    sections: list[tuple[str, list[str]]] = [("", [])]
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            sections.append((stripped, [line]))
        else:
            sections[-1][1].append(line)
    return sections


def _edit_rclone_ini(src_lines: list[str], remote: str, creds: OAuthCreds) -> _SectionEdit:
    target = f"[{remote}]"
    out: list[str] = []
    found = False
    changed = False
    for header, block in _split_ini_sections(src_lines):
        if header == target:
            found = True
            new_body, sec_changed = _rewrite_target_section(block[1:], creds)
            out.append(block[0])
            out.extend(new_body)
            changed = changed or sec_changed
        else:
            out.extend(block)
    return _SectionEdit(lines=tuple(out), found=found, changed=changed)


def update_rclone_oauth(conf_path: Path, remote: str, creds: OAuthCreds) -> None:
    """Atomically update client_id/client_secret for [remote] in rclone.conf (0600)."""
    try:
        src_lines = conf_path.read_text(encoding="utf-8").splitlines(keepends=True)
    except OSError as exc:
        die(f"cannot read {conf_path}: {exc}")
    edit = _edit_rclone_ini(src_lines, remote, creds)
    if not edit.found:
        die(f"remote [{remote}] not found in {conf_path}")
    if not edit.changed:
        return
    resolved = conf_path.resolve()
    atomic_write_text(resolved, "".join(edit.lines), mode=0o600)

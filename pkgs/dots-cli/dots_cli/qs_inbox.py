"""GitHub inbox fetcher and cache writer for QuickShell's bar and panel."""

from __future__ import annotations

import contextlib
from datetime import datetime
import json
import os
import re
import stat
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Literal, assert_never

from .common import JsonValue, atomic_write_text, parse_json, run_cmd, which, xdg_cache_home

USAGE = "usage: github-inbox [--mark-read ID] [--mentions N] [--closed-days N]"
MAX_CACHE_BYTES = 2_097_152
CACHE_TTL_SEC = 60.0
GH_URL_PREFIX = "https://github.com/"
REPO_PREFIX_RE = re.compile(r"^.*/repos/")

type JsonDict = dict[str, JsonValue]


@dataclass(frozen=True, slots=True)
class InboxHelpCmd:
    kind: Literal["help"] = "help"


@dataclass(frozen=True, slots=True)
class InboxMarkReadCmd:
    thread_id: str
    kind: Literal["mark_read"] = "mark_read"


@dataclass(frozen=True, slots=True)
class InboxFetchCmd:
    mention_limit: int
    closed_days: int
    kind: Literal["fetch"] = "fetch"


type InboxCommand = InboxHelpCmd | InboxMarkReadCmd | InboxFetchCmd


def _parse_inbox_args(argv: list[str]) -> InboxCommand:
    if any(a in ("-h", "--help") for a in argv):
        return InboxHelpCmd()
    opts = {"--mentions": 30, "--closed-days": 30}
    idx = 0
    while idx < len(argv):
        arg = argv[idx]
        nxt = argv[idx + 1] if (idx + 1) < len(argv) else ""
        if arg == "--mark-read":
            return InboxMarkReadCmd(thread_id=nxt if nxt.isdigit() else "")
        if arg in opts:
            opts[arg] = int(nxt) if nxt.isdigit() else opts[arg]
            idx += 2
        else:
            idx += 1
    return InboxFetchCmd(mention_limit=opts["--mentions"], closed_days=opts["--closed-days"])


def _emit_error(error_msg: str) -> int:
    payload: JsonDict = {
        "error": error_msg,
        "prs": [],
        "reviews": [],
        "issues": [],
        "mentions": [],
        "notifications": [],
    }
    print(json.dumps(payload, ensure_ascii=False))
    return 0


def _read_fresh_bytes(cache_path: Path) -> bytes | None:
    try:
        fd = os.open(cache_path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        return None
    try:
        st = os.fstat(fd)
        fresh = stat.S_ISREG(st.st_mode) and (time.time() - st.st_mtime) < CACHE_TTL_SEC
        if not fresh or st.st_size <= 0 or st.st_size > MAX_CACHE_BYTES:
            return None
        return os.read(fd, MAX_CACHE_BYTES + 1)
    except OSError:
        return None
    finally:
        os.close(fd)


def _read_fresh_cache(cache_path: Path) -> str | None:
    raw_bytes = _read_fresh_bytes(cache_path)
    if not raw_bytes or len(raw_bytes) > MAX_CACHE_BYTES:
        return None
    try:
        decoded = raw_bytes.decode("utf-8")
        parse_json(decoded)
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    return decoded.rstrip("\n")


def _str(val: JsonValue) -> str:
    return val if isinstance(val, str) else ""


def _dict(val: JsonValue) -> JsonDict:
    return val if isinstance(val, dict) else {}


def _id_str(val: JsonValue) -> str:
    if isinstance(val, str):
        return val
    if isinstance(val, int) and not isinstance(val, bool):
        return str(val)
    return ""


def _is_gh_row(row: JsonDict) -> bool:
    return _str(row.get("url")).startswith(GH_URL_PREFIX)


def _gh_only(rows: list[JsonDict]) -> list[JsonDict]:
    return [row for row in rows if _is_gh_row(row)]


def _iso_epoch(raw: JsonValue) -> float:
    text = _str(raw)
    if not text:
        return 0.0
    try:
        return datetime.fromisoformat(text).timestamp()
    except ValueError:
        return 0.0


def _gh_api_json(endpoint: str) -> JsonValue:
    res = run_cmd(["gh", "api", endpoint], check=False)
    if res.code != 0 or not res.stdout:
        return None
    try:
        return parse_json(res.stdout)
    except json.JSONDecodeError:
        return None


def _gh_search(query: str, per_page: int) -> list[JsonDict]:
    data = _gh_api_json(f"search/issues?q={query}&sort=updated&order=desc&per_page={per_page}")
    items = data.get("items") if isinstance(data, dict) else None
    if not isinstance(items, list):
        return []
    return [entry for entry in items if isinstance(entry, dict)]


def _gh_notifications() -> list[JsonDict]:
    data = _gh_api_json("notifications?per_page=50")
    if not isinstance(data, list):
        return []
    return [entry for entry in data if isinstance(entry, dict)]


def _to_item(raw: JsonDict) -> JsonDict:
    repo = REPO_PREFIX_RE.sub("", _str(raw.get("repository_url")))
    org = repo.split("/", 1)[0] if repo else ""
    return {
        "title": raw.get("title"),
        "number": raw.get("number"),
        "url": raw.get("html_url"),
        "draft": raw.get("draft") is True,
        "updatedAt": raw.get("updated_at"),
        "repo": repo,
        "org": org,
    }


def _notif_url(notif: JsonDict) -> str:
    subj = _dict(notif.get("subject"))
    stype = _str(subj.get("type"))
    surl = _str(subj.get("url"))
    if stype in ("PullRequest", "Issue") and surl:
        return surl.replace("api.github.com/repos", "github.com", 1).replace("/pulls/", "/pull/", 1)
    return _str(_dict(notif.get("repository")).get("html_url"))


def _dedup_by_key(rows: list[JsonDict], key: str) -> list[JsonDict]:
    seen: set[str] = set()
    unique: list[JsonDict] = []
    for row in rows:
        ident = _id_str(row.get(key))
        if ident and ident in seen:
            continue
        if ident:
            seen.add(ident)
        unique.append(row)
    return unique


def _sort_desc(rows: list[JsonDict], field: str) -> list[JsonDict]:
    return sorted(rows, key=lambda r: _str(r.get(field)), reverse=True)


def _build_closed(
    closed_prs: list[JsonDict],
    closed_issues: list[JsonDict],
    closed_mentions: list[JsonDict],
    closed_days: int,
) -> list[JsonDict]:
    merged: list[JsonDict] = []
    for pr in closed_prs:
        merged.append({**_to_item(pr), "kind": "pr", "closedAt": pr.get("closed_at") or pr.get("updated_at")})
    for iss in closed_issues:
        merged.append({**_to_item(iss), "kind": "issue", "closedAt": iss.get("closed_at") or iss.get("updated_at")})
    for men in closed_mentions:
        kind = "pr" if men.get("pull_request") else "issue"
        merged.append({**_to_item(men), "kind": kind, "closedAt": men.get("closed_at") or men.get("updated_at")})
    cutoff = time.time() - (closed_days * 86400.0)
    recent = [r for r in _dedup_by_key(_gh_only(merged), "url") if _iso_epoch(r.get("closedAt")) > cutoff]
    return _sort_desc(recent, "closedAt")


def _build_notifications(raw_notifs: list[JsonDict]) -> list[JsonDict]:
    rows: list[JsonDict] = []
    for notif in raw_notifs:
        if _str(notif.get("reason")) == "mention":
            continue
        subj = _dict(notif.get("subject"))
        repo_full = _str(_dict(notif.get("repository")).get("full_name"))
        rows.append({
            "threadId": _id_str(notif.get("id")),
            "title": subj.get("title"),
            "type": subj.get("type"),
            "reason": notif.get("reason"),
            "repo": repo_full,
            "org": repo_full.split("/", 1)[0] if repo_full else "",
            "updatedAt": notif.get("updated_at"),
            "url": _notif_url(notif),
        })
    return _gh_only(rows)


def _assemble_payload(user: str, cfg: InboxFetchCmd) -> JsonDict:
    authored = _gh_search("is:open+is:pr+author:@me+archived:false", 50)
    assigned = _gh_search("is:open+is:pr+assignee:@me+archived:false", 50)
    reviews = _gh_search("is:open+is:pr+review-requested:@me+archived:false", 50)
    issues = _gh_search("is:open+is:issue+assignee:@me+archived:false", 50)
    mentions = _gh_search("is:open+mentions:@me", cfg.mention_limit)
    closed_prs = _gh_search("is:closed+is:pr+author:@me+archived:false", 20)
    closed_issues = _gh_search("is:closed+is:issue+assignee:@me+archived:false", 20)
    closed_mentions = _gh_search("is:closed+mentions:@me+archived:false", 20)
    notifs = _gh_notifications()
    thread_by_url = {_notif_url(n): _id_str(n.get("id")) for n in notifs}
    prs = _sort_desc(_gh_only([_to_item(r) for r in _dedup_by_key([*authored, *assigned], "id")]), "updatedAt")
    mention_rows = _gh_only([
        {
            **_to_item(m),
            "threadId": thread_by_url.get(_str(m.get("html_url")), ""),
            "notifUnread": _str(m.get("html_url")) in thread_by_url,
        }
        for m in mentions
    ])
    return {
        "user": user,
        "error": "",
        "prs": list[JsonValue](prs),
        "reviews": list[JsonValue](_sort_desc(_gh_only([_to_item(r) for r in reviews]), "updatedAt")),
        "issues": list[JsonValue](_sort_desc(_gh_only([_to_item(r) for r in issues]), "updatedAt")),
        "mentions": list[JsonValue](mention_rows),
        "closed": list[JsonValue](_build_closed(closed_prs, closed_issues, closed_mentions, cfg.closed_days)),
        "notifications": list[JsonValue](_build_notifications(notifs)),
    }


def _resolve_gh_login() -> tuple[str, str]:
    if which("gh") is None:
        return "", "GitHub CLI (gh) not found"
    if run_cmd(["gh", "auth", "status"], check=False).code != 0:
        return "", "Not signed in: run gh auth login"
    user_obj = _gh_api_json("user")
    login = _str(user_obj.get("login")) if isinstance(user_obj, dict) else ""
    return (login, "") if login else ("", "GitHub API unreachable")


def _fetch_inbox(cache_path: Path, cfg: InboxFetchCmd) -> int:
    cached = _read_fresh_cache(cache_path)
    if cached is not None:
        print(cached)
        return 0
    login, err = _resolve_gh_login()
    if err:
        return _emit_error(err)
    serialized = json.dumps(_assemble_payload(login, cfg), ensure_ascii=False)
    if len(serialized.encode("utf-8")) > MAX_CACHE_BYTES:
        return _emit_error("GitHub data unexpectedly large")
    print(serialized)
    with contextlib.suppress(OSError):
        atomic_write_text(cache_path, f"{serialized}\n")
    return 0


def run_github_inbox(argv: list[str]) -> int:
    cmd = _parse_inbox_args(argv)
    cache_path = xdg_cache_home() / "dots-github-inbox.json"
    match cmd:
        case InboxHelpCmd():
            print(USAGE)
            return 0
        case InboxMarkReadCmd(thread_id=thread_id):
            cache_path.unlink(missing_ok=True)
            if thread_id:
                run_cmd(["gh", "api", "--method", "PATCH", f"notifications/threads/{thread_id}"], check=False)
            return 0
        case InboxFetchCmd():
            return _fetch_inbox(cache_path, cmd)
        case _ as unreachable:
            assert_never(unreachable)

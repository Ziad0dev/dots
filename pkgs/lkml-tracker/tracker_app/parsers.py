"""Data parsers and transformations for lkml-tracker."""

from __future__ import annotations

import os
import re
import subprocess
import time
import urllib.parse
from collections import defaultdict
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

import lkml
from tracker_app.http_client import (
    DISCOURSE,
    LKML_WINDOW,
    JsonDict,
    JsonValue,
    as_bool,
    as_dict,
    as_int,
    as_str,
    get_dict,
    get_list,
    parse_time,
    version_key,
)

ADVISORY_RE = re.compile(r"security|advisory|\bcve\b", re.IGNORECASE)
REPLY_PREFIX_RE = re.compile(r"^((re|fwd?|aw):\s*)+", re.IGNORECASE)
SLUG_RE = re.compile(r"[A-Za-z0-9_-]+")
CHANNEL_ORDER: dict[str, int] = {"rolling": 0, "stable": 1, "beta": 2}


def branch_of(version: str) -> str:
    """'6.12.112' -> '6.12', '7.3-rc7' -> '7.3'."""
    match = re.match(r"(\d+\.\d+)", version)
    return match.group(1) if match else version


def kernel_cycle(version: str, released_iso: str, today: date | None = None) -> JsonDict | None:
    """Where mainline is in its ~9 week cycle: 2 week merge window, then weekly rcs."""
    released = date.fromisoformat(released_iso)
    since = ((today or date.today()) - released).days
    match = re.match(r"(\d+)\.(\d+)(?:-rc(\d+))?$", version)
    if not match:
        return None
    major, minor, rc_str = int(match.group(1)), int(match.group(2)), match.group(3)
    if rc_str is None:
        return {
            "phase": "merge-window", "version": version, "next": f"{major}.{minor + 1}", "rc": 0,
            "next_event": f"{major}.{minor + 1}-rc1",
            "next_date": (released + timedelta(days=14)).isoformat(),
            "progress": min(max(since, 0), 14) / 63,
        }
    rc = int(rc_str)
    final = released + timedelta(days=7 * (max(7 - rc, 0) + 1))
    return {
        "phase": "rc", "version": version, "next": f"{major}.{minor}", "rc": rc,
        "next_event": f"{major}.{minor}" if rc >= 7 else f"{major}.{minor}-rc{rc + 1}",
        "next_date": (released + timedelta(days=7)).isoformat(),
        "final_date": final.isoformat(),
        "progress": min((14 + 7 * (rc - 1) + min(since, 7)) / 63, 1),
    }


def _kernel_row(rel: JsonDict, nixpkgs: JsonDict) -> JsonDict:
    moniker = as_str(rel.get("moniker"))
    version = as_str(rel.get("version"))
    key = "testing" if moniker == "mainline" else branch_of(version)
    nix = as_str(get_dict(nixpkgs, key).get("version"))
    status = "missing" if not nix else ("current" if nix == version else "behind")
    return {
        "moniker": moniker, "branch": key, "version": version,
        "released": as_str(get_dict(rel, "released").get("isodate")),
        "eol": as_bool(rel.get("iseol")), "nixpkgs": nix, "status": status,
        "gitweb": as_str(rel.get("gitweb")),
    }


def compare_kernels(releases_val: JsonValue, nixpkgs_val: JsonValue) -> JsonDict:
    """Line up kernel.org releases with nixpkgs' kernels-org.json."""
    releases = as_dict(releases_val)
    nixpkgs = as_dict(nixpkgs_val)
    rows: list[JsonValue] = []
    cycle: JsonDict | None = None
    for item in get_list(releases, "releases"):
        rel = as_dict(item)
        moniker = as_str(rel.get("moniker"))
        if moniker == "linux-next":
            continue
        if moniker == "mainline":
            cycle = kernel_cycle(as_str(rel.get("version")), as_str(get_dict(rel, "released").get("isodate")))
        rows.append(_kernel_row(rel, nixpkgs))
    return {
        "latest_stable": as_str(get_dict(releases, "latest_stable").get("version")),
        "cycle": cycle,
        "branches": rows,
    }


def parse_channels(revisions_val: JsonValue, update_times_val: JsonValue) -> list[JsonValue]:
    """Merge Prometheus channel_revision and channel_update_time vectors."""
    upd_results = get_list(get_dict(as_dict(update_times_val), "data"), "result")
    updated: dict[str, int] = {}
    for item in upd_results:
        rec = as_dict(item)
        chan = as_str(get_dict(rec, "metric").get("channel"))
        val = get_list(rec, "value")
        if chan and len(val) > 1:
            updated[chan] = int(float(str(val[1])))
    rev_results = get_list(get_dict(as_dict(revisions_val), "data"), "result")
    rows: list[JsonDict] = []
    for item in rev_results:
        metric = get_dict(as_dict(item), "metric")
        if as_str(metric.get("current")) != "1":
            continue
        chan = as_str(metric.get("channel"))
        ts = updated.get(chan)
        rows.append({
            "channel": chan, "status": as_str(metric.get("status")),
            "variant": as_str(metric.get("variant")), "revision": as_str(metric.get("revision")),
            "updated": datetime.fromtimestamp(ts, UTC).isoformat() if ts else "",
            "age_hours": round((time.time() - ts) / 3600, 1) if ts else None,
        })
    rows.sort(key=lambda r: (CHANNEL_ORDER.get(as_str(r.get("status")), 9), as_str(r.get("channel"))))
    return list(rows)


def _pr_labels(item: JsonDict, skip_rebuild: bool) -> list[JsonValue]:
    out: list[JsonValue] = []
    for lbl in get_list(item, "labels"):
        name = as_str(as_dict(lbl).get("name"))
        if not (skip_rebuild and name.startswith("10.rebuild")):
            out.append(name)
    return out


def parse_prs(search_val: JsonValue) -> list[JsonValue]:
    rows: list[JsonValue] = []
    for raw in get_list(as_dict(search_val), "items"):
        item = as_dict(raw)
        merged = bool(get_dict(item, "pull_request").get("merged_at"))
        rows.append({
            "number": as_int(item.get("number")), "title": as_str(item.get("title")),
            "url": as_str(item.get("html_url")), "author": as_str(get_dict(item, "user").get("login")),
            "state": "merged" if merged else as_str(item.get("state")),
            "updated": as_str(item.get("updated_at")), "comments": as_int(item.get("comments")),
            "labels": _pr_labels(item, skip_rebuild=True),
        })
    return rows


def parse_discourse(
    latest_val: JsonValue, base: str = DISCOURSE, categories: dict[int, str] | None = None
) -> list[JsonDict]:
    topics = get_list(get_dict(as_dict(latest_val), "topic_list"), "topics")
    cats = categories or {}
    rows: list[JsonDict] = []
    for raw in topics:
        topic = as_dict(raw)
        tid = topic.get("id")
        if not isinstance(tid, int) or isinstance(tid, bool):
            continue
        slug = as_str(topic.get("slug"))
        if not SLUG_RE.fullmatch(slug):
            slug = urllib.parse.quote(slug, safe="") or "topic"
        cat_id = as_int(topic.get("category_id"), -1)
        rows.append({
            "title": as_str(topic.get("title")), "url": f"{base}/t/{slug}/{tid}",
            "posts": as_int(topic.get("posts_count")), "views": as_int(topic.get("views")),
            "likes": as_int(topic.get("like_count")),
            "last_posted": as_str(topic.get("last_posted_at")),
            "created": as_str(topic.get("created_at")), "pinned": as_bool(topic.get("pinned")),
            "category": cats.get(cat_id, ""),
        })
    return rows


def parse_zig_index(index_val: JsonValue) -> JsonDict:
    """ziglang.org/download/index.json: the master build plus tagged releases, newest first."""
    index = as_dict(index_val)
    master = get_dict(index, "master")
    releases: list[JsonDict] = []
    for ver, raw in index.items():
        if ver == "master":
            continue
        rec = as_dict(raw)
        releases.append({
            "version": ver, "date": as_str(rec.get("date")),
            "notes": as_str(rec.get("notes")), "docs": as_str(rec.get("docs")),
        })
    releases.sort(key=lambda r: version_key(as_str(r.get("version"))), reverse=True)
    return {
        "master": {
            "version": as_str(master.get("version")), "date": as_str(master.get("date")),
            "docs": as_str(master.get("docs")), "std_docs": as_str(master.get("stdDocs")),
        },
        "releases": list(releases),
    }


def parse_forgejo_issue(raw: JsonValue) -> JsonDict:
    """A Codeberg (Forgejo) issue or pull request."""
    item = as_dict(raw)
    pr = get_dict(item, "pull_request")
    return {
        "number": as_int(item.get("number")), "title": as_str(item.get("title")),
        "url": as_str(item.get("html_url")), "author": as_str(get_dict(item, "user").get("login")),
        "labels": _pr_labels(item, skip_rebuild=False),
        "comments": as_int(item.get("comments")), "updated": as_str(item.get("updated_at")),
        "merged_at": as_str(item.get("merged_at")) or as_str(pr.get("merged_at")),
    }


def parse_gh_pull(raw: JsonValue) -> JsonDict:
    item = as_dict(raw)
    return {
        "number": as_int(item.get("number")), "title": as_str(item.get("title")),
        "url": as_str(item.get("html_url")), "author": as_str(get_dict(item, "user").get("login")),
        "labels": _pr_labels(item, skip_rebuild=False),
        "draft": as_bool(item.get("draft")), "updated": as_str(item.get("updated_at")),
        "merged_at": as_str(item.get("merged_at")),
    }


def parse_fixed(text: str) -> JsonDict:
    """Fixed versions per product from an advisory post, e.g. {'nix': ['2.35.3']}."""
    fixed: JsonDict = {}
    for product in ("Nix", "Lix"):
        pat = rf"(?:^|\n)\s*{product}\s*\n\s*Affected versions:[^\n]*\n\s*Fixed versions:\s*([^\n]+)"
        match = re.search(pat, text)
        if match:
            fixed[product.lower()] = list(re.findall(r"\d+\.\d+\.\d+", match.group(1)))
    return fixed


def threads_of(messages: list[lkml.Message]) -> list[JsonValue]:
    """Every thread in the window, keyed like lkml.analyze's hot threads."""
    groups: defaultdict[str, list[lkml.Message]] = defaultdict(list)
    for msg in messages:
        groups[REPLY_PREFIX_RE.sub("", msg.title).strip()].append(msg)
    rows: list[JsonDict] = []
    for title, msgs in groups.items():
        root = next((m for m in msgs if not m.subject.is_reply), msgs[0])
        subj = lkml.parse_subject(title)
        reviewed: list[JsonValue] = list(
            sorted({tag for m in msgs if m.subject.is_reply for tag, _ in m.trailers})
        )
        rows.append({
            "title": title, "url": root.url, "subsystem": subj.subsystem,
            "kind": subj.kind or "discussion", "tree": subj.tree, "version": subj.version,
            "messages": len(msgs), "participants": len({m.author for m in msgs}),
            "author": root.author, "latest": max(m.updated for m in msgs), "reviewed": reviewed,
        })
    rows.sort(key=lambda t: (as_int(t.get("messages")), as_str(t.get("latest"))), reverse=True)
    return list(rows)


def _is_expired(msg: lkml.Message, cutoff: datetime) -> bool:
    try:
        return not msg.updated or parse_time(msg.updated) < cutoff
    except ValueError:
        return True


def merge_window(
    known: dict[str, lkml.Message], new: list[lkml.Message], now: datetime
) -> dict[str, lkml.Message]:
    """Add freshly fetched lore messages to the rolling window and drop expired ones."""
    for msg in new:
        known[msg.msgid] = msg
    cutoff = now - LKML_WINDOW
    for msgid in [k for k, m in known.items() if _is_expired(m, cutoff)]:
        del known[msgid]
    return known


def system_info() -> JsonDict:
    """What this machine runs, for comparing against upstream."""
    info: JsonDict = {"kernel": os.uname().release, "nixos": "", "nixos_rev": "", "nix": ""}
    try:
        nixos = Path("/run/current-system/nixos-version").read_text(encoding="utf-8").strip()
        info["nixos"] = nixos
        info["nixos_rev"] = nixos.rsplit(".", 1)[-1]
    except OSError:
        pass
    try:
        nix_bin = "/run/current-system/sw/bin/nix"
        nix = nix_bin if Path(nix_bin).exists() else "nix"
        out = subprocess.run([nix, "--version"], capture_output=True, text=True, timeout=10, check=False).stdout
        info["nix"] = out.split()[-1] if out else ""
    except (OSError, subprocess.SubprocessError):
        pass
    return info

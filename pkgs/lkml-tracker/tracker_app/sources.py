"""Cached upstream data sources for lkml-tracker."""

from __future__ import annotations

import html
import json
import re
import sys
import threading
import time
import urllib.parse
from collections import Counter
from collections.abc import Callable
from datetime import UTC, datetime, timedelta

import lkml
from tracker_app.http_client import (
    BOUNTY_SHEET,
    DISCOURSE,
    FETCH_ERRORS,
    KERNEL_RELEASES,
    MIN_REFRESH,
    NIXPKGS_KERNELS,
    PROMETHEUS,
    RETRY_AFTER,
    TINYGRAD,
    TTL,
    ZIG_INDEX,
    ZIGGIT,
    JsonDict,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    codeberg,
    get_dict,
    get_json,
    get_list,
    github,
    parse_time,
    repology_nixpkgs,
)
from tracker_app.parsers import (
    ADVISORY_RE,
    compare_kernels,
    merge_window,
    parse_channels,
    parse_discourse,
    parse_fixed,
    parse_forgejo_issue,
    parse_gh_pull,
    parse_prs,
    parse_zig_index,
    system_info,
    threads_of,
)


def _fetch_advisory_fixed(url: str) -> JsonDict | None:
    try:
        posts = get_list(get_dict(as_dict(get_json(f"{url}.json")), "post_stream"), "posts")
        if not posts:
            return None
        cooked = as_str(as_dict(posts[0]).get("cooked"))
        return parse_fixed(html.unescape(re.sub(r"<[^>]+>", "", cooked)))
    except FETCH_ERRORS as err:
        print(f"advisory {url}: {err}", file=sys.stderr)
        return None


def _tinygrad_issues(label: str) -> list[JsonValue]:
    path = f"{TINYGRAD}/issues?state=open&sort=updated&per_page=15&labels={urllib.parse.quote(label)}"
    out: list[JsonValue] = []
    for raw in as_list(github(path)):
        item = as_dict(raw)
        out.append({
            "number": as_int(item.get("number")),
            "title": as_str(item.get("title")),
            "url": as_str(item.get("html_url")),
            "author": as_str(get_dict(item, "user").get("login")),
            "updated": as_str(item.get("updated_at")),
            "comments": as_int(item.get("comments")),
            "is_pr": "pull_request" in item,
        })
    return out


class Sources:
    def __init__(self, lkml_list: str = "lkml", lkml_pages: int = 3) -> None:
        self.lkml_list = lkml_list
        self.lkml_pages = lkml_pages
        self.lkml_messages: dict[str, lkml.Message] = {}
        self.cache: dict[str, tuple[JsonValue, float]] = {}
        self.failed: dict[str, tuple[Exception, float]] = {}
        self.locks: dict[str, threading.Lock] = {name: threading.Lock() for name in TTL}
        self._fetchers: dict[str, Callable[[], JsonValue]] = {
            "system": self.system,
            "kernel": self.kernel,
            "channels": self.channels,
            "lkml": self.lkml,
            "kernel-prs": self.kernel_prs,
            "discourse": self.discourse,
            "nix": self.nix,
            "zig": self.zig,
            "ziggit": self.ziggit,
            "tinygrad": self.tinygrad,
        }

    def system(self) -> JsonValue:
        return system_info()

    def kernel(self) -> JsonValue:
        return compare_kernels(get_json(KERNEL_RELEASES), get_json(NIXPKGS_KERNELS))

    def channels(self) -> JsonValue:
        def query(expr: str) -> JsonValue:
            return get_json(f"{PROMETHEUS}?{urllib.parse.urlencode({'query': expr})}")

        return parse_channels(query("channel_revision"), query("channel_update_time"))

    def lkml(self) -> JsonValue:
        pages = 1 if self.lkml_messages else self.lkml_pages
        fetched = lkml.fetch(self.lkml_list, "d:1.day.ago..", pages)
        merge_window(self.lkml_messages, fetched, datetime.now(UTC))
        messages = sorted(self.lkml_messages.values(), key=lambda m: m.updated)
        report = lkml.analyze(messages, top=10)
        report_json = as_dict(json.loads(json.dumps(report)))
        subs = Counter(m.subject.subsystem for m in messages if m.subject.subsystem).most_common(40)
        report_json["subsystems"] = [[name, count] for name, count in subs]
        return {"list": self.lkml_list, **report_json, "threads": threads_of(messages)[:2000]}

    def kernel_prs(self) -> JsonValue:
        q = urllib.parse.quote('repo:NixOS/nixpkgs is:pr label:"6.topic: kernel"')
        return parse_prs(github(f"/search/issues?q={q}&sort=updated&order=desc&per_page=20"))

    def discourse(self) -> JsonValue:
        topics = parse_discourse(get_json(f"{DISCOURSE}/latest.json"))[:30]
        recent = datetime.now(UTC) - timedelta(days=30)
        for topic in topics:
            created = as_str(topic.get("created"))
            if ADVISORY_RE.search(as_str(topic.get("title"))) and created and parse_time(created) > recent:
                fixed = _fetch_advisory_fixed(as_str(topic.get("url")))
                if fixed is not None:
                    topic["fixed"] = fixed
        return list(topics)

    def nix(self) -> JsonValue:
        tags = as_list(github("/repos/NixOS/nix/tags?per_page=8"))
        return [
            {
                "tag": as_str(as_dict(t).get("name")),
                "url": f"https://github.com/NixOS/nix/releases/tag/{as_str(as_dict(t).get('name'))}",
            }
            for t in tags
        ]

    def zig(self) -> JsonValue:
        merged_raw = as_list(codeberg("/repos/ziglang/zig/pulls?state=closed&sort=recentupdate&limit=50"))
        merged = [parse_forgejo_issue(p) for p in merged_raw if as_dict(p).get("merged")]
        breaking_raw = as_list(
            codeberg("/repos/ziglang/zig/issues?type=pulls&state=closed&labels=breaking&limit=15")
        )
        breaking = [
            parse_forgejo_issue(p)
            for p in breaking_raw
            if get_dict(as_dict(p), "pull_request").get("merged")
        ]
        prop_raw = as_list(
            codeberg("/repos/ziglang/zig/issues?type=issues&state=open&labels=accepted&sort=recentupdate&limit=30")
        )
        proposals = [
            parse_forgejo_issue(i)
            for i in prop_raw
            if any(as_str(as_dict(lbl).get("name")) == "proposal" for lbl in get_list(as_dict(i), "labels"))
        ]
        repo = as_dict(codeberg("/repos/ziglang/zig"))
        merged.sort(key=lambda p: as_str(p.get("merged_at")), reverse=True)
        breaking.sort(key=lambda p: as_str(p.get("merged_at")), reverse=True)
        return {
            **parse_zig_index(get_json(ZIG_INDEX)),
            "nixpkgs": repology_nixpkgs("zig"),
            "repo": {
                "url": as_str(repo.get("html_url")),
                "stars": as_int(repo.get("stars_count")),
                "open_issues": as_int(repo.get("open_issues_count")),
                "open_prs": as_int(repo.get("open_pr_counter")),
            },
            "merged": list(merged[:25]),
            "breaking": list(breaking[:12]),
            "proposals": list(proposals[:12]),
        }

    def ziggit(self) -> JsonValue:
        cat_list = get_list(get_dict(as_dict(get_json(f"{ZIGGIT}/categories.json")), "category_list"), "categories")
        categories = {as_int(as_dict(c).get("id")): as_str(as_dict(c).get("name")) for c in cat_list}
        return list(parse_discourse(get_json(f"{ZIGGIT}/latest.json"), ZIGGIT, categories)[:30])

    def tinygrad(self) -> JsonValue:
        closed_raw = as_list(github(f"{TINYGRAD}/pulls?state=closed&sort=updated&direction=desc&per_page=60"))
        merged = [parse_gh_pull(p) for p in closed_raw if as_dict(p).get("merged_at")]
        merged.sort(key=lambda p: as_str(p.get("merged_at")), reverse=True)
        open_raw = as_list(github(f"{TINYGRAD}/pulls?state=open&sort=updated&direction=desc&per_page=20"))
        releases_raw = as_list(github(f"{TINYGRAD}/releases?per_page=3"))
        releases: list[JsonValue] = [
            {
                "tag": as_str(as_dict(r).get("tag_name")),
                "date": as_str(as_dict(r).get("published_at")),
                "url": as_str(as_dict(r).get("html_url")),
            }
            for r in releases_raw
        ]
        return {
            "releases": releases,
            "nixpkgs": repology_nixpkgs("python:tinygrad"),
            "merged": list(merged[:30]),
            "open": [parse_gh_pull(p) for p in open_raw],
            "bounties_claimed": _tinygrad_issues("bounty locked"),
            "bounty_sheet": BOUNTY_SHEET,
        }

    def _cached_or_failed(self, name: str, now: float, refresh: bool) -> tuple[JsonValue, float] | None:
        hit = self.cache.get(name)
        if hit and (now - hit[1]) < (MIN_REFRESH if refresh else TTL[name]):
            return hit
        failure = self.failed.get(name)
        if failure and (now - failure[1]) < RETRY_AFTER:
            if hit:
                return hit
            raise failure[0]
        return None

    def load(self, name: str, refresh: bool = False) -> tuple[JsonValue, float]:
        """Return (payload, fetched_at), using the cache within the source's TTL."""
        with self.locks[name]:
            now = time.time()
            cached = self._cached_or_failed(name, now, refresh)
            if cached is not None:
                return cached
            hit = self.cache.get(name)
            try:
                data = self._fetchers[name]()
            except FETCH_ERRORS as err:
                self.failed[name] = (err, now)
                if hit:
                    return hit
                raise
            self.failed.pop(name, None)
            entry = (data, time.time())
            self.cache[name] = entry
            return entry

#!/usr/bin/env python3
"""Analyze Linux Kernel Mailing List traffic from lore.kernel.org.

Fetches messages through lore's public-inbox Atom search API and reports
subsystems, patch series, reviewers, and hot threads. Standard library only.
"""

from __future__ import annotations

import argparse
import html
import json
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from collections.abc import Callable, Sequence
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import TypedDict

LORE = "https://lore.kernel.org"
USER_AGENT = "lkml-analyzer/0.1 (+https://github.com/Ziad0dev/LKML)"
NS = {"a": "http://www.w3.org/2005/Atom", "thr": "http://purl.org/syndication/thread/1.0"}
PAGE_SIZE = 200  # lore returns up to 200 entries per Atom page
MAX_FEED_BYTES = 16 << 20
NOISE_TAGS = frozenset({"PATCH", "RFC", "RESEND", "GIT", "PULL"})

# [PATCH net-next v4 3/8] net: bcmgenet: allow ...
SUBJECT_RE = re.compile(
    r"^(?P<reply>(?:re|fwd?|aw):\s*)*(?:\[(?P<tags>[^\]]*)\]\s*)?(?P<rest>.*)$", re.IGNORECASE
)
VERSION_RE = re.compile(r"\bv(\d+)\b", re.IGNORECASE)
INDEX_RE = re.compile(r"\b(\d+)/(\d+)\b")
TRAILER_RE = re.compile(
    r"^\s*(Reviewed-by|Acked-by|Tested-by|Reported-by|Suggested-by|NAKed-by):\s*(.+?)\s*<",
    re.MULTILINE | re.IGNORECASE,
)
QUOTE_RE = re.compile(r"^\s*>.*$", re.MULTILINE)
REPLY_PREFIX_RE = re.compile(r"^((re|fwd?|aw):\s*)+", re.IGNORECASE)


class SeriesEntry(TypedDict):
    title: str; author: str; version: int; patches: int; url: str

class HotThread(TypedDict):
    messages: int; participants: int; title: str; url: str

class RegressionEntry(TypedDict):
    title: str; author: str; url: str


class Report(TypedDict):
    messages: int
    replies: int
    new_threads: int
    with_diff: int
    kinds: dict[str, int]
    subsystems: list[tuple[str, int]]
    trees: list[tuple[str, int]]
    top_posters: list[tuple[str, int]]
    top_patch_authors: list[tuple[str, int]]
    reviews: dict[str, list[tuple[str, int]]]
    series: list[SeriesEntry]
    hot_threads: list[HotThread]
    regressions: list[RegressionEntry]
    window: list[str]


@dataclass(frozen=True, slots=True)
class Subject:
    is_reply: bool
    kind: str  # PATCH, RFC, GIT PULL, REGRESSION, ... or "" for plain mail
    version: int
    index: int  # position in the series, 0 for the cover letter
    total: int
    tree: str  # net, net-next, bpf-next, ... when given in the tag
    subsystem: str  # leading "foo:" or "foo/bar:" prefix of the summary
    summary: str
    series_key: str  # identifies a series across revisions


def _classify_kind(tags: str) -> str:
    upper = tags.upper()
    if "GIT PULL" in upper:
        kind = "GIT PULL"
    elif "REGRESSION" in upper:
        kind = "REGRESSION"
    elif "PATCH" in upper:
        kind = "RFC PATCH" if "RFC" in upper else "PATCH"
    elif upper.startswith("RFC"):
        kind = "RFC"
    else:
        kind = tags.split()[0].upper() if tags else ""
    return kind


def _extract_tree(words: list[str]) -> str:
    for word in words:
        if word.upper() not in NOISE_TAGS and not VERSION_RE.fullmatch(word) and not INDEX_RE.fullmatch(word):
            return word
    return ""


def _extract_subsystem(rest: str) -> str:
    parts = [p.strip() for p in rest.split(":")]
    if len(parts) > 1 and len(parts[0]) <= 40 and " " not in parts[0]:
        return parts[0].lower()
    return ""


def parse_subject(title: str | None) -> Subject:
    flat = " ".join(str(title or "").split())
    match = SUBJECT_RE.match(flat)
    if not match:
        return Subject(False, "", 1, 1, 1, "", "", flat, "")
    tags = (match.group("tags") or "").strip()
    rest = match.group("rest").strip()
    ver_match = VERSION_RE.search(tags)
    version = int(ver_match.group(1)) if ver_match else 1
    idx_match = INDEX_RE.search(tags)
    index, total = (int(idx_match.group(1)), int(idx_match.group(2))) if idx_match else (1, 1)
    tree = _extract_tree(tags.split())
    subsystem = _extract_subsystem(rest)
    normalized = re.sub(r"\W+", " ", rest.lower()).strip()[:60]
    series_key = f"{tree}|{subsystem}|{total}|{normalized}" if index == 0 else ""
    return Subject(
        bool(match.group("reply")), _classify_kind(tags), version, index, total,
        tree, subsystem, rest, series_key,
    )


@dataclass(frozen=True, slots=True)
class Message:
    author: str
    email: str
    title: str
    updated: str
    url: str
    msgid: str
    in_reply_to: str
    body: str
    subject: Subject = field(init=False)

    def __post_init__(self) -> None:
        object.__setattr__(self, "subject", parse_subject(self.title))

    @property
    def own_text(self) -> str:
        """The message body without quoted lines from earlier mails."""
        return QUOTE_RE.sub("", self.body)

    @property
    def trailers(self) -> list[tuple[str, str]]:
        matches: list[tuple[str, str]] = TRAILER_RE.findall(self.own_text)
        return [(tag.capitalize(), name.strip()) for tag, name in matches]

    @property
    def has_diff(self) -> bool:
        return "diff --git" in self.body or "\n+++ b/" in self.body


def _parse_entry(entry: ET.Element) -> Message:
    content = entry.find("a:content", NS)
    body = html.unescape("".join(content.itertext())) if content is not None else ""
    reply = entry.find("thr:in-reply-to", NS)
    link = entry.find("a:link", NS)
    return Message(
        author=(entry.findtext("a:author/a:name", "", NS) or "").strip(),
        email=(entry.findtext("a:author/a:email", "", NS) or "").strip(),
        title=" ".join((entry.findtext("a:title", "", NS) or "").split()),
        updated=entry.findtext("a:updated", "", NS) or "",
        url=(link.get("href") or "") if link is not None else "",
        msgid=entry.findtext("a:id", "", NS) or "",
        in_reply_to=reply.get("ref", "") if reply is not None else "",
        body=body,
    )


def parse_feed(xml_text: str | bytes) -> list[Message]:
    root = ET.fromstring(xml_text)
    return [_parse_entry(entry) for entry in root.findall("a:entry", NS)]


def _fetch_page(url: str) -> list[Message]:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw: bytes = resp.read(MAX_FEED_BYTES + 1)
    if len(raw) > MAX_FEED_BYTES:
        raise ValueError(f"feed exceeded {MAX_FEED_BYTES} bytes")
    return parse_feed(raw)


def fetch(list_name: str, query: str, pages: int, delay: float = 1.0) -> list[Message]:
    messages: list[Message] = []
    for page in range(pages):
        params = urllib.parse.urlencode({"q": query, "x": "A", "o": page * PAGE_SIZE})
        url = f"{LORE}/{list_name}/?{params}"
        batch = _fetch_page(url)
        print(f"fetched {url} -> {len(batch)} messages", file=sys.stderr)
        messages.extend(batch)
        if len(batch) < PAGE_SIZE:
            break
        time.sleep(delay)  # be gentle with kernel.org
    return messages


def _collect_reviews(replies: list[Message], top: int) -> dict[str, list[tuple[str, int]]]:
    reviewers: defaultdict[str, Counter[str]] = defaultdict(Counter)
    for msg in replies:
        for tag, _name in msg.trailers:
            reviewers[tag][msg.author] += 1
    return {tag: counter.most_common(top) for tag, counter in sorted(reviewers.items())}


def _collect_series(patches: list[Message], top: int) -> list[SeriesEntry]:
    series: dict[str, SeriesEntry] = {}
    for msg in patches:
        subj = msg.subject
        if subj.total > 1 and subj.index != 0:
            continue
        key = subj.series_key or f"{subj.tree}|{subj.subsystem}|{subj.summary.lower()}"
        cur = series.get(key)
        if cur is None or subj.version > cur["version"]:
            series[key] = {
                "title": msg.title, "author": msg.author,
                "version": subj.version, "patches": subj.total, "url": msg.url,
            }
    return sorted(series.values(), key=lambda s: (-s["version"], -s["patches"]))[:top]


def _collect_hot_threads(messages: list[Message], top: int) -> list[HotThread]:
    threads: defaultdict[str, list[Message]] = defaultdict(list)
    for msg in messages:
        threads[REPLY_PREFIX_RE.sub("", msg.title).strip()].append(msg)
    return [
        {"messages": len(msgs), "participants": len(Counter(m.author for m in msgs)), "title": title, "url": msgs[-1].url}
        for title, msgs in sorted(threads.items(), key=lambda item: -len(item[1]))[:top]
    ]


def analyze(messages: list[Message], top: int = 10) -> Report:
    patches = [m for m in messages if m.subject.kind in ("PATCH", "RFC PATCH") and not m.subject.is_reply]
    replies = [m for m in messages if m.subject.is_reply]
    subsystems = Counter(m.subject.subsystem for m in messages if m.subject.subsystem)
    trees = Counter(m.subject.tree for m in patches if m.subject.tree)
    kinds = Counter(m.subject.kind or "discussion" for m in messages if not m.subject.is_reply)
    regressions: list[RegressionEntry] = [
        {"title": m.title, "author": m.author, "url": m.url}
        for m in messages if m.subject.kind == "REGRESSION" and not m.subject.is_reply
    ]
    return {
        "messages": len(messages),
        "replies": len(replies),
        "new_threads": len(messages) - len(replies),
        "with_diff": sum(m.has_diff for m in messages),
        "kinds": dict(kinds.most_common()),
        "subsystems": subsystems.most_common(top),
        "trees": trees.most_common(top),
        "top_posters": Counter(m.author for m in messages).most_common(top),
        "top_patch_authors": Counter(m.author for m in patches).most_common(top),
        "reviews": _collect_reviews(replies, top),
        "series": _collect_series(patches, top),
        "hot_threads": _collect_hot_threads(messages, top),
        "regressions": regressions[:top],
        "window": [min((m.updated for m in messages), default=""), max((m.updated for m in messages), default="")],
    }


def _print_table[T](title: str, rows: Sequence[T], fmt: Callable[[T], str]) -> None:
    if not rows:
        return
    print(f"\n{title}")
    for row in rows:
        print("  " + fmt(row))


def print_report(report: Report) -> None:
    print(f"{report['messages']} messages ({report['new_threads']} new threads, {report['replies']} replies, {report['with_diff']} carrying a diff)")
    print(f"window: {report['window'][0]} .. {report['window'][1]}")
    print("new threads by kind: " + ", ".join(f"{k} {v}" for k, v in report["kinds"].items()))
    _print_table("Busiest subsystems", report["subsystems"], lambda t: f"{t[1]:5d}  {t[0]}")
    _print_table("Target trees", report["trees"], lambda t: f"{t[1]:5d}  {t[0]}")
    _print_table("Most active posters", report["top_posters"], lambda t: f"{t[1]:5d}  {t[0]}")
    _print_table("Most patches sent", report["top_patch_authors"], lambda t: f"{t[1]:5d}  {t[0]}")
    for tag, rows in report["reviews"].items():
        _print_table(f"{tag} given", rows, lambda t: f"{t[1]:5d}  {t[0]}")
    _print_table("Series on the highest revision", report["series"], lambda s: f"v{s['version']:<3d}{s['patches']:>3d} patch(es)  {s['title'][:90]}  — {s['author']}")
    _print_table("Hottest threads (messages / people)", report["hot_threads"], lambda t: f"{t['messages']:5d} / {t['participants']:<3d} {t['title'][:95]}")
    _print_table("Regression reports", report["regressions"], lambda t: f"{t['title'][:100]}  — {t['author']}")


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("report")
    p.add_argument("--list", default="lkml", help="lore list name (lkml, netdev, linux-mm, ...)")
    p.add_argument("--since", default="1.day.ago", help="lore date expression, e.g. 3.days.ago or 20261001")
    p.add_argument("--query", default="", help="extra lore search terms, e.g. 's:\"mm:\"' or 'f:torvalds'")
    p.add_argument("--pages", type=int, default=3, help=f"max pages of {PAGE_SIZE} messages")
    p.add_argument("--top", type=int, default=10)
    p.add_argument("--file", help="analyze a saved Atom feed instead of fetching")
    p.add_argument("--save", help="also save the fetched messages as JSON")
    p.add_argument("--json", action="store_true", help="print the report as JSON")
    return parser


def main() -> None:
    args = _build_parser().parse_args()
    if args.file:
        messages = parse_feed(Path(args.file).read_bytes())
    else:
        messages = fetch(args.list, f"d:{args.since}.. {args.query}".strip(), args.pages)
    if args.save:
        payload = [{**asdict(m), "subject": asdict(m.subject)} for m in messages]
        Path(args.save).write_text(json.dumps(payload, indent=1), encoding="utf-8")
    report = analyze(messages, args.top)
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print_report(report)


if __name__ == "__main__":
    main()

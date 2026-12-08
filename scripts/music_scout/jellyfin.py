"""Jellyfin API client and playlist synchronization."""

from __future__ import annotations

import hashlib
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path

from music_scout.common import (
    JELLYFIN,
    JF_STATE,
    JF_TOKEN,
    UA,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    parse_json,
    save,
)


@dataclass(frozen=True, slots=True)
class ShelfTrack:
    """A resolved track file in the local beets library."""

    edition_key: str
    format_rank: int
    path: str
    artist: str
    title: str
    length: int


def tail(path: str) -> str:
    """Return artist/album/file regardless of Jellyfin's library mount root."""
    return "/".join(Path(path).parts[-3:]).casefold()


class Jellyfin:
    """Minimal Jellyfin HTTP API client for playlist sync."""

    def __init__(self, token: str) -> None:
        self.auth = (
            f'MediaBrowser Client="music-scout", Device="{os.uname().nodename}", '
            f'DeviceId="music-scout", Version="1.0", Token="{token}"'
        )

    def __call__(
        self,
        method: str,
        path: str,
        body: JsonValue = None,
        **query: str | int,
    ) -> JsonValue:
        url = JELLYFIN + path + ("?" + urllib.parse.urlencode(query) if query else "")
        req = urllib.request.Request(
            url,
            method=method,
            data=None if body is None else json.dumps(body).encode(),
            headers={
                "Authorization": self.auth,
                "Content-Type": "application/json",
                "User-Agent": UA,
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                text = r.read()
        except urllib.error.HTTPError as err:
            msg = err.read()[:300].decode(errors="replace")
            raise ValueError(f"{method} {path}: HTTP {err.code} {msg}") from None
        return parse_json(text) if text else None

    def user(self, name: str) -> str:
        """Resolve a Jellyfin user ID by name or single/admin default."""
        users = [
            as_dict(u)
            for u in as_list(self("GET", "/Users"))
            if not as_dict(as_dict(u).get("Policy")).get("IsDisabled")
        ]
        if name:
            match = [u for u in users if as_str(u.get("Name")).casefold() == name.casefold()]
            if not match:
                names = ", ".join(as_str(u.get("Name")) for u in users)
                raise ValueError(f"no Jellyfin user {name!r} (there are: {names})")
            return as_str(match[0].get("Id"))
        admins = [u for u in users if as_dict(u.get("Policy")).get("IsAdministrator")]
        if len(users) == 1 or len(admins) == 1:
            chosen = users if len(users) == 1 else admins
            return as_str(chosen[0].get("Id"))
        names = ", ".join(as_str(u.get("Name")) for u in users)
        raise ValueError(
            f"several Jellyfin users: say whose playlists these are with --jellyfin-user ({names})"
        )

    def entries(self, pid: str, user: str) -> list[tuple[str, str]]:
        """Return [(item id, entry id), ...] in the playlist's current order."""
        out: list[tuple[str, str]] = []
        start = 0
        while True:
            page = as_dict(
                self("GET", f"/Playlists/{pid}/Items", userId=user, startIndex=start, limit=2000)
            )
            items = [as_dict(i) for i in as_list(page.get("Items"))]
            out.extend((as_str(i.get("Id")), as_str(i.get("PlaylistItemId"))) for i in items)
            start += len(items)
            if not items or start >= as_int(page.get("TotalRecordCount")):
                return out

    def _insert_missing(self, pid: str, user: str, ids: list[str], seen: set[str]) -> None:
        pos, n = 0, 0
        while n < len(ids):
            if ids[n] in seen:
                pos, n = pos + 1, n + 1
                continue
            run: list[str] = []
            while n < len(ids) and ids[n] not in seen and len(run) < 100:
                run.append(ids[n])
                n += 1
            self("POST", f"/Playlists/{pid}/Items", ids=",".join(run), userId=user, position=pos)
            pos += len(run)

    def _diff_entries(
        self, now: list[tuple[str, str]], ids: list[str], reset: bool
    ) -> tuple[list[str], set[str]]:
        want = set(ids)
        seen: set[str] = set()
        keep: list[str] = []
        drop: list[str] = []
        for item_id, entry_id in now:
            if item_id in want and item_id not in seen:
                seen.add(item_id)
                keep.append(item_id)
            else:
                drop.append(entry_id)
        if reset or keep != [i for i in ids if i in seen]:
            return [e for _, e in now], set()
        return drop, seen

    def set_items(self, pid: str, user: str, ids: list[str]) -> None:
        """Update a playlist in place to match ids in order."""
        for attempt in range(3):
            now = self.entries(pid, user)
            if [i for i, _ in now] == ids:
                return
            if attempt == 2:
                raise ValueError(f"playlist {pid} won't take its new order")
            drop, seen = self._diff_entries(now, ids, bool(attempt))
            for n in range(0, len(drop), 100):
                self("DELETE", f"/Playlists/{pid}/Items", entryIds=",".join(drop[n : n + 100]))
            self._insert_missing(pid, user, ids, seen)

    def items(self, user: str, kind: str, fields: str = "") -> list[JsonObj]:
        """Fetch all Jellyfin items of a given type for user."""
        out: list[JsonObj] = []
        start = 0
        while True:
            page = as_dict(
                self(
                    "GET",
                    "/Items",
                    userId=user,
                    Recursive="true",
                    IncludeItemTypes=kind,
                    Fields=fields,
                    StartIndex=start,
                    Limit=2000,
                )
            )
            got = [as_dict(i) for i in as_list(page.get("Items"))]
            out.extend(got)
            start += len(got)
            if not got or start >= as_int(page.get("TotalRecordCount")):
                return out


def _load_jf_state() -> dict[str, JsonObj]:
    try:
        raw = as_dict(parse_json(JF_STATE.read_text(encoding="utf-8")))
    except (OSError, ValueError):
        return {}
    return {k: as_dict(v) for k, v in raw.items()}


def _sync_one_playlist(
    jf: Jellyfin,
    user: str,
    alive: set[str],
    known: JsonObj | None,
    spec: tuple[str, list[str]],
) -> tuple[JsonObj, int, int]:
    title, ids = spec
    digest = hashlib.md5(",".join(ids).encode()).hexdigest()
    if known and as_str(known.get("id")) in alive:
        pid = as_str(known.get("id"))
        changed = 0
        if as_str(known.get("hash")) != digest:
            jf.set_items(pid, user, ids)
            changed = 1
        return {"id": pid, "hash": digest}, 0, changed
    ids_json: list[JsonValue] = list(ids)
    body: JsonObj = {"Name": title, "Ids": ids_json, "UserId": user, "MediaType": "Audio"}
    r = as_dict(jf("POST", "/Playlists", body))
    return {"id": as_str(r.get("Id")), "hash": digest}, 1, 0


def _prune_removed(jf: Jellyfin, state: dict[str, JsonObj], wanted: set[str], alive: set[str]) -> int:
    gone = 0
    for key, known in state.items():
        pid = as_str(known.get("id"))
        if key not in wanted and pid in alive:
            jf("DELETE", f"/Items/{pid}")
            gone += 1
    return gone


def jellyfin_sync(
    lists: list[tuple[str, str, list[ShelfTrack]]], user_name: str, quiet: bool
) -> None:
    """Create, update, and prune music-scout-managed playlists in Jellyfin."""
    jf = Jellyfin(JF_TOKEN.read_text(encoding="utf-8").strip())
    user = jf.user(user_name)
    have = {
        tail(as_str(i.get("Path"))): as_str(i.get("Id"))
        for i in jf.items(user, "Audio", "Path")
        if i.get("Path")
    }
    if not have:
        raise ValueError("Jellyfin lists no music for this user; left the playlists alone")
    alive = {as_str(i.get("Id")) for i in jf.items(user, "Playlist")}
    state = _load_jf_state()
    made, changed = 0, 0
    new_state: dict[str, JsonObj] = {}
    for key, title, rows in lists:
        ids = [have[t] for t in (tail(r.path) for r in rows) if t in have]
        if not ids:
            if key in state:
                new_state[key] = state[key]
            continue
        entry, m_inc, c_inc = _sync_one_playlist(jf, user, alive, state.get(key), (title, ids))
        new_state[key] = entry
        made += m_inc
        changed += c_inc
        save(JF_STATE, json.dumps({**state, **new_state}))
    gone = _prune_removed(jf, state, {key for key, _, _ in lists}, alive)
    save(JF_STATE, json.dumps(new_state))
    if not quiet or made or changed or gone:
        print(
            f"Jellyfin: {len(new_state)} playlists ({made} new, {changed} changed, {gone} removed)",
            file=sys.stderr,
        )

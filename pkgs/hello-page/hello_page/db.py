"""SQLite persistence layer for hello-page."""

from __future__ import annotations

import contextlib
import sqlite3
import threading
from collections.abc import Generator
from datetime import UTC, date, datetime, timedelta

from hello_page.config import DB_PATH, JsonDict, JsonValue, utc_now_iso

db_lock = threading.Lock()

SCHEMA = (
    "CREATE TABLE IF NOT EXISTS notes ("
    "day TEXT PRIMARY KEY, body TEXT NOT NULL, written_at TEXT NOT NULL)",
    "CREATE TABLE IF NOT EXISTS hearts (id INTEGER PRIMARY KEY, sent_at TEXT NOT NULL)",
    "CREATE TABLE IF NOT EXISTS visits (day TEXT PRIMARY KEY, seen_at TEXT NOT NULL)",
    "CREATE TABLE IF NOT EXISTS messages ("
    "id INTEGER PRIMARY KEY, who TEXT NOT NULL, body TEXT NOT NULL, "
    "at TEXT NOT NULL, read_at TEXT)",
    "CREATE TABLE IF NOT EXISTS seen (who TEXT PRIMARY KEY, at TEXT NOT NULL)",
)


@contextlib.contextmanager
def db() -> Generator[sqlite3.Connection]:
    conn = sqlite3.connect(DB_PATH, timeout=15)
    conn.row_factory = sqlite3.Row
    try:
        conn.execute("PRAGMA journal_mode=WAL")
        with conn:
            yield conn
    finally:
        conn.close()


def init_db() -> None:
    with db() as conn:
        for statement in SCHEMA:
            conn.execute(statement)


def _row_to_dict(row: sqlite3.Row) -> JsonDict:
    out: JsonDict = {}
    keys = row.keys()
    for key in keys:
        val: object = row[key]
        if isinstance(val, (bool, int, float, str)) or val is None:
            out[key] = val
    return out


def note_for(day: date) -> str | None:
    with db() as conn:
        row = conn.execute("SELECT body FROM notes WHERE day = ?", (day.isoformat(),)).fetchone()
    if row is None:
        return None
    body: object = row["body"]
    return body if isinstance(body, str) else None


def touch_seen(who: str) -> None:
    with db_lock, db() as conn:
        conn.execute("INSERT OR REPLACE INTO seen VALUES (?, ?)", (who, utc_now_iso()))


def seen_map() -> JsonDict:
    with db() as conn:
        return {str(r["who"]): str(r["at"]) for r in conn.execute("SELECT who, at FROM seen")}


def thread(limit: int = 200) -> list[JsonValue]:
    with db() as conn:
        rows = conn.execute(
            "SELECT id, who, body, at, read_at FROM messages ORDER BY id DESC LIMIT ?",
            (limit,),
        ).fetchall()
    return [_row_to_dict(r) for r in reversed(rows)]


def record_visit(day_iso: str) -> None:
    with db_lock, db() as conn:
        conn.execute("INSERT OR REPLACE INTO visits VALUES (?, ?)", (day_iso, utc_now_iso()))


def insert_her_message(body: str) -> bool:
    """Insert a message from her unless rate-limited (>=20 in 5 min). Returns True if inserted."""
    now = datetime.now(UTC)
    cutoff = (now - timedelta(minutes=5)).isoformat(timespec="seconds")
    with db_lock, db() as conn:
        row = conn.execute(
            "SELECT COUNT(*) c FROM messages WHERE who = 'her' AND at > ?", (cutoff,)
        ).fetchone()
        if int(row["c"]) >= 20:
            return False
        conn.execute(
            "INSERT INTO messages (who, body, at) VALUES ('her', ?, ?)",
            (body[:4000], now.isoformat(timespec="seconds")),
        )
    return True


def insert_heart() -> bool:
    """Insert a heart unless rate-limited (>=3 in 2 min). Returns True if inserted."""
    now = datetime.now(UTC)
    cutoff = (now - timedelta(minutes=2)).isoformat(timespec="seconds")
    with db_lock, db() as conn:
        row = conn.execute("SELECT COUNT(*) c FROM hearts WHERE sent_at > ?", (cutoff,)).fetchone()
        if int(row["c"]) >= 3:
            return False
        conn.execute("INSERT INTO hearts (sent_at) VALUES (?)", (now.isoformat(timespec="seconds"),))
    return True


def upsert_note(day: str, body: str) -> None:
    with db_lock, db() as conn:
        if body:
            conn.execute("INSERT OR REPLACE INTO notes VALUES (?, ?, ?)", (day, body[:4000], utc_now_iso()))
        else:
            conn.execute("DELETE FROM notes WHERE day = ?", (day,))


def insert_him_reply(body: str) -> None:
    now = utc_now_iso()
    with db_lock, db() as conn:
        conn.execute("INSERT INTO messages (who, body, at) VALUES ('him', ?, ?)", (body[:4000], now))
        conn.execute("UPDATE messages SET read_at = ? WHERE who = 'her' AND read_at IS NULL", (now,))


def mark_her_read() -> None:
    with db_lock, db() as conn:
        conn.execute(
            "UPDATE messages SET read_at = ? WHERE who = 'her' AND read_at IS NULL",
            (utc_now_iso(),),
        )


def admin_snapshot() -> tuple[list[JsonValue], list[JsonValue], JsonDict | None]:
    with db() as conn:
        notes: list[JsonValue] = [
            _row_to_dict(r)
            for r in conn.execute("SELECT day, body FROM notes ORDER BY day DESC LIMIT 30")
        ]
        hearts: list[JsonValue] = [
            str(r["sent_at"])
            for r in conn.execute("SELECT sent_at FROM hearts ORDER BY id DESC LIMIT 8").fetchall()
        ]
        last_visit_row = conn.execute(
            "SELECT day, seen_at FROM visits ORDER BY day DESC LIMIT 1"
        ).fetchone()
    last_visit = _row_to_dict(last_visit_row) if last_visit_row is not None else None
    return notes, hearts, last_visit


def archive_notes(today_iso: str) -> list[JsonValue]:
    with db() as conn:
        return [
            _row_to_dict(r)
            for r in conn.execute(
                "SELECT day, body FROM notes WHERE day < ? ORDER BY day DESC LIMIT 400",
                (today_iso,),
            )
        ]

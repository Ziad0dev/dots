"""Daily content selection, ntfy notifications, and today/archive payloads."""

from __future__ import annotations

import random
import urllib.error
import urllib.request
from datetime import date

from hello_page.astronomy import DAY_RULER, PLANET_GLYPH, moon_for
from hello_page.config import (
    JsonDict,
    JsonValue,
    as_bool,
    as_int,
    as_list,
    as_str,
    day_index,
    get_cfg,
    her_today,
    load_json,
)
from hello_page.db import archive_notes, note_for


def verse_state() -> JsonDict:
    lines = as_list(load_json("verse.json", []))
    idx = day_index()
    if idx < 0 or not lines:
        return {"revealed": [], "today": None, "day": 0, "total": len(lines), "done": False}
    idx = min(idx, len(lines) - 1)
    revealed = lines[: idx + 1]
    return {
        "revealed": revealed[:-1] if revealed else [],
        "today": revealed[-1] if revealed else None,
        "day": idx + 1,
        "total": len(lines),
        "done": idx >= len(lines) - 1,
    }


def deck_order(cycle: int | str, size: int) -> list[int]:
    order = list(range(size))
    random.Random(f"{as_str(get_cfg().get('deck_seed'))}:{cycle}").shuffle(order)
    return order


def poem_of_day() -> JsonDict | None:
    poems = as_list(load_json("poems.json", []))
    if not poems:
        return None
    idx = max(day_index(), 0)
    cycle, offset = divmod(idx, len(poems))
    n = deck_order(f"pm{cycle}", len(poems))[offset]
    return {"text": poems[n], "number": n + 1, "total": len(poems)}


def record_of_day() -> JsonValue:
    records = as_list(load_json("records.json", []))
    if not records:
        return None
    idx = max(day_index(), 0)
    cycle, offset = divmod(idx, len(records))
    return records[deck_order(cycle, len(records))[offset]]


def fallback_note() -> JsonValue:
    lines = as_list(load_json("fallbacks.json", ["thinking about you."]))
    if not lines:
        return "thinking about you."
    idx = max(day_index(), 0)
    cycle, offset = divmod(idx, len(lines))
    return lines[deck_order(f"fb{cycle}", len(lines))[offset]]


def push(body: str, tags: str = "heart", title: str | None = None) -> bool:
    cfg = get_cfg()
    topic = as_str(cfg.get("ntfy_topic")).strip()
    if not topic:
        return False
    server = as_str(cfg.get("ntfy_server"), "https://ntfy.sh").rstrip("/")
    hdr_title = (title or as_str(cfg.get("her_name"))).encode("utf-8").decode("latin-1", "replace")
    req = urllib.request.Request(
        f"{server}/{topic}",
        data=body.encode("utf-8"),
        headers={"Title": hdr_title, "Tags": tags, "Priority": "default"},
    )
    try:
        with urllib.request.urlopen(req, timeout=6) as resp:
            resp.read()
        return True
    except (OSError, urllib.error.URLError, ValueError):
        return False


def send_heart() -> bool:
    return push(as_str(get_cfg().get("heart_message"), "she's thinking about you"))


def _in_birthday_window(today: date, birthday: str, open_days: int) -> bool:
    if not birthday:
        return False
    month, day = (int(x) for x in birthday[-5:].split("-"))
    for year in (today.year, today.year - 1):
        try:
            since = (today - date(year, month, day)).days
        except ValueError:
            continue
        if 0 <= since <= open_days:
            return True
    return False


def payload_today() -> JsonDict:
    cfg = get_cfg()
    today = her_today()
    note = note_for(today)
    birthday = as_str(cfg.get("birthday"))
    is_birthday = bool(birthday) and today.strftime("%m-%d") == birthday[-5:]
    open_days = as_int(cfg.get("game_open_days"), 30)
    window = _in_birthday_window(today, birthday, open_days)
    unit_raw = as_str(cfg.get("weather_unit"), "c").lower()
    ruler = DAY_RULER[today.weekday()]
    return {
        "her_name": cfg.get("her_name"),
        "my_name": cfg.get("my_name"),
        "her_timezone": cfg.get("her_timezone"),
        "my_timezone": cfg.get("my_timezone"),
        "date": today.isoformat(),
        "verse": verse_state(),
        "note": {"body": note or fallback_note(), "is_fallback": note is None},
        "record": record_of_day(),
        "poem": poem_of_day(),
        "moon": moon_for(today),
        "day_ruler": ruler,
        "day_glyph": PLANET_GLYPH[ruler],
        "birthday": is_birthday,
        "game_unlocked": as_bool(cfg.get("game_enabled"), True)
        and (window or as_bool(cfg.get("game_always_open"))),
        "search_url": as_str(cfg.get("search_url"), "https://duckduckgo.com/?q=%s"),
        "links": load_json("links.json", []),
        "my_place": as_str(cfg.get("my_weather_place")),
        "weather_unit": "f" if unit_raw.startswith("f") else "c",
    }


def payload_archive() -> JsonDict:
    return {"notes": archive_notes(her_today().isoformat()), "verse": verse_state()}

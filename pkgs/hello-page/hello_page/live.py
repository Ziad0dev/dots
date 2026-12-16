"""Live external data fetchers (Last.fm, Open-Meteo weather, NOAA aurora) with TTL cache."""

from __future__ import annotations

import json
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable
from datetime import UTC, datetime, timedelta

from hello_page.astronomy import sky_now
from hello_page.config import (
    JsonDict,
    JsonValue,
    as_dict,
    as_float,
    as_int,
    as_list,
    as_str,
    get_cfg,
    tz,
)

LIVE_ERRORS = (OSError, urllib.error.URLError, ValueError, KeyError, TypeError)

WEATHER_WORDS: dict[int, str] = {
    0: "clear", 1: "mostly clear", 2: "half a sky", 3: "overcast",
    45: "fog", 48: "freezing fog",
    51: "drizzle", 53: "drizzle", 55: "heavy drizzle",
    56: "freezing drizzle", 57: "freezing drizzle",
    61: "rain", 63: "rain", 65: "hard rain",
    66: "freezing rain", 67: "freezing rain",
    71: "snow", 73: "snow", 75: "deep snow", 77: "snow grains",
    80: "rain in bursts", 81: "rain in bursts", 82: "downpour",
    85: "snow squalls", 86: "snow squalls",
    95: "thunder", 96: "thunder and hail", 99: "thunder and hail",
}

AURORA_WORDS: tuple[tuple[int, str], ...] = (
    (8, "the sky is going to do something absurd"),
    (7, "a severe storm — this is a once-in-years sky"),
    (6, "a strong storm, bright and moving"),
    (5, "a real storm, overhead and green"),
    (4, "active — look up if it is dark"),
    (3, "likely overhead tonight"),
    (2, "quiet, but you are far enough north"),
)

_cache: dict[str, tuple[float, JsonValue]] = {}
_cache_lock = threading.Lock()


def cached(key: str, ttl: float, producer: Callable[[], JsonValue]) -> JsonValue:
    now = time.time()
    with _cache_lock:
        hit = _cache.get(key)
        if hit and hit[0] > now:
            return hit[1]
    try:
        value = producer()
    except LIVE_ERRORS:
        value = None
    with _cache_lock:
        stale = _cache.get(key)
        if value is None:
            return stale[1] if stale else None
        _cache[key] = (now + ttl, value)
    return value


def get_json(url: str, timeout: int = 6) -> JsonValue:
    req = urllib.request.Request(url, headers={"User-Agent": "quiet/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        parsed: JsonValue = json.loads(resp.read().decode("utf-8"))
    return parsed


def lastfm(method: str, user: str, extra: dict[str, str | int]) -> JsonDict | None:
    key = as_str(get_cfg().get("lastfm_api_key")).strip()
    if not user or not key:
        return None
    params: dict[str, str | int] = {"method": method, "user": user, "api_key": key, "format": "json"}
    params.update(extra)
    return as_dict(get_json("https://ws.audioscrobbler.com/2.0/?" + urllib.parse.urlencode(params)))


def _as_item_list(val: JsonValue) -> list[JsonDict]:
    if isinstance(val, dict):
        return [val]
    return [as_dict(item) for item in as_list(val)]


def recent_for(user: str) -> JsonDict | None:
    data = lastfm("user.getrecenttracks", user, {"limit": 1})
    if not data:
        return None
    tracks = _as_item_list(as_dict(data.get("recenttracks")).get("track"))
    if not tracks:
        return None
    track = tracks[0]
    images = {
        as_str(as_dict(i).get("size")): as_str(as_dict(i).get("#text"))
        for i in as_list(track.get("image"))
        if as_str(as_dict(i).get("#text"))
    }
    return {
        "track": track.get("name"),
        "artist": as_dict(track.get("artist")).get("#text"),
        "album": as_dict(track.get("album")).get("#text"),
        "art": images.get("extralarge") or images.get("large") or images.get("medium"),
        "now": as_dict(track.get("@attr")).get("nowplaying") == "true",
        "url": track.get("url"),
    }


def fetch_lastfm() -> JsonValue:
    return recent_for(as_str(get_cfg().get("lastfm_user")).strip())


def fetch_lastfm_mine() -> JsonValue:
    return recent_for(as_str(get_cfg().get("my_lastfm_user")).strip())


def top_artists(user: str, count: int = 30) -> list[str]:
    data = lastfm("user.gettopartists", user, {"period": "7day", "limit": count})
    if not data:
        return []
    artists = _as_item_list(as_dict(data.get("topartists")).get("artist"))
    return [name for a in artists if (name := as_str(a.get("name")))]


def fetch_overlap() -> JsonValue:
    cfg = get_cfg()
    hers = top_artists(as_str(cfg.get("lastfm_user")).strip())
    his = top_artists(as_str(cfg.get("my_lastfm_user")).strip())
    if not hers or not his:
        return None
    lower = {n.lower(): n for n in hers}
    seen: set[str] = set()
    out: list[JsonValue] = []
    for name in (lower[n.lower()] for n in his if n.lower() in lower):
        key = name.lower()
        if key not in seen:
            seen.add(key)
            out.append(name)
    return out[:4]


def _daylight_span(rises: list[str], sets: list[str], idx: int) -> float | None:
    if idx < 0 or idx >= len(rises) or idx >= len(sets):
        return None
    try:
        return (datetime.fromisoformat(sets[idx]) - datetime.fromisoformat(rises[idx])).total_seconds()
    except ValueError:
        return None


def _attach_daylight(out: JsonDict, today_span: float | None, yest_span: float | None) -> None:
    if not today_span:
        return
    out["daylight"] = f"{int(today_span // 3600)}h {int(today_span % 3600 // 60)}m"
    if not yest_span:
        return
    diff = round((today_span - yest_span) / 60)
    if diff:
        out["daylight_change"] = f"{abs(diff)} min {'more' if diff > 0 else 'less'} than yesterday"


def _nws_station_for(lat: float, lon: float) -> str:
    url = f"https://api.weather.gov/points/{lat:.4f},{lon:.4f}"
    try:
        pts = as_dict(get_json(url, timeout=5))
    except urllib.error.HTTPError as err:
        if err.code == 404:
            return ""
        raise
    stations_url = as_str(as_dict(pts.get("properties")).get("observationStations"))
    if not stations_url:
        return ""
    st = as_dict(get_json(stations_url, timeout=5))
    features = as_list(st.get("features"))
    if not features:
        return ""
    return as_str(as_dict(as_dict(features[0]).get("properties")).get("stationIdentifier"))


def _fetch_nws_current(lat: float, lon: float) -> JsonDict | None:
    """Return real-time NWS METAR observation for US coordinates, or None elsewhere."""
    station = as_str(cached(f"nws-station:{lat:.3f},{lon:.3f}", 86400, lambda: _nws_station_for(lat, lon)))
    if not station:
        return None
    try:
        obs = as_dict(get_json(f"https://api.weather.gov/stations/{station}/observations/latest", timeout=5))
    except LIVE_ERRORS:
        return None
    props = as_dict(obs.get("properties"))
    temp = as_float(as_dict(props.get("temperature")).get("value"))
    if temp is None:
        return None
    wind_val = as_float(as_dict(props.get("windSpeed")).get("value"))
    wind_unit = as_str(as_dict(props.get("windSpeed")).get("unitCode"))
    wind_kmh = wind_val * 3.6 if (wind_val is not None and "m_s-1" in wind_unit) else wind_val
    return {
        "temp": round(temp, 1),
        "wind": round(wind_kmh) if wind_kmh is not None else None,
        "words": as_str(props.get("textDescription")).strip().lower(),
    }


def fetch_weather_at(
    lat: float | None, lon: float | None, place: str, tzname: str
) -> JsonDict | None:
    if lat is None or lon is None:
        return None
    url = "https://api.open-meteo.com/v1/forecast?" + urllib.parse.urlencode({
        "latitude": lat, "longitude": lon,
        "current": "temperature_2m,weather_code,wind_speed_10m",
        "daily": "sunrise,sunset", "timezone": tzname, "past_days": 1, "forecast_days": 2,
    })
    data = as_dict(get_json(url))
    cur, daily = as_dict(data.get("current")), as_dict(data.get("daily"))
    days = [as_str(d) for d in as_list(daily.get("time"))]
    rises = [as_str(r) for r in as_list(daily.get("sunrise"))]
    sets = [as_str(s) for s in as_list(daily.get("sunset"))]
    here = datetime.now(tz(tzname)).date().isoformat()
    idx = days.index(here) if here in days else min(1, len(days) - 1)
    temp = as_float(cur.get("temperature_2m"))
    wind = as_float(cur.get("wind_speed_10m"))
    words = WEATHER_WORDS.get(as_int(cur.get("weather_code"), -1), "")
    nws = _fetch_nws_current(lat, lon)
    if nws is not None:
        temp = as_float(nws.get("temp"))
        wind = as_float(nws.get("wind")) if nws.get("wind") is not None else wind
        words = as_str(nws.get("words")) or words
    out: JsonDict = {
        "temp": round(temp, 1) if temp is not None else None,
        "words": words,
        "wind": round(wind) if wind is not None else None,
        "place": place,
        "sunrise": rises[idx][-5:] if 0 <= idx < len(rises) else None,
        "sunset": sets[idx][-5:] if 0 <= idx < len(sets) else None,
        "_suns": {
            "rise": rises[idx] if 0 <= idx < len(rises) else None,
            "set": sets[idx] if 0 <= idx < len(sets) else None,
            "next_rise": rises[idx + 1] if 0 <= idx + 1 < len(rises) else None,
            "prev_set": sets[idx - 1] if 0 <= idx - 1 < len(sets) else None,
        },
    }
    _attach_daylight(out, _daylight_span(rises, sets, idx), _daylight_span(rises, sets, idx - 1))
    return out


def _aurora_phrase(best: float) -> str:
    for floor, phrase in AURORA_WORDS:
        if best >= floor:
            return phrase
    return ""


def _parse_aurora_row(raw: JsonValue) -> tuple[datetime, float] | None:
    if isinstance(raw, dict):
        ts_raw, kp_raw = as_str(raw.get("time_tag")), raw.get("kp")
    elif isinstance(raw, list) and len(raw) >= 2:
        ts_raw, kp_raw = as_str(raw[0]), raw[1]
    else:
        return None
    try:
        when = datetime.fromisoformat(ts_raw).replace(tzinfo=UTC)
        value = float(str(kp_raw))
    except ValueError:
        return None
    return when, value


def _scan_aurora_rows(rows: list[JsonValue], now: datetime) -> tuple[float | None, float | None, datetime | None]:
    latest: float | None = None
    peak: float | None = None
    peak_at: datetime | None = None
    for raw in rows:
        parsed = _parse_aurora_row(raw)
        if parsed is None:
            continue
        when, value = parsed
        if when <= now:
            latest = value
        elif when <= now + timedelta(hours=24) and (peak is None or value > peak):
            peak, peak_at = value, when
    return latest, peak, peak_at


def fetch_aurora() -> JsonValue:
    rows = as_list(get_json("https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json"))
    if len(rows) < 2:
        return None
    latest, peak, peak_at = _scan_aurora_rows(rows, datetime.now(UTC))
    kp = latest if latest is not None else peak
    if kp is None:
        return None
    best = max(kp, peak or 0.0)
    cfg = get_cfg()
    thresh = as_float(cfg.get("aurora_threshold"))
    return {
        "kp": round(kp, 1),
        "peak": round(peak, 1) if peak is not None else None,
        "peak_at": peak_at.astimezone(tz(as_str(cfg.get("her_timezone")))).strftime("%H:%M") if peak_at else None,
        "words": _aurora_phrase(best),
        "worth_saying": best >= (thresh if thresh is not None else 3.0),
    }


def fetch_weather() -> JsonValue:
    cfg = get_cfg()
    return fetch_weather_at(
        as_float(cfg.get("weather_lat")),
        as_float(cfg.get("weather_lon")),
        as_str(cfg.get("weather_place")),
        as_str(cfg.get("her_timezone")),
    )


def fetch_weather_mine() -> JsonValue:
    cfg = get_cfg()
    return fetch_weather_at(
        as_float(cfg.get("my_weather_lat")),
        as_float(cfg.get("my_weather_lon")),
        as_str(cfg.get("my_weather_place")),
        as_str(cfg.get("my_timezone")),
    )


def payload_live() -> JsonDict:
    weather = as_dict(cached("weather", 900, fetch_weather))
    weather_mine = as_dict(cached("weather-mine", 900, fetch_weather_mine))
    suns_val = weather.get("_suns")
    suns = as_dict(suns_val) if isinstance(suns_val, dict) else None
    clean_weather = {k: v for k, v in weather.items() if k != "_suns"} or None
    clean_mine = {k: v for k, v in weather_mine.items() if k != "_suns"} or None
    return {
        "playing": cached("lastfm", 40, fetch_lastfm),
        "playing_mine": cached("lastfm-mine", 40, fetch_lastfm_mine),
        "overlap": cached("overlap", 3600, fetch_overlap),
        "weather": clean_weather,
        "weather_mine": clean_mine,
        "sky": sky_now(suns),
        "aurora": cached("aurora", 1800, fetch_aurora),
    }

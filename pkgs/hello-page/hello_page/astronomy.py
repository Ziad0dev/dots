"""Lunar phase, mansions, zodiac longitudes, Mercury retrograde, and planetary hours."""

from __future__ import annotations

import math
from datetime import UTC, date, datetime, timedelta

from hello_page.config import JsonDict, as_str, her_now

MOONS: tuple[tuple[str, str], ...] = (
    ("new moon", "\u25cf"),
    ("waxing crescent", "\u263d"),
    ("first quarter", "\u25d1"),
    ("waxing gibbous", "\u25d5"),
    ("full moon", "\u25cb"),
    ("waning gibbous", "\u25d4"),
    ("last quarter", "\u25d0"),
    ("waning crescent", "\u263e"),
)

MANSIONS: tuple[str, ...] = (
    "Al-Sharatain", "Al-Butain", "Al-Thurayya", "Al-Dabaran", "Al-Haq'ah", "Al-Han'ah",
    "Al-Dhira", "Al-Nathrah", "Al-Tarf", "Al-Jabhah", "Al-Zubrah", "Al-Sarfah",
    "Al-Awwa", "Al-Simak", "Al-Ghafr", "Al-Zubana", "Al-Iklil", "Al-Qalb",
    "Al-Shaulah", "Al-Na'aim", "Al-Baldah", "Sa'd al-Dhabih", "Sa'd Bula",
    "Sa'd al-Su'ud", "Sa'd al-Akhbiyah", "Al-Fargh al-Muqaddam",
    "Al-Fargh al-Mu'akhkhar", "Batn al-Hut",
)

SIGNS: tuple[str, ...] = (
    "Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo",
    "Libra", "Scorpio", "Sagittarius", "Capricorn", "Aquarius", "Pisces",
)
GLYPHS: tuple[str, ...] = ("♈", "♉", "♊", "♋", "♌", "♍", "♎", "♏", "♐", "♑", "♒", "♓")

# JPL approximate elements, valid 1800-2050
ELEMENTS: dict[str, tuple[float, ...]] = {
    "mercury": (
        0.38709927, 0.20563593, 7.00497902, 252.25032350, 77.45779628, 48.33076593,
        0.00000037, 0.00001906, -0.00594749, 149472.67411175, 0.16047689, -0.12534081,
    ),
    "earth": (
        1.00000261, 0.01671123, -0.00001531, 100.46457166, 102.93768193, 0.0,
        0.00000562, -0.00004392, -0.01294668, 35999.37244981, 0.32327364, 0.0,
    ),
}

CHALDEAN: tuple[str, ...] = ("Saturn", "Jupiter", "Mars", "Sun", "Venus", "Mercury", "Moon")
DAY_RULER: dict[int, str] = {
    0: "Moon", 1: "Mars", 2: "Mercury", 3: "Jupiter", 4: "Venus", 5: "Saturn", 6: "Sun",
}
PLANET_GLYPH: dict[str, str] = {
    "Saturn": "♄", "Jupiter": "♃", "Mars": "♂", "Sun": "☉",
    "Venus": "♀", "Mercury": "☿", "Moon": "☾",
}


def jd(dt: datetime) -> float:
    return dt.replace(tzinfo=UTC).timestamp() / 86400.0 + 2440587.5


def norm(x: float) -> float:
    return x % 360.0


def sign_of(lon: float) -> JsonDict:
    i = int(norm(lon) // 30)
    return {"sign": SIGNS[i], "glyph": GLYPHS[i], "degree": round(norm(lon) % 30, 1)}


def sun_longitude(d: float) -> float:
    mean_lon = norm(280.460 + 0.9856474 * d)
    anom = math.radians(norm(357.528 + 0.9856003 * d))
    return norm(mean_lon + 1.915 * math.sin(anom) + 0.020 * math.sin(2 * anom))


def moon_longitude(d: float) -> float:
    mean_lon = norm(218.316 + 13.176396 * d)
    m_anom = math.radians(norm(134.963 + 13.064993 * d))
    elong = math.radians(norm(297.850 + 12.190749 * d))
    s_anom = math.radians(norm(357.529 + 0.98560028 * d))
    arg_lat = math.radians(norm(93.272 + 13.229350 * d))
    lon = (
        mean_lon
        + 6.289 * math.sin(m_anom)
        - 1.274 * math.sin(2 * elong - m_anom)
        + 0.658 * math.sin(2 * elong)
        + 0.214 * math.sin(2 * m_anom)
        - 0.186 * math.sin(s_anom)
        - 0.114 * math.sin(2 * arg_lat)
        + 0.059 * math.sin(2 * elong - 2 * m_anom)
        + 0.057 * math.sin(2 * elong - s_anom - m_anom)
        + 0.053 * math.sin(2 * elong + m_anom)
        - 0.046 * math.sin(2 * elong - s_anom)
        - 0.041 * math.sin(m_anom - s_anom)
    )
    return norm(lon)


def heliocentric(body: str, d: float) -> tuple[float, float, float]:
    a0, e0, i0, l0, w0, o0, da, de, di, dl, dw, do = ELEMENTS[body]
    centuries = d / 36525.0
    a, e = a0 + da * centuries, e0 + de * centuries
    inc = math.radians(i0 + di * centuries)
    lon = norm(l0 + dl * centuries)
    w_bar = w0 + dw * centuries
    node = norm(o0 + do * centuries)
    mean_anom = math.radians(norm(lon - w_bar))
    ecc = mean_anom
    for _ in range(60):
        delta = (ecc - e * math.sin(ecc) - mean_anom) / (1 - e * math.cos(ecc))
        ecc -= delta
        if abs(delta) < 1e-12:
            break
    xv, yv = a * (math.cos(ecc) - e), a * math.sqrt(1 - e * e) * math.sin(ecc)
    true_anom, rad = math.atan2(yv, xv), math.hypot(xv, yv)
    u_arg, node_rad = true_anom + math.radians(norm(w_bar - node)), math.radians(node)
    x = rad * (math.cos(node_rad) * math.cos(u_arg) - math.sin(node_rad) * math.sin(u_arg) * math.cos(inc))
    y = rad * (math.sin(node_rad) * math.cos(u_arg) + math.cos(node_rad) * math.sin(u_arg) * math.cos(inc))
    z = rad * (math.sin(u_arg) * math.sin(inc))
    return x, y, z


def mercury_geocentric_longitude(d: float) -> float:
    mx, my, _ = heliocentric("mercury", d)
    ex, ey, _ = heliocentric("earth", d)
    return norm(math.degrees(math.atan2(my - ey, mx - ex)))


def mercury_retrograde(d: float) -> bool:
    a = mercury_geocentric_longitude(d - 0.5)
    b = mercury_geocentric_longitude(d + 0.5)
    return ((b - a + 540) % 360 - 180) < 0


def planetary_hour(
    now: datetime,
    sunrise: datetime,
    sunset: datetime,
    next_sunrise: datetime | None,
    prev_sunset: datetime | None,
) -> JsonDict | None:
    """Unequal hours: 12 between sunrise and sunset, 12 between sunset and next sunrise."""
    if now < sunrise:
        start, end, night, ruler_day = prev_sunset, sunrise, True, (now.weekday() - 1) % 7
    elif now < sunset:
        start, end, night, ruler_day = sunrise, sunset, False, now.weekday()
    else:
        start, end, night, ruler_day = sunset, next_sunrise, True, now.weekday()
    if start is None or end is None:
        return None
    span = (end - start).total_seconds() / 12.0
    if span <= 0:
        return None
    idx = min(int((now - start).total_seconds() / span), 11)
    day_ruler = DAY_RULER[ruler_day]
    first = CHALDEAN.index(day_ruler)
    ruler = CHALDEAN[(first + idx + (12 if night else 0)) % 7]
    return {
        "ruler": ruler,
        "glyph": PLANET_GLYPH[ruler],
        "index": idx + 1,
        "night": night,
        "ends": (start + timedelta(seconds=span * (idx + 1))).strftime("%H:%M"),
        "day_ruler": day_ruler,
    }


def moon_for(day: date) -> JsonDict:
    ref = datetime(2000, 1, 6, 18, 14, tzinfo=UTC)
    noon = datetime(day.year, day.month, day.day, 12, tzinfo=UTC)
    synodic = 29.530588853
    turns = ((noon - ref).total_seconds() / 86400.0) / synodic
    phase = turns - math.floor(turns)
    name, glyph = MOONS[int(phase * 8 + 0.5) % 8]
    d = jd(noon.replace(tzinfo=None)) - 2451545.0
    mansion_idx = int(moon_longitude(d) // (360 / 28)) % 28
    return {
        "name": name,
        "glyph": glyph,
        "illumination": round((1 - math.cos(2 * math.pi * phase)) * 50),
        "age": round(phase * synodic),
        "mansion": mansion_idx + 1,
        "mansion_name": MANSIONS[mansion_idx],
        "until_full": round(((0.5 - phase) % 1.0) * synodic),
        "until_new": round(((0.0 - phase) % 1.0) * synodic),
    }


def _compute_hour(now: datetime, suns: JsonDict) -> JsonDict | None:
    rise_s, set_s = as_str(suns.get("rise")), as_str(suns.get("set"))
    if not (rise_s and set_s):
        return None
    try:
        tzinfo = now.tzinfo
        rise = datetime.fromisoformat(rise_s).replace(tzinfo=tzinfo)
        sunset = datetime.fromisoformat(set_s).replace(tzinfo=tzinfo)
        next_s, prev_s = as_str(suns.get("next_rise")), as_str(suns.get("prev_set"))
        next_rise = datetime.fromisoformat(next_s).replace(tzinfo=tzinfo) if next_s else None
        prev_set = datetime.fromisoformat(prev_s).replace(tzinfo=tzinfo) if prev_s else None
        return planetary_hour(now, rise, sunset, next_rise, prev_set)
    except ValueError:
        return None


def sky_now(suns: JsonDict | None) -> JsonDict:
    now = her_now()
    d = jd(now.astimezone(UTC).replace(tzinfo=None)) - 2451545.0
    out: JsonDict = {
        "sun": sign_of(sun_longitude(d)),
        "moon": sign_of(moon_longitude(d)),
        "mercury_retrograde": mercury_retrograde(d),
    }
    if suns:
        hour = _compute_hour(now, suns)
        if hour is not None:
            out["hour"] = hour
    return out

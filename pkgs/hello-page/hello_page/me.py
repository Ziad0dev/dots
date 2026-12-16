"""Personal futuristic dashboard payload (AI news, tech news, stocks, weather, aurora, X links)."""

from __future__ import annotations

import json
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

from hello_page.config import (
    JsonDict,
    JsonValue,
    as_dict,
    as_float,
    as_int,
    as_list,
    as_str,
    get_cfg,
    load_json,
)
from hello_page.live import (
    LIVE_ERRORS,
    cached,
    fetch_aurora,
    fetch_weather,
    fetch_weather_mine,
)

UA = {"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) hello-page/1.0"}

DEFAULT_TICKERS: list[str] = ["NVDA", "MSFT", "GOOGL", "AAPL", "AMZN", "META", "SPY", "BTC-USD"]

DEFAULT_X_LINKS: list[JsonDict] = [
    {"name": "X Home", "handle": "x.com/home", "group": "feed", "url": "https://x.com/home"},
    {"name": "X Bookmarks", "handle": "saved", "group": "feed", "url": "https://x.com/i/bookmarks"},
    {"name": "Andrej Karpathy", "handle": "@karpathy", "group": "ai", "url": "https://x.com/karpathy"},
    {"name": "Anthropic", "handle": "@AnthropicAI", "group": "ai", "url": "https://x.com/AnthropicAI"},
    {"name": "Google DeepMind", "handle": "@GoogleDeepMind", "group": "ai", "url": "https://x.com/GoogleDeepMind"},
    {"name": "OpenAI", "handle": "@OpenAI", "group": "ai", "url": "https://x.com/OpenAI"},
    {"name": "Demis Hassabis", "handle": "@demishassabis", "group": "ai", "url": "https://x.com/demishassabis"},
    {"name": "Simon Willison", "handle": "@simonw", "group": "ai", "url": "https://x.com/simonw"},
    {"name": "Hugging Face", "handle": "@huggingface", "group": "ai", "url": "https://x.com/huggingface"},
    {"name": "DeItaone", "handle": "@DeItaone", "group": "markets", "url": "https://x.com/DeItaone"},
    {"name": "Unusual Whales", "handle": "@unusual_whales", "group": "markets", "url": "https://x.com/unusual_whales"},
    {"name": "Kobeissi Letter", "handle": "@KobeissiLetter", "group": "markets", "url": "https://x.com/KobeissiLetter"},
]


def _http_bytes(url: str, timeout: int = 8) -> bytes:
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return bytes(resp.read())


def _http_json(url: str, timeout: int = 8) -> JsonValue:
    parsed: JsonValue = json.loads(_http_bytes(url, timeout=timeout).decode("utf-8"))
    return parsed


def _safe_url(raw: str) -> str:
    s = raw.strip()
    return s if s.startswith(("https://", "http://")) else ""


def _hn_item(hit: JsonDict, source: str) -> JsonDict | None:
    title = as_str(hit.get("title")).strip()
    obj_id = as_str(hit.get("objectID")).strip()
    url = _safe_url(as_str(hit.get("url"))) or (f"https://news.ycombinator.com/item?id={obj_id}" if obj_id else "")
    if not title or not url:
        return None
    return {
        "title": title,
        "url": url,
        "source": source,
        "points": as_int(hit.get("points")),
        "comments": as_int(hit.get("num_comments")),
        "at": as_str(hit.get("created_at")),
        "discuss": f"https://news.ycombinator.com/item?id={obj_id}" if obj_id else "",
    }


def _fetch_ai_news() -> JsonValue:
    query = urllib.parse.urlencode({
        "tags": "story",
        "query": "AI",
        "numericFilters": "points>40",
        "hitsPerPage": 12,
    })
    data = as_dict(_http_json("https://hn.algolia.com/api/v1/search_by_date?" + query))
    items: list[JsonValue] = []
    for raw in as_list(data.get("hits")):
        item = _hn_item(as_dict(raw), "HN")
        if item is not None:
            items.append(item)
    return items[:10]


def _lobsters_item(raw: JsonDict) -> JsonDict | None:
    title = as_str(raw.get("title")).strip()
    url = _safe_url(as_str(raw.get("url")) or as_str(raw.get("short_id_url")))
    if not title or not url:
        return None
    return {
        "title": title,
        "url": url,
        "source": "Lobsters",
        "points": as_int(raw.get("score")),
        "comments": as_int(raw.get("comment_count")),
        "at": as_str(raw.get("created_at")),
        "discuss": _safe_url(as_str(raw.get("comments_url"))),
    }


def _fetch_tech_news() -> JsonValue:
    out: list[JsonValue] = []
    hn = as_dict(_http_json("https://hn.algolia.com/api/v1/search?tags=front_page&hitsPerPage=10"))
    for raw in as_list(hn.get("hits")):
        item = _hn_item(as_dict(raw), "HN")
        if item is not None:
            out.append(item)
    try:
        lob = as_list(_http_json("https://lobste.rs/hottest.json"))
    except LIVE_ERRORS:
        lob = []
    for raw in lob[:8]:
        item = _lobsters_item(as_dict(raw))
        if item is not None:
            out.append(item)
    return out


def _fetch_stock_news() -> JsonValue:
    url = "https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=10000664"
    root = ET.fromstring(_http_bytes(url))
    out: list[JsonValue] = []
    for node in root.findall(".//item")[:10]:
        title = (node.findtext("title") or "").strip()
        link = _safe_url(node.findtext("link") or "")
        if title and link:
            out.append({
                "title": title,
                "url": link,
                "source": "CNBC",
                "at": (node.findtext("pubDate") or "").strip(),
            })
    return out


def _fetch_one_quote(symbol: str) -> JsonDict | None:
    enc = urllib.parse.quote(symbol, safe="-^.")
    url = f"https://query1.finance.yahoo.com/v8/finance/chart/{enc}?interval=1d&range=2d"
    try:
        data = as_dict(_http_json(url, timeout=6))
    except LIVE_ERRORS:
        return None
    results = as_list(as_dict(data.get("chart")).get("result"))
    if not results:
        return None
    meta = as_dict(as_dict(results[0]).get("meta"))
    price = as_float(meta.get("regularMarketPrice"))
    prev = as_float(meta.get("chartPreviousClose"))
    if price is None:
        return None
    pct = round(((price - prev) / prev) * 100.0, 2) if prev else 0.0
    return {
        "symbol": symbol,
        "price": round(price, 2),
        "change_pct": pct,
        "currency": as_str(meta.get("currency"), "USD"),
    }


def _configured_tickers() -> list[str]:
    raw = as_list(get_cfg().get("me_tickers"))
    tickers = [s.strip().upper() for item in raw if (s := as_str(item).strip())]
    return tickers[:12] if tickers else DEFAULT_TICKERS


def _fetch_quotes() -> JsonValue:
    tickers = _configured_tickers()
    with ThreadPoolExecutor(max_workers=6) as pool:
        results = list(pool.map(_fetch_one_quote, tickers))
    return [q for q in results if q is not None]


def _x_links() -> list[JsonValue]:
    custom = as_list(load_json("me_links.json", []))
    return custom if custom else list(DEFAULT_X_LINKS)


def _strip_suns(weather: JsonDict) -> JsonDict | None:
    return {k: v for k, v in weather.items() if k != "_suns"} or None


def payload_me() -> JsonDict:
    cfg = get_cfg()
    with ThreadPoolExecutor(max_workers=6) as pool:
        f_mine = pool.submit(cached, "weather-mine", 900, fetch_weather_mine)
        f_hers = pool.submit(cached, "weather", 900, fetch_weather)
        f_aurora = pool.submit(cached, "aurora", 1800, fetch_aurora)
        f_ai = pool.submit(cached, "me-ai-news", 1200, _fetch_ai_news)
        f_tech = pool.submit(cached, "me-tech-news", 1200, _fetch_tech_news)
        f_stock = pool.submit(cached, "me-stock-news", 900, _fetch_stock_news)
        f_quotes = pool.submit(cached, "me-quotes", 600, _fetch_quotes)
        weather_mine = _strip_suns(as_dict(f_mine.result()))
        weather_other = _strip_suns(as_dict(f_hers.result()))
        aurora = f_aurora.result()
        ai_news = f_ai.result() or []
        tech_news = f_tech.result() or []
        stock_news = f_stock.result() or []
        quotes = f_quotes.result() or []

    return {
        "name": as_str(cfg.get("my_name"), "me"),
        "my_timezone": as_str(cfg.get("my_timezone"), "UTC"),
        "other_timezone": as_str(cfg.get("her_timezone"), "UTC"),
        "my_place": as_str(cfg.get("my_weather_place"), "local"),
        "other_place": as_str(cfg.get("weather_place"), ""),
        "weather_unit": "f" if as_str(cfg.get("weather_unit"), "c").lower().startswith("f") else "c",
        "weather": weather_mine,
        "weather_other": weather_other,
        "aurora": aurora,
        "ai_news": ai_news,
        "tech_news": tech_news,
        "stock_news": stock_news,
        "quotes": quotes,
        "x_links": _x_links(),
    }

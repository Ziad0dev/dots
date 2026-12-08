"""Tools that let a local model search and read the offline library.

An OpenAPI server for Open WebUI ("tool server"): search_library runs a
full-text search over every book kiwix-serve has (language by language, as
kiwix-serve requires), read_article returns one result as plain text.
Read-only, and it only ever talks to kiwix-serve.
"""

from __future__ import annotations

import http.client
import importlib
import os
import posixpath
import re
import urllib.parse
import xml.etree.ElementTree as ET
from collections.abc import Callable
from html.parser import HTMLParser
from typing import ClassVar, Protocol, TypeVar, cast

KIWIX = os.environ.get("KIWIX_URL", "http://127.0.0.1:8092/library").rstrip("/")
ORIGIN = "{0.scheme}://{0.netloc}".format(urllib.parse.urlparse(KIWIX))
CONTENT = urllib.parse.urlparse(KIWIX).path + "/content/"
MAX_BYTES = 2 << 20

_F = TypeVar("_F", bound=Callable[..., object])


class _FastApiApp(Protocol):
    def get(
        self, path: str, *, operation_id: str, summary: str
    ) -> Callable[[_F], _F]: ...


class _FastApiMod(Protocol):
    def FastAPI(
        self, *, title: str, version: str, description: str
    ) -> _FastApiApp: ...
    def HTTPException(self, status_code: int, detail: str) -> Exception: ...
    def Query(
        self,
        default: object = ...,
        *,
        ge: int | None = None,
        le: int | None = None,
        description: str = "",
    ) -> object: ...


class _UvicornMod(Protocol):
    def run(
        self, app: _FastApiApp, *, host: str, port: int, log_level: str
    ) -> None: ...


_fastapi = cast(_FastApiMod, importlib.import_module("fastapi"))
_uvicorn = cast(_UvicornMod, importlib.import_module("uvicorn"))
_HTTP_EXC = cast(type[Exception], _fastapi.HTTPException)


def _http_error(status: int, detail: str) -> Exception:
    return _fastapi.HTTPException(status, detail)


app = _fastapi.FastAPI(
    title="Offline library",
    version="1.0.0",
    description=(
        "Search and read the offline library: Wikipedia, medical references, "
        "survival and preparedness guides, repair manuals, textbooks and books. "
        "Look facts up here instead of answering from memory, and cite the "
        "article titles you used."
    ),
)


class _Text(HTMLParser):
    SKIP: ClassVar[frozenset[str]] = frozenset(
        {"script", "style", "noscript", "head", "nav", "footer"}
    )
    BLOCK: ClassVar[frozenset[str]] = frozenset(
        {
            "p", "div", "br", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6",
            "table", "section",
        }
    )

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.skipping = 0

    def handle_starttag(
        self, tag: str, attrs: list[tuple[str, str | None]]
    ) -> None:
        del attrs
        if tag in self.SKIP:
            self.skipping += 1
        elif tag in self.BLOCK:
            self.parts.append("\n")

    def handle_endtag(self, tag: str) -> None:
        if tag in self.SKIP and self.skipping:
            self.skipping -= 1
        elif tag in self.BLOCK:
            self.parts.append("\n")

    def handle_data(self, data: str) -> None:
        if not self.skipping:
            self.parts.append(data)


def plain(html: str) -> str:
    parser = _Text()
    parser.feed(html)
    text = "".join(parser.parts)
    text = re.sub(r"[ \t\r\f\v]+", " ", text)
    return re.sub(r"\n\s*\n+", "\n\n", text).strip()


def get(url: str, *, html_only: bool = False) -> bytes:
    parsed = urllib.parse.urlsplit(url)
    conn_cls = (
        http.client.HTTPSConnection
        if parsed.scheme == "https"
        else http.client.HTTPConnection
    )
    target = parsed.path + (f"?{parsed.query}" if parsed.query else "")
    conn = conn_cls(parsed.hostname or "127.0.0.1", parsed.port, timeout=30)
    try:
        conn.request("GET", target)
        resp = conn.getresponse()
        if 300 <= resp.status < 400:
            raise ValueError(f"redirects are not allowed ({resp.status})")
        if resp.status >= 400:
            raise ValueError(f"HTTP {resp.status}: {resp.reason}")
        if html_only:
            ctype = resp.headers.get_content_type()
            if ctype not in ("text/html", "application/xhtml+xml"):
                raise _http_error(415, f"unsupported article content type: {ctype}")
        data = resp.read(MAX_BYTES + 1)
    finally:
        conn.close()
    if len(data) > MAX_BYTES:
        raise ValueError(f"response exceeded {MAX_BYTES} bytes")
    return data


def _has_control(text: str) -> bool:
    return any(ord(c) < 0x20 or ord(c) == 0x7F for c in text)


def validate_article_path(path: str) -> str:
    parts = urllib.parse.urlsplit(path)
    if _has_control(path) or parts.scheme or parts.netloc or parts.query or parts.fragment:
        raise _http_error(400, "path must be a search_library result")
    decoded = urllib.parse.unquote(parts.path)
    bad_path = (
        _has_control(decoded)
        or ".." in parts.path.split("/")
        or ".." in decoded.split("/")
    )
    outside = (
        not parts.path.startswith(CONTENT)
        or not posixpath.normpath(parts.path).startswith(CONTENT)
        or not posixpath.normpath(decoded).startswith(CONTENT)
    )
    if bad_path or outside:
        raise _http_error(400, "path must be a search_library result")
    return parts.path


# Kiwix finds only articles that contain every word of the query, so words
# like these make a search miss without narrowing it
STOPWORDS = frozenset(
    {
        "a", "an", "and", "are", "as", "at", "be", "by", "can", "could", "do",
        "does", "for", "from", "has", "have", "how", "i", "if", "in", "into",
        "is", "it", "its", "me", "my", "no", "not", "of", "on", "or", "should",
        "so", "that", "the", "their", "there", "this", "to", "was", "what",
        "when", "where", "which", "who", "why", "will", "with", "without",
        "would", "you", "your", "best", "way", "ways", "method", "methods",
        "guide", "tips", "use", "using", "make", "get", "och", "att", "det",
        "som", "en", "ett", "är", "på", "för", "med", "av", "till", "den",
        "har", "inte", "om", "hur", "jag", "kan", "vad",
    }
)
# each Gutenberg book is one document holding a whole book, so it matches
# nearly any query and crowds out the articles
GUTENBERG = "_category:gutenberg"


def keywords(query: str) -> list[str]:
    words = re.findall(r"[\w'-]+", query.lower())
    return [w for w in words if w not in STOPWORDS] or words


def _search_lang(
    pattern: str, limit: int, books: bool, lang: str
) -> tuple[int, list[ET.Element]]:
    params: dict[str, str | int] = {
        "pattern": pattern,
        "format": "xml",
        "pageLength": limit,
        "books.filter.lang": lang,
    }
    if not books:
        params["books.filter.notag"] = GUTENBERG
    root = ET.fromstring(get(f"{KIWIX}/search?{urllib.parse.urlencode(params)}"))
    total_text = root.findtext(
        "channel/{http://a9.com/-/spec/opensearch/1.1/}totalResults"
    )
    total = re.sub(r"\D", "", total_text or "")
    return int(total or 0), list(root.iter("item"))


def search(pattern: str, limit: int, books: bool) -> list[dict[str, str]]:
    """One search per language, since kiwix-serve won't search books of
    different languages together; the language with the most hits (the
    query's own) comes first."""
    try:
        root = ET.fromstring(get(f"{KIWIX}/catalog/v2/languages"))
    except Exception as error:
        raise _http_error(502, f"the library did not answer: {error}") from error
    langs = [
        lang.text
        for lang in root.iter("{http://purl.org/dc/terms/}language")
        if lang.text
    ]
    hits: list[tuple[int, list[ET.Element]]] = []
    errors: list[str] = []
    for lang in langs:
        try:
            hits.append(_search_lang(pattern, limit, books, lang))
        except (OSError, ValueError, ET.ParseError, http.client.HTTPException) as error:
            errors.append(f"{lang}: {error}")
    if not hits:
        raise _http_error(502, "the library did not answer: " + "; ".join(errors))
    return [
        {
            "title": (item.findtext("title") or "").strip(),
            "book": (item.findtext("book/title") or "").strip(),
            "path": (item.findtext("link") or "").strip(),
            "snippet": plain(item.findtext("description") or "")[:400],
        }
        for _, items in sorted(hits, key=lambda hit: -hit[0])
        for item in items
    ]


_QUERY_PARAM = cast(
    str,
    _fastapi.Query(
        ...,
        description="2-4 keywords, not a sentence: an article must contain every word (e.g. 'purify water boiling')",
    ),
)
_LIMIT_PARAM = cast(
    int, _fastapi.Query(5, ge=1, le=10, description="How many results to return")
)
_BOOKS_PARAM = cast(
    bool,
    _fastapi.Query(
        False,
        description="Also search the Project Gutenberg books (literature and old texts)",
    ),
)
_PATH_PARAM = cast(
    str, _fastapi.Query(..., description="The `path` of a search_library result")
)
_MAX_CHARS_PARAM = cast(
    int,
    _fastapi.Query(
        8000, ge=500, le=40000, description="Cut the text after this many characters"
    ),
)


@app.get("/search", operation_id="search_library", summary="Search the offline library")
def search_library(
    query: str = _QUERY_PARAM,
    limit: int = _LIMIT_PARAM,
    books: bool = _BOOKS_PARAM,
) -> dict[str, object]:
    """Full-text search across the offline library."""
    terms = keywords(query)
    if not terms:
        raise _http_error(400, "query must contain at least one search term")
    results: list[dict[str, str]] = []
    seen: set[str] = set()
    searched: list[str] = []
    # a long query matches little: fall back to its first three, then two, keywords
    for words in [terms] + [terms[:n] for n in (3, 2) if len(terms) > n]:
        searched.append(" ".join(words))
        for result in search(searched[-1], limit, books):
            if result["path"] not in seen:
                seen.add(result["path"])
                results.append(result)
        if len(results) >= limit:
            break
    return {"query": query, "searched": searched, "results": results[:limit]}


@app.get(
    "/article",
    operation_id="read_article",
    summary="Read an article from the offline library",
)
def read_article(
    path: str = _PATH_PARAM,
    max_chars: int = _MAX_CHARS_PARAM,
) -> dict[str, object]:
    """The text of one article, without markup."""
    safe_path = validate_article_path(path)
    try:
        text = plain(
            get(ORIGIN + safe_path, html_only=True).decode("utf-8", "replace")
        )
    except _HTTP_EXC:
        raise
    except Exception as error:
        raise _http_error(502, f"the library did not answer: {error}") from error
    return {
        "path": safe_path,
        "text": text[:max_chars],
        "truncated": len(text) > max_chars,
    }


if __name__ == "__main__":
    _uvicorn.run(
        app,
        host=os.environ.get("HOST", "127.0.0.1"),
        port=int(os.environ.get("PORT", "8093")),
        log_level="warning",
    )

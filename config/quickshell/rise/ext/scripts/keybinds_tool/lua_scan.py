"""Lua source scanning, section detection, and key combo parsing."""

from __future__ import annotations

import bisect
import re
from collections.abc import Iterable
from pathlib import Path

from keybinds_tool.models import (
    BANNER,
    CALL_RE,
    IDENT,
    MOD_ALIASES,
    MOD_BITS,
    MOD_ORDER,
    NOTE,
    BindCall,
    Span,
)


def long_bracket(src: str, i: int) -> int | None:
    """Return the level of a Lua long bracket ([[, [==[) opening at i, else None."""
    if i >= len(src) or src[i] != "[":
        return None
    j = i + 1
    while j < len(src) and src[j] == "=":
        j += 1
    return j - i - 1 if j < len(src) and src[j] == "[" else None


def _skip_long_bracket(src: str, start: int, lvl: int) -> int:
    end = src.find("]" + "=" * lvl + "]", start)
    return len(src) if end < 0 else end + lvl + 2


def _skip_comment(src: str, i: int) -> int:
    lvl = long_bracket(src, i + 2)
    if lvl is not None:
        return _skip_long_bracket(src, i + 2, lvl)
    end = src.find("\n", i)
    return len(src) if end < 0 else end


def _skip_string(src: str, i: int) -> int:
    quote, n = src[i], len(src)
    j = i + 1
    while j < n and src[j] != quote and src[j] != "\n":
        j += 2 if src[j] == "\\" else 1
    return j + 1


def _next_non_code(src: str, i: int) -> int | None:
    c = src[i]
    if c == "-" and src.startswith("--", i):
        return _skip_comment(src, i)
    if c in "\"'":
        return _skip_string(src, i)
    if c == "[":
        lvl = long_bracket(src, i)
        if lvl is not None:
            return _skip_long_bracket(src, i, lvl)
    return None


def code_mask(src: str) -> bytearray:
    """Return a mask with 1 for code characters and 0 inside strings/comments."""
    n = len(src)
    mask = bytearray(n)
    i = 0
    while i < n:
        nxt = _next_non_code(src, i)
        if nxt is not None:
            i = nxt
            continue
        mask[i] = 1
        i += 1
    return mask


def split_args(src: str, mask: bytearray, open_i: int, close_i: int) -> list[Span]:
    """Return (start, end) of each top-level comma-separated piece in brackets."""
    spans: list[Span] = []
    depth, start = 0, open_i + 1
    for i in range(open_i, close_i + 1):
        ch = src[i] if mask[i] else ""
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0:
                spans.append((start, i))
        elif ch == "," and depth == 1:
            spans.append((start, i))
            start = i + 1
    return spans


def strip_span(src: str, a: int, b: int) -> Span:
    """Trim leading and trailing whitespace from a slice span."""
    while a < b and src[a].isspace():
        a += 1
    while b > a and src[b - 1].isspace():
        b -= 1
    return a, b


def _find_matching_close(src: str, mask: bytearray, open_i: int) -> int | None:
    depth = 0
    for i in range(open_i, len(src)):
        if not mask[i]:
            continue
        ch = src[i]
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0:
                return i
    return None


class Source:
    """A Lua config file: its text, code mask, and `hl.bind` calls."""

    def __init__(self, name: str, text: str) -> None:
        self.name = name
        self.text = text
        self.mask = code_mask(text)
        self.newlines = [i for i, c in enumerate(text) if c == "\n"]
        self.calls = self._scan_calls()

    def line_of(self, pos: int) -> int:
        """Return 1-based line number for byte/char offset pos."""
        return bisect.bisect_left(self.newlines, pos) + 1

    def line_start(self, pos: int) -> int:
        """Return offset of the start of pos's line."""
        return self.text.rfind("\n", 0, pos) + 1

    def line_end(self, pos: int) -> int:
        """Return offset just past the newline ending pos's line."""
        end = self.text.find("\n", pos)
        return len(self.text) if end < 0 else end + 1

    def _parse_call(self, match: re.Match[str]) -> BindCall | None:
        src, mask = self.text, self.mask
        s = match.start()
        if s > 0 and (src[s - 1] in IDENT or src[s - 1] in ".:"):
            return None
        if not all(mask[k] for k in range(s, match.end())):
            return None
        open_i = match.end() - 1
        close_i = _find_matching_close(src, mask, open_i)
        if close_i is None:
            return None
        args = [strip_span(src, a, b) for a, b in split_args(src, mask, open_i, close_i)]
        if args and args[-1][0] == args[-1][1]:
            args.pop()  # hl.bind() or a trailing comma
        return BindCall(
            start=s,
            close=close_i,
            args=tuple(args),
            line=self.line_of(s),
            end_line=self.line_of(close_i),
            raw=src[s : close_i + 1],
        )

    def _scan_calls(self) -> list[BindCall]:
        calls: list[BindCall] = []
        for m in CALL_RE.finditer(self.text):
            call = self._parse_call(m)
            if call is not None:
                calls.append(call)
        return calls

    def arg_text(self, call: BindCall, i: int) -> str | None:
        """Return raw source text of argument i, or None if absent."""
        if i >= len(call.args):
            return None
        a, b = call.args[i]
        return self.text[a:b]

    def string_locals(self) -> dict[str, str]:
        """Return top-level `local name = "literal"` assignments."""
        found: dict[str, str] = {}
        for m in re.finditer(r'^local\s+([A-Za-z_]\w*)\s*=\s*"([^"\\\n]*)"', self.text, re.M):
            if self.mask[m.start()]:
                found.setdefault(m.group(1), m.group(2))
        return found

    def main_mod_var(self) -> str | None:
        """Return the local variable name holding SUPER, if any."""
        found = next((k for k, v in self.string_locals().items() if v.upper() == "SUPER"), None)
        if found:
            return found
        # rise: `local mod = util.mod` (lib/util.lua's M.mod = "SUPER").
        m = re.search(r"^local\s+([A-Za-z_]\w*)\s*=\s*util\.mod\b", self.text, re.M)
        return m.group(1) if m and self.mask[m.start()] else None


def is_banner(block: list[str]) -> bool:
    """Return True if every line in a comment block is a section banner."""
    return all(BANNER.match(line) for line in block)


def comment_title(lines: list[str], local_strings: dict[str, str]) -> str:
    """Derive a section title from the first line of its heading comment."""
    text = re.sub(r"^\s*-+\s*", "", lines[0]).strip()
    text = re.split(r"(?<=[a-z)\]])\.\s", text)[0].rstrip(".:").strip()
    if len(text) > 32 and " (" in text:
        text = text[: text.index(" (")]
    for name, value in local_strings.items():
        if value.upper() in MOD_BITS:  # mainMod -> SUPER
            text = re.sub(rf"\b{re.escape(name)}\b", value, text)
    return text


def file_default_title(name: str) -> str:
    """Return default section title for a Lua config file."""
    stem = Path(name).stem
    return "General" if stem == "hyprland" else stem[:1].upper() + stem[1:]


def _read_comment_block(lines: list[str], i: int) -> tuple[list[str], int, int]:
    j = i
    while j < len(lines) and lines[j].strip().startswith("--"):
        j += 1
    k = j
    while k < len(lines) and lines[k].strip() and not lines[k].strip().startswith("--"):
        k += 1
    return lines[i:j], j, k


def _next_section_title(
    block: list[str],
    has_calls: bool,
    local_strings: dict[str, str],
    current: str | None,
) -> str | None:
    if is_banner(block):
        return None
    if not NOTE.match(block[0]) and has_calls:
        return comment_title(block, local_strings)
    return current


def assign_sections(source: Source) -> list[str]:
    """Assign each call a section title from the comment block above its group."""
    lines = source.text.split("\n")
    starts: dict[int, list[int]] = {}
    for idx, call in enumerate(source.calls):
        starts.setdefault(call.line, []).append(idx)
    local_strings = source.string_locals()
    default = file_default_title(source.name)
    titles = [default] * len(source.calls)
    current: str | None = None
    i = 0
    while i < len(lines):
        if lines[i].strip().startswith("--"):
            block, j, k = _read_comment_block(lines, i)
            has_calls = any(n + 1 in starts for n in range(j, k))
            current = _next_section_title(block, has_calls, local_strings, current)
            i = j
            continue
        for idx in starts.get(i + 1, []):
            titles[idx] = current or default
        i += 1
    return titles


def mod_sort(mods: Iterable[str]) -> list[str]:
    """Deduplicate and sort modifier names in canonical display order."""
    return sorted(dict.fromkeys(mods), key=lambda m: MOD_ORDER.index(m) if m in MOD_ORDER else 99)


def parse_keys(keys: str) -> tuple[list[str], str, int]:
    """Parse a key combo string into (mods, key, modmask)."""
    tokens = [t for t in re.split(r"[\s+]+", keys.strip()) if t]
    if not tokens:
        return [], "", 0
    mods = mod_sort(MOD_ALIASES.get(t.upper(), t.upper()) for t in tokens[:-1])
    return mods, tokens[-1], sum(MOD_BITS.get(m, 0) for m in mods)


def combo_text(mods: Iterable[str], key: str) -> str:
    """Format modifiers and key into a canonical combo string."""
    return " + ".join([*mods, key])

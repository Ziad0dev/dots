"""Lua expression builders, targeted call edits, and dispatcher validation."""

from __future__ import annotations

import itertools
import re
import tempfile
from pathlib import Path

from keybinds_tool.lua_scan import (
    Source,
    code_mask,
    combo_text,
    is_banner,
    mod_sort,
    split_args,
    strip_span,
)
from keybinds_tool.models import (
    CALL_RE,
    FLAGS,
    KEY_NAME,
    MOD_ALIASES,
    MOD_BITS,
    NOTE,
    BindCall,
    EditPiece,
    JsonObj,
    as_dict,
    as_list,
    as_str,
)
from keybinds_tool.probe import run_probe


def lua_string(s: str) -> str:
    """Format a Lua string literal, using long brackets when needed."""
    if not re.search(r'["\\\n\r]', s):
        return '"' + s + '"'
    eq = ""
    while (s + "]" + eq + "]").find("]" + eq + "]") != len(s):
        eq += "="
    return "[" + eq + "[" + ("\n" if s.startswith("\n") else "") + s + "]" + eq + "]"


def keys_expr(mods: list[str], key: str, main_mod_var: str | None) -> str:
    """Build a Lua expression for a key combination."""
    order = mod_sort(mods)
    if main_mod_var and order and order[0] == "SUPER":
        return f'{main_mod_var} .. " + {combo_text(order[1:], key)}"'
    return '"' + combo_text(order, key) + '"'


def parse_table(text: str) -> list[tuple[str | None, str]] | None:
    """Parse a Lua table constructor into (key, raw value) entries, or None."""
    t = text.strip()
    if not (t.startswith("{") and t.endswith("}")):
        return None
    mask = code_mask(t)
    entries: list[tuple[str | None, str]] = []
    for a, b in split_args(t, mask, 0, len(t) - 1):
        a, b = strip_span(t, a, b)
        if a == b:
            continue
        m = re.match(r'^(?:([A-Za-z_]\w*)|\[\s*"([A-Za-z_]\w*)"\s*\])\s*=\s*(.*)$', t[a:b], re.S)
        entries.append((m.group(1) or m.group(2), m.group(3).strip()) if m else (None, t[a:b]))
    return entries


def _update_existing_entry(
    key: str | None,
    raw: str,
    flags: JsonObj | None,
    description: str | None,
    seen: set[str],
) -> tuple[str | None, str] | None:
    if key in ("description", "desc"):
        seen.add("description")
        if description is None:
            return key, raw
        return (key, lua_string(description)) if description else None
    if key in FLAGS and flags is not None:
        seen.add(key)
        return (key, "true") if flags.get(key) else None
    return key, raw


def _append_new_entries(
    result: list[tuple[str | None, str]],
    seen: set[str],
    flags: JsonObj | None,
    description: str | None,
) -> None:
    if flags:
        for key in FLAGS:
            if flags.get(key) and key not in seen:
                result.append((key, "true"))
    if description and "description" not in seen:
        result.append(("description", lua_string(description)))


def opts_expr(original: str | None, flags: JsonObj | None, description: str | None) -> str | None:
    """Build updated Lua options-table text, or None when empty."""
    entries = parse_table(original) if original else []
    if entries is None:
        if flags is None and description is None:
            return original
        raise ValueError("this bind's options come from an expression; change them in the file")
    result: list[tuple[str | None, str]] = []
    seen: set[str] = set()
    for key, raw in entries:
        updated = _update_existing_entry(key, raw, flags, description, seen)
        if updated is not None:
            result.append(updated)
    _append_new_entries(result, seen, flags, description)
    if not result:
        return None
    return "{ " + ", ".join(raw if key is None else f"{key} = {raw}" for key, raw in result) + " }"


def find_call(src: Source, line: int | None, raw: str) -> BindCall:
    """Find the call matching `raw` at `line`, or uniquely anywhere in `src`."""
    for c in src.calls:
        if c.line == line and c.raw == raw:
            return c
    same = [c for c in src.calls if c.raw == raw]
    if len(same) == 1:
        return same[0]
    raise ValueError(f"{src.name} changed since it was read; reopen the keybinds panel")


def check_combo(op: JsonObj) -> tuple[list[str], str]:
    """Validate and normalize modifier list and key name from an edit op."""
    mods = [MOD_ALIASES.get(str(m).upper(), str(m).upper()) for m in as_list(op.get("mods"))]
    key = as_str(op.get("key")).strip()
    if not key or not KEY_NAME.match(key):
        raise ValueError(f"“{key}” isn't a key name")
    bad = [m for m in mods if m not in MOD_BITS]
    if bad:
        raise ValueError(f"unknown modifier {bad[0]}")
    return mods, key


def aligned_gap(src: Source, call: BindCall) -> int | None:
    """Return column offset of dispatcher arg if space-aligned, else None."""
    a = call.args
    if len(a) < 2:
        return None
    gap_start = src.text.index(",", a[0][1]) + 1
    gap = src.text[gap_start : a[1][0]]
    return a[1][0] - call.start if "\n" not in gap and len(gap) > 1 else None


def _keys_edit_pieces(src: Source, call: BindCall, op: JsonObj) -> list[EditPiece]:
    keys_span, dsp_span = call.args[0], call.args[1]
    mods, key = check_combo(op)
    var = src.main_mod_var()
    if not (var and re.search(rf"\b{re.escape(var)}\b", src.text[keys_span[0] : keys_span[1]])):
        var = None
    new = keys_expr(mods, key, var)
    pieces: list[EditPiece] = []
    col = aligned_gap(src, call)
    if col is not None:
        gap_start = src.text.index(",", keys_span[1]) + 1
        head = keys_span[0] - call.start + len(new) + 1
        pieces.append((gap_start, dsp_span[0], " " * max(1, col - head)))
    pieces.append((keys_span[0], keys_span[1], new))
    return pieces


def _opts_edit_piece(src: Source, call: BindCall, op: JsonObj) -> EditPiece | None:
    dsp_span = call.args[1]
    opts_span = call.args[2] if len(call.args) > 2 else None
    old = src.text[opts_span[0] : opts_span[1]] if opts_span else None
    raw_flags = op.get("flags")
    flags = as_dict(raw_flags) if isinstance(raw_flags, dict) else None
    raw_desc = op.get("description")
    desc = raw_desc if isinstance(raw_desc, str) else None
    new = opts_expr(old, flags, desc)
    if opts_span and new:
        return (opts_span[0], opts_span[1], new)
    if opts_span:
        return (dsp_span[1], opts_span[1], "")  # the comma goes too
    if new:
        return (dsp_span[1], dsp_span[1], ", " + new)
    return None


def edit_pieces(src: Source, call: BindCall, op: JsonObj) -> list[EditPiece]:
    """Compute minimal in-place text edits for a changed `hl.bind` call."""
    pieces: list[EditPiece] = []
    if op.get("keysChanged"):
        pieces.extend(_keys_edit_pieces(src, call, op))
    dsp = op.get("dispatcher")
    if isinstance(dsp, str):
        dsp_span = call.args[1]
        pieces.append((dsp_span[0], dsp_span[1], dsp.strip()))
    if op.get("flags") is not None or op.get("description") is not None:
        piece = _opts_edit_piece(src, call, op)
        if piece is not None:
            pieces.append(piece)
    return pieces


def new_call_text(src: Source, anchor: BindCall | None, op: JsonObj) -> str:
    """Build a new `hl.bind(...)` call matching anchor alignment."""
    mods, key = check_combo(op)
    head = f"hl.bind({keys_expr(mods, key, src.main_mod_var())},"
    col = aligned_gap(src, anchor) if anchor else None
    head = head.ljust(col) if col and col > len(head) else head + " "
    flags = as_dict(op.get("flags"))
    desc = as_str(op.get("description")) or None
    opts = opts_expr(None, flags, desc)
    return head + as_str(op.get("dispatcher")).strip() + (", " + opts if opts else "") + ")"


def delete_pieces(src: Source, call: BindCall) -> list[EditPiece]:
    """Compute text span to remove for a deleted `hl.bind` call."""
    text = src.text
    ls, le = src.line_start(call.start), src.line_end(call.close)
    after = text[call.close + 1 : le].split("--", 1)[0].strip().lstrip(";").strip()
    if text[ls : call.start].strip() or after:
        end = call.close + 1
        return [(call.start, end + 1 if text[end : end + 1] == ";" else end, "")]
    lines = text.split("\n")
    first, last = call.line - 1, call.end_line - 1
    j = first - 1
    while j >= 0 and lines[j].strip().startswith("--"):
        j -= 1
    block = lines[j + 1 : first]
    k = last + 1
    while k < len(lines) and lines[k].strip().startswith("--"):
        k += 1
    group_goes_on = k < len(lines) and bool(CALL_RE.search(lines[k].split("--", 1)[0]))
    a, b = ls, le
    if block and (NOTE.match(block[0]) or (not is_banner(block) and not group_goes_on)):
        a = sum(len(x) + 1 for x in lines[: j + 1])
    if (a == 0 or text[:a].endswith("\n\n")) and text[b : b + 1] == "\n":
        b += 1
    return [(a, b, "")]


def apply_pieces(text: str, pieces: list[EditPiece]) -> str:
    """Apply non-overlapping (start, end, replacement) edits to text."""
    ordered = sorted(pieces, key=lambda p: (p[0], p[1]))
    for (_a1, b1, _), (a2, _, _) in itertools.pairwise(ordered):
        if b1 > a2:
            raise ValueError("two changes touch the same bind")
    for a, b, new in reversed(ordered):
        text = text[:a] + new + text[b:]
    return text


def _format_probe_error(probe: JsonObj) -> str:
    msg = str(probe.get("error") or "it failed to build").strip().split("\n")[0]
    msg = re.sub(r"^.*?hyprland\.lua:\d+:\s*", "", msg)
    missing = re.search(r"hl\.dsp\.([\w.]+) is not a dispatcher", msg)
    if missing:
        return f"there's no dispatcher called “{missing.group(1)}”"
    return msg or "it failed to build"


def validate_dispatcher(expr: str, locals_: dict[str, str]) -> str | None:
    """Validate a dispatcher expression in the sandboxed Lua probe."""
    prelude = "".join(f"local {k} = {lua_string(v)}\n" for k, v in locals_.items())
    snippet = prelude + "hl.bind('SUPER + A', (\n" + expr + "\n))\n"
    with tempfile.TemporaryDirectory(prefix="qs-keybinds-val-") as tmp:
        (Path(tmp) / "hyprland.lua").write_text(snippet, encoding="utf-8")
        probe = run_probe(tmp)
    if not probe.get("ok"):
        return _format_probe_error(probe)
    binds = as_list(probe.get("binds"))
    if not binds:
        return "it failed to build"
    path = as_str(as_dict(as_dict(binds[0]).get("dsp")).get("path"))
    if not path or (path.startswith("<") and path != "<function>"):
        return "it doesn't take those arguments"
    return None

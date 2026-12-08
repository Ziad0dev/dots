#!/usr/bin/env python3
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "config/quickshell/rise"

GLOBALS = {
    "Qt", "Math", "JSON", "Object", "Number", "String", "Date", "Array", "Boolean",
    "RegExp", "console", "parent", "this", "undefined", "null", "true", "false",
    "arguments", "window", "screen", "globalThis", "Promise", "Map", "Set", "Error",
    "parseInt", "parseFloat", "isNaN", "encodeURIComponent", "decodeURIComponent",
    "modelData", "model", "index", "data", "text", "color", "font", "anchors",
    "width", "height", "x", "y", "z", "opacity", "visible", "enabled", "children",
    "implicitWidth", "implicitHeight", "contentItem", "background", "item", "source",
    "sourceItem", "target", "mouse", "wheel", "event", "drag", "containsMouse",
    "border", "easing", "layer", "sourceSize", "priority", "gradient", "shadow",
    "activeFocus", "padding", "insets", "margins", "textFormat", "cursorShape",
    "return", "typeof", "case", "in", "of", "new", "delete", "void", "do", "else",
    "centroid", "activeTranslation",
}

DECL_ID = re.compile(r"\bid\s*:\s*([A-Za-z_]\w*)\s*(?=$|[;}])", re.M)
IMPORT_AS = re.compile(r"^[ \t]*import\s+\S+(?:[ \t]+[\d.]+)?[ \t]+as[ \t]+(\w+)", re.M)
IMPORT_LINE = re.compile(r"^[ \t]*import\b[^\n]*", re.M)
DECL_PROP = re.compile(
    r"\b(?:required\s+|readonly\s+|default\s+)*property\s+(?:alias\s+)?[\w.<>]+\s+(\w+)"
)
DECL_SIGNAL = re.compile(r"\bsignal\s+(\w+)")
DECL_FUNC = re.compile(r"\bfunction\s+(\w+)\s*\(([^)]*)\)")
DECL_VAR = re.compile(r"\b(?:var|let|const)\s+([^;\n]+)")
DECL_FOR = re.compile(r"\bfor\s*\(\s*(?:var|let|const)?\s*(\w+)\s+in\s")
ARROW = re.compile(r"(?:\(([^()]*)\)|(\w+))\s*=>")
FUNC_EXPR = re.compile(r"\bfunction\s*\(([^)]*)\)")
CATCH = re.compile(r"\bcatch\s*\(\s*(\w+)")
REF = re.compile(r"(?<![\w.$])([a-z_]\w*)((?:\s*\.\s*[A-Za-z_]\w*)+)")
ROOT_TYPE = re.compile(r"^\s*([A-Z]\w*)\s*\{", re.M)

REGEX_PREV = set("([{,;:=!&|?+-*%~^<>") | {
    "return", "typeof", "case", "in", "of", "new", "delete", "void", "do", "else",
}


def _regex_allowed(out: list[str]) -> bool:
    i = len(out) - 1
    while i >= 0 and out[i].isspace():
        i -= 1
    if i < 0 or out[i] in REGEX_PREV:
        return True
    j = i
    while j >= 0 and (out[j].isalnum() or out[j] == "_"):
        j -= 1
    return "".join(out[j + 1 : i + 1]) in REGEX_PREV


def _skip_line_comment(src: str, i: int, out: list[str]) -> int:
    n = len(src)
    while i < n and src[i] != "\n":
        out.append(" ")
        i += 1
    return i


def _skip_block_comment(src: str, i: int, out: list[str]) -> int:
    n = len(src)
    out.append("  ")
    i += 2
    while i < n and not (src[i] == "*" and i + 1 < n and src[i + 1] == "/"):
        out.append("\n" if src[i] == "\n" else " ")
        i += 1
    out.append("  ")
    return i + 2


def _skip_regex(src: str, i: int, out: list[str]) -> int:
    n = len(src)
    out.append(" ")
    i += 1
    klass = False
    while i < n and src[i] != "\n":
        if src[i] == "\\":
            out.append(" \n" if i + 1 < n and src[i + 1] == "\n" else "  ")
            i += 2
            continue
        if src[i] in "[]":
            klass = src[i] == "["
        elif src[i] == "/" and not klass:
            i += 1
            while i < n and src[i] in "dgimsuvy":
                out.append(" ")
                i += 1
            break
        out.append(" ")
        i += 1
    out.append(" ")
    return i


def _skip_string(src: str, i: int, out: list[str]) -> int:
    n = len(src)
    quote = src[i]
    out.append(" ")
    i += 1
    while i < n:
        if src[i] == "\\":
            out.append(" \n" if i + 1 < n and src[i + 1] == "\n" else "  ")
            i += 2
            continue
        if quote == "`" and src[i : i + 2] == "${":
            out.append("  ")
            i = _strip_segment(src, i + 2, out, stop_brace=True)
            continue
        if src[i] == quote:
            i += 1
            break
        if src[i] == "\n" and quote != "`":
            break
        out.append("\n" if src[i] == "\n" else " ")
        i += 1
    out.append(" ")
    return i


def _strip_token(src: str, i: int, out: list[str]) -> int:
    c = src[i]
    nxt = i + 1
    if src[i : i + 2] == "//":
        nxt = _skip_line_comment(src, i, out)
    elif src[i : i + 2] == "/*":
        nxt = _skip_block_comment(src, i, out)
    elif c == "/" and _regex_allowed(out):
        nxt = _skip_regex(src, i, out)
    elif c in "\"'`":
        nxt = _skip_string(src, i, out)
    else:
        out.append(c)
    return nxt


def _strip_segment(src: str, i: int, out: list[str], *, stop_brace: bool = False) -> int:
    n = len(src)
    brace_depth = 0
    while i < n:
        c = src[i]
        if stop_brace and c == "{":
            brace_depth += 1
        elif stop_brace and c == "}":
            if brace_depth == 0:
                out.append(" ")
                return i + 1
            brace_depth -= 1
        i = _strip_token(src, i, out)
    return i


def strip_noise(src: str) -> str:
    out: list[str] = []
    _strip_segment(src, 0, out, stop_brace=False)
    return "".join(out)


def params(text: str) -> set[str]:
    out: set[str] = set()
    for raw in text.split(","):
        p = raw.strip().split(":")[0].split("=")[0].strip()
        if re.fullmatch(r"\w+", p):
            out.add(p)
    return out


def _split_top_commas(chunk: str) -> list[str]:
    depth = 0
    cur = ""
    parts: list[str] = []
    for ch in chunk:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += ch
    parts.append(cur)
    return parts


def _var_names(src: str) -> set[str]:
    found: set[str] = set()
    for chunk in DECL_VAR.findall(src):
        for part in _split_top_commas(chunk):
            m = re.match(r"\s*(\w+)", part)
            if m:
                found.add(m.group(1))
    return found


def declared(src: str) -> set[str]:
    names = set(GLOBALS) | set(DECL_ID.findall(src)) | set(DECL_PROP.findall(src)) | set(DECL_SIGNAL.findall(src)) | set(DECL_FOR.findall(src)) | set(CATCH.findall(src)) | _var_names(src)
    for m in DECL_FUNC.finditer(src):
        names.add(m.group(1))
        names |= params(m.group(2))
    for m in FUNC_EXPR.finditer(src):
        names |= params(m.group(1))
    for m in ARROW.finditer(src):
        names |= params(m.group(1) or m.group(2) or "")
    return names


def component_index() -> dict[str, Path]:
    return {p.stem: p for p in list(ROOT.rglob("*.qml")) + list(ROOT.rglob("*.js"))}


def inherited(path: Path, index: dict[str, Path], seen: set[Path] | None = None) -> set[str]:
    seen = seen if seen is not None else set()
    if path in seen or path.suffix != ".qml":
        return set()
    seen.add(path)
    src = strip_noise(path.read_text(errors="replace"))
    names = set(DECL_PROP.findall(src)) | set(DECL_SIGNAL.findall(src))
    m = ROOT_TYPE.search(src)
    if m and m.group(1) in index:
        names |= inherited(index[m.group(1)], index, seen)
    return names


NEEDS_IMPORT = {
    "Quickshell.Io": ["Process", "StdioCollector", "SplitParser", "FileView", "JsonAdapter", "Socket", "SocketServer", "IpcHandler"],
    "Quickshell.Widgets": ["IconImage", "ClippingRectangle", "ClippingWrapperRectangle", "WrapperItem", "WrapperRectangle", "WrapperMouseArea"],
    "Quickshell.Wayland": ["WlrLayershell", "ScreencopyView", "WlSessionLock", "WlSessionLockSurface"],
    "Quickshell.Services.UPower": ["UPower", "UPowerDeviceType", "UPowerDeviceState", "PowerProfiles", "PowerProfile"],
    "Quickshell.Services.Mpris": ["Mpris", "MprisPlaybackState"],
    "Quickshell.Services.Pipewire": ["Pipewire", "PwObjectTracker", "PwNodeLinkTracker"],
    "Quickshell.Hyprland": ["HyprlandFocusGrab", "GlobalShortcut"],
    "QtQuick.Layouts": ["RowLayout", "ColumnLayout", "GridLayout", "StackLayout"],
    "QtCore": ["Settings", "StandardPaths"],
}
TYPE_USE = {
    t: re.compile(r"(?:^\s*|:\s*)" + t + r"\s*\{|(?<![.\w])" + t + r"\.[a-z]", re.M)
    for types in NEEDS_IMPORT.values()
    for t in types
}


def missing_imports(raw: str) -> list[str]:
    imported = set(re.findall(r"^\s*import\s+([\w.]+)", raw, re.M))
    stripped = strip_noise(raw)
    found: list[str] = []
    for module, types in NEEDS_IMPORT.items():
        if module in imported:
            continue
        for t in types:
            if TYPE_USE[t].search(stripped):
                found.append(f"uses {t} without `import {module}`")
    return found


def _unresolved_refs(src: str, raw_lines: list[str], names: set[str]) -> list[str]:
    problems: list[str] = []
    seen: set[str] = set()
    for m in REF.finditer(src):
        name = m.group(1)
        if "qml-check: ignore" in raw_lines[src.count("\n", 0, m.start())]:
            continue
        if re.match(r"\s*:(?!=)", src[m.end() :]) or name in names or name in seen:
            continue
        seen.add(name)
        line = src[: m.start()].count("\n") + 1
        problems.append(
            f"line {line}: '{name}.' is not an id, property or local in this file"
        )
    return problems


def check_file(path: Path, index: dict[str, Path]) -> list[str]:
    raw = path.read_text(errors="replace")
    raw_lines = raw.split("\n")
    src = strip_noise(raw)
    aliases = set(IMPORT_AS.findall(src))
    src = IMPORT_LINE.sub(lambda m: " " * len(m.group(0)), src)
    names = declared(src) | set(index) | aliases
    m = ROOT_TYPE.search(src)
    if m and m.group(1) in index and index[m.group(1)] != path:
        names |= inherited(index[m.group(1)], index)
    problems = missing_imports(raw)
    ids = DECL_ID.findall(src)
    for i in set(ids):
        if ids.count(i) > 1:
            problems.append(f"duplicate id '{i}' declared {ids.count(i)}x")
    problems.extend(_unresolved_refs(src, raw_lines, names))
    return problems


def _run_qmllint() -> int:
    qmllint = os.environ.get("QMLLINT") or shutil.which("qmllint")
    if not qmllint:
        print("qml-check: qmllint not found (set QMLLINT); syntax not checked", file=sys.stderr)
        return 0
    files = sorted(str(p) for p in ROOT.parent.rglob("*.qml"))
    res = subprocess.run([qmllint, *files], capture_output=True, text=True, check=False)
    fail = 0
    for line in (res.stdout + res.stderr).splitlines():
        if "[syntax]" in line:
            print("qml-check: " + line.replace(str(ROOT.parent.parent.parent) + "/", ""))
            fail = 1
    return fail


def main() -> int:
    if not ROOT.is_dir():
        print(f"qml-check: {ROOT} not found", file=sys.stderr)
        return 1
    index = component_index()
    fail = 0
    for path in sorted(ROOT.rglob("*.qml")):
        for p in check_file(path, index):
            print(f"qml-check: {path.relative_to(ROOT.parent.parent.parent)}: {p}")
            fail = 1
    fail |= _run_qmllint()
    if not fail:
        print("qml-check: ok")
    return fail


if __name__ == "__main__":
    sys.exit(main())

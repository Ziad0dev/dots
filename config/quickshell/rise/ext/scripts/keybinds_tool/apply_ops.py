"""Apply, validate, backup, restore, and CLI entry point for keybinds_tool."""

from __future__ import annotations

import contextlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from keybinds_tool.lua_edit import (
    apply_pieces,
    delete_pieces,
    edit_pieces,
    find_call,
    new_call_text,
    validate_dispatcher,
)
from keybinds_tool.lua_scan import Source, mod_sort
from keybinds_tool.models import (
    BACKUP_DIR,
    HYPR_DIR,
    KEEP_BACKUPS,
    KIND_ORDER,
    MOD_ALIASES,
    JsonObj,
    JsonValue,
    as_dict,
    as_int,
    as_list,
    as_str,
    out,
    parse_json_value,
    sha256,
)
from keybinds_tool.probe import collect, config_files, list_binds, load_sources


def backup(name: str, text: str) -> str:
    """Save a timestamped backup copy and prune old backups."""
    BACKUP_DIR.mkdir(parents=True, exist_ok=True)
    now = time.time()
    flat = name.replace("/", "__")  # rise: files in sub-folders
    stamp = time.strftime("%Y%m%d-%H%M%S", time.localtime(now))
    path = BACKUP_DIR / f"{flat}.{stamp}-{int(now * 1000) % 1000:03d}.bak"
    path.write_text(text, encoding="utf-8")
    for old in sorted(BACKUP_DIR.glob(f"{flat}.*.bak"))[:-KEEP_BACKUPS]:
        with contextlib.suppress(OSError):
            old.unlink()
    return str(path)


def write_in_place(path: Path, text: str) -> None:
    """Overwrite a file in place so Hyprland's IN_MODIFY watch sees it atomically."""
    data = text.encode("utf-8")
    fd = os.open(path, os.O_WRONLY)
    try:
        pad = b"\n" * max(0, os.fstat(fd).st_size - len(data))
        buf = data + pad
        done = 0
        while done < len(buf):
            done += os.pwrite(fd, buf[done:], done)
        if pad:
            os.ftruncate(fd, len(data))
        os.fsync(fd)
    finally:
        os.close(fd)


def op_line(op: JsonObj) -> float:
    """Return ordering key for bottom-up op application."""
    if op.get("op") == "add":
        raw_anchor = op.get("anchorLine")
        anchor = float(raw_anchor) if isinstance(raw_anchor, int | float) else 1e9
        return anchor + 0.5
    return float(as_int(op.get("line")))


def _apply_add(src: Source, op: JsonObj) -> tuple[str, int]:
    if op.get("dispatcher") is None:
        raise ValueError("the action is empty")
    anchor_raw = as_str(op.get("anchorRaw"))
    anchor = (
        find_call(src, as_int(op.get("anchorLine")) or None, anchor_raw)
        if anchor_raw
        else src.calls[-1]
        if src.calls
        else None
    )
    text = new_call_text(src, anchor, op)
    if anchor:
        pos = src.line_end(anchor.close)
        m = re.match(r"[ \t]*", src.text[src.line_start(anchor.start) :])
        indent = m.group(0) if m else ""
    else:
        pos, indent = len(src.text), ""
    lead = "" if pos == 0 or src.text[pos - 1] == "\n" else "\n"
    new = src.text[:pos] + lead + indent + text + "\n" + src.text[pos:]
    return new, new.count("\n", 0, pos + len(lead)) + 1


def _validate_op_dispatcher(src: Source, op: JsonObj) -> None:
    dsp = op.get("dispatcher")
    if dsp is None:
        return
    dsp_str = as_str(dsp)
    if not dsp_str.strip():
        raise ValueError("the action is empty")
    err = validate_dispatcher(dsp_str, src.string_locals())
    if err:
        raise ValueError(f"Hyprland can't build that action: {err}")


def apply_op(src: Source, op: JsonObj) -> tuple[str, int | None]:
    """Apply a single add/edit/delete operation and return (new text, line)."""
    _validate_op_dispatcher(src, op)
    kind = as_str(op.get("op"))
    if kind == "delete":
        call = find_call(src, as_int(op.get("line")) or None, as_str(op.get("raw")))
        return apply_pieces(src.text, delete_pieces(src, call)), None
    if kind == "edit":
        call = find_call(src, as_int(op.get("line")) or None, as_str(op.get("raw")))
        if len(call.args) < 2:
            raise ValueError("that bind isn't written as hl.bind(keys, action[, options])")
        return apply_pieces(src.text, edit_pieces(src, call, op)), call.line
    if kind == "add":
        return _apply_add(src, op)
    raise ValueError(f"unknown change “{kind}”")


def _check_luac(tmp: Path, name: str) -> str | None:
    try:
        check = subprocess.run(
            ["luac", "-p", "-o", os.devnull, str(tmp / name)],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return f"checking {name} timed out"
    if check.returncode != 0:
        msg = check.stderr.strip().replace(str(tmp) + "/", "").replace("luac: ", "")
        return f"that would break {name}: {msg}"
    return None


def _verify_readback(
    ops: list[JsonObj], lines: dict[int, tuple[str, int]], after: list[JsonObj]
) -> str | None:
    for n, (name, line) in lines.items():
        op = ops[n]
        if op.get("op") != "add" and not op.get("keysChanged"):
            continue
        want_mods = mod_sort(
            MOD_ALIASES.get(str(m).upper(), str(m).upper()) for m in as_list(op.get("mods"))
        )
        want_key = str(op.get("key")).lower()
        matched = any(
            b.get("file") == name
            and b.get("line") == line
            and b.get("mods") == want_mods
            and as_str(b.get("key")).lower() == want_key
            for b in after
        )
        if not matched:
            return "the new bind didn't read back as written; nothing was saved"
    return None


def _validate_in_scratch(
    texts: dict[str, str], ops: list[JsonObj], lines: dict[int, tuple[str, int]]
) -> str | None:
    with tempfile.TemporaryDirectory(prefix="qs-keybinds-") as tmp_str:
        tmp = Path(tmp_str)
        for rel in config_files(HYPR_DIR):
            (tmp / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(HYPR_DIR / rel, tmp / rel)
        for name, text in texts.items():
            (tmp / name).write_text(text, encoding="utf-8")
            if err := _check_luac(tmp, name):
                return err
        probe, _, after = collect(tmp)
        if not probe.get("ok"):
            msg = str(probe.get("error", "")).replace(str(tmp) + "/", "").strip().split("\n")[0]
            return f"the config wouldn't load: {msg}"
        return _verify_readback(ops, lines, after)


def _shift_lines(lines: dict[int, tuple[str, int]], name: str, delta: int) -> None:
    for m, (f, ln) in lines.items():
        if f == name:
            lines[m] = (f, ln + delta)


def _compute_edits(
    ops: list[JsonObj], originals: dict[str, str]
) -> tuple[dict[str, str], dict[int, tuple[str, int]]] | JsonObj:
    texts = dict(originals)
    lines: dict[int, tuple[str, int]] = {}
    order = sorted(
        range(len(ops)),
        key=lambda i: (-op_line(ops[i]), KIND_ORDER.get(as_str(ops[i].get("op")), 9)),
    )
    for n in order:
        op = ops[n]
        name = as_str(op.get("file"))
        if name not in texts:
            return {"ok": False, "error": f"{name} isn't in {HYPR_DIR}", "op": n}
        try:
            old = texts[name]
            new, line = apply_op(Source(name, old), op)
        except ValueError as err:
            return {"ok": False, "error": str(err), "op": n}
        _shift_lines(lines, name, new.count("\n") - old.count("\n"))
        if line is not None:
            lines[n] = (name, line)
        texts[name] = new
    return {name: text for name, text in texts.items() if text != originals[name]}, lines


def _commit_changes(
    texts: dict[str, str], originals: dict[str, str], lines: dict[int, tuple[str, int]]
) -> JsonObj:
    for name in texts:
        if (HYPR_DIR / name).read_text(encoding="utf-8") != originals[name]:
            return {"ok": False, "error": f"{name} changed while saving; nothing was written"}
    changes: list[JsonValue] = []
    for name, text in texts.items():
        saved = backup(name, originals[name])
        write_in_place(HYPR_DIR / name, text)
        changes.append({"file": name, "backup": saved, "hash": sha256(text)})
    lines_out: JsonObj = {str(n): ln for n, (_, ln) in lines.items()}
    return {"ok": True, "changes": changes, "lines": lines_out}


def apply(payload: JsonObj) -> JsonObj:
    """Validate and apply a batch of bind operations atomically."""
    ops = [as_dict(item) for item in as_list(payload.get("ops"))]
    if not ops:
        return {"ok": False, "error": "nothing to change"}
    originals = {name: src.text for name, src in load_sources(HYPR_DIR).items()}
    computed = _compute_edits(ops, originals)
    if isinstance(computed, dict):
        return computed
    texts, lines = computed
    err = "that changes nothing" if not texts else _validate_in_scratch(texts, ops, lines)
    if err:
        return {"ok": False, "error": err}
    return _commit_changes(texts, originals, lines)


def restore(payload: JsonObj) -> JsonObj:
    """Restore backed-up config files if their hashes still match."""
    todo: list[tuple[str, Path, str, str]] = []
    known = set(config_files(HYPR_DIR))
    for item in as_list(payload.get("restores")):
        r = as_dict(item)
        name = as_str(r.get("file"))
        path = HYPR_DIR / name
        bak = Path(as_str(r.get("backup")))
        invalid_bak = (
            not path.is_file()
            or name not in known
            or not bak.is_file()
            or bak.resolve().parent != BACKUP_DIR.resolve()
        )
        if invalid_bak:
            return {"ok": False, "error": f"no backup to restore {name} from"}
        current = path.read_text(encoding="utf-8")
        if r.get("hash") and sha256(current) != r["hash"]:
            return {"ok": False, "error": f"{name} has been changed since; not undoing over that"}
        todo.append((name, path, current, bak.read_text(encoding="utf-8")))
    changes: list[JsonValue] = []
    for name, path, current, text in todo:
        saved = backup(name, current)
        write_in_place(path, text)
        changes.append({"file": name, "backup": saved, "hash": sha256(text)})
    return {"ok": True, "changes": changes}


def main() -> None:
    """CLI entry point for keybinds.py."""
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    try:
        if cmd == "list":
            out(list_binds())
        elif cmd in ("apply", "restore"):
            raw = sys.argv[2] if len(sys.argv) > 2 else sys.stdin.read()
            payload = as_dict(parse_json_value(raw))
            out(apply(payload) if cmd == "apply" else restore(payload))
        else:
            out({"ok": False, "error": f"unknown command {cmd}"})
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as err:
        out({"ok": False, "error": f"{type(err).__name__}: {err}"})

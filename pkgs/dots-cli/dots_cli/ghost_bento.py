"""Bento window layout and Hyprland monitor helpers for dots-ghost."""

from __future__ import annotations

import math
import re
import subprocess

from .common import CmdResult, JsonValue, die, parse_json, run_cmd

BROWSER_RE = re.compile(r"zen|firefox|helium|chromium", re.IGNORECASE)
EDITOR_RE = re.compile(r"nvim|vim|code", re.IGNORECASE)
FILES_RE = re.compile(r"yazi|ranger|broot", re.IGNORECASE)
ADDR_RE = re.compile(r"^0x[0-9a-fA-F]+$")


def try_run(cmd: list[str]) -> CmdResult | None:
    try:
        return run_cmd(cmd, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None


def _hypr_json(subcmd: str) -> JsonValue:
    res = try_run(["hyprctl", subcmd, "-j"])
    if res is None or res.code != 0 or not res.stdout.strip():
        die(f"hyprctl {subcmd} failed")
    try:
        return parse_json(res.stdout)
    except ValueError:
        die(f"invalid JSON from hyprctl {subcmd}")


def focused_monitor() -> str:
    res = try_run(["hyprctl", "monitors", "-j"])
    if res is None or res.code != 0:
        return ""
    try:
        items = parse_json(res.stdout)
    except ValueError:
        return ""
    mons = items if isinstance(items, list) else []
    names = [
        nm
        for m in mons
        if isinstance(m, dict) and m.get("focused") is True and isinstance((nm := m.get("name")), str) and nm
    ]
    return names[0] if names else ""


def _pick_monitor_for_ws(ws_id: int) -> dict[str, JsonValue]:
    raw = _hypr_json("monitors")
    mons = [m for m in raw if isinstance(m, dict)] if isinstance(raw, list) else []
    if not mons:
        die("no monitors reported by hyprctl")
    by_ws = [
        m for m in mons
        if isinstance(aw := m.get("activeWorkspace"), dict) and aw.get("id") == ws_id
    ]
    focused = [m for m in mons if m.get("focused") is True]
    return (by_ws + focused + mons)[0]


def _bento_slots(mon: dict[str, JsonValue]) -> tuple[tuple[int, int, int, int], ...]:
    w_val, h_val, s_val = mon.get("width"), mon.get("height"), mon.get("scale")
    width = float(w_val) if isinstance(w_val, (int, float)) else 1920.0
    height = float(h_val) if isinstance(h_val, (int, float)) else 1080.0
    scale = float(s_val) if isinstance(s_val, (int, float)) and s_val > 0 else 1.0
    res_raw = mon.get("reserved")
    res_list = res_raw if isinstance(res_raw, list) and len(res_raw) >= 4 else [0, 0, 0, 0]
    rl, rt, rr, rb = (int(v) if isinstance(v, (int, float)) else 0 for v in res_list[:4])
    uw = math.floor(width / scale) - rl - rr
    uh = math.floor(height / scale) - rt - rb
    mx, my, gap = (uw * 28 // 1000), (uh * 42 // 1000), (uw * 14 // 1000)
    inner_w, inner_h = uw - 2 * mx, uh - 2 * my
    left_w = (inner_w - gap) * 52 // 100
    right_w = inner_w - gap - left_w
    lx, rx = rl + mx, rl + mx + left_w + gap
    lt_h, rt_h, lt_y = (inner_h - gap) * 60 // 100, (inner_h - gap) * 64 // 100, rt + my
    return (
        (lx, lt_y, left_w, lt_h),
        (rx, lt_y, right_w, rt_h),
        (lx, lt_y + lt_h + gap, left_w, inner_h - gap - lt_h),
        (rx, lt_y + rt_h + gap, right_w, inner_h - gap - rt_h),
    )


def _client_rank(client: dict[str, JsonValue]) -> int:
    cls = str(client.get("class") or "")
    title = str(client.get("title") or "")
    if BROWSER_RE.search(cls):
        return 0
    if EDITOR_RE.search(title):
        return 1
    return 2 if FILES_RE.search(title) else 3


def _floating_addrs(ws_id: int) -> list[str]:
    raw = _hypr_json("clients")
    items = [c for c in raw if isinstance(c, dict)] if isinstance(raw, list) else []
    matched = [
        c for c in items
        if c.get("floating") is True
        and isinstance(ws := c.get("workspace"), dict)
        and ws.get("id") == ws_id
    ]
    matched.sort(key=_client_rank)
    return [a for c in matched if isinstance(a := c.get("address"), str) and ADDR_RE.match(a)]


def arrange_bento(ws_arg: str) -> int:
    if ws_arg:
        if not ws_arg.lstrip("-").isdigit():
            die(f"invalid workspace id: {ws_arg}")
        ws_id = int(ws_arg)
    else:
        aw = _hypr_json("activeworkspace")
        raw_id = aw.get("id") if isinstance(aw, dict) else None
        if not isinstance(raw_id, int):
            die("could not detect active workspace")
        ws_id = raw_id
    addrs = _floating_addrs(ws_id)
    if not addrs:
        die(f"no floating windows on workspace {ws_id}", code=1)
    slots = _bento_slots(_pick_monitor_for_ws(ws_id))
    parts: list[str] = []
    for addr, (sx, sy, sw, sh) in zip(addrs[:4], slots, strict=False):
        win_ref = f"window = 'address:{addr}'"
        parts.append(f"dispatch hl.dsp.window.resize({{ x = {sw}, y = {sh}, relative = false, {win_ref} }}); ")
        parts.append(f"dispatch hl.dsp.window.move({{ x = {sx}, y = {sy}, relative = false, {win_ref} }}); ")
    run_cmd(["hyprctl", "--batch", "".join(parts)])
    print(f"dots-ghost: arranged {len(addrs)} floating windows on workspace {ws_id}")
    return 0

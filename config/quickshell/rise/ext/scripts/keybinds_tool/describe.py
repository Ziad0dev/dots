"""Human-readable descriptions and editor presets for Hyprland dispatchers."""

from __future__ import annotations

import os
import re
import shlex

from keybinds_tool.models import ActionDesc, JsonObj, JsonValue, as_dict, as_list, as_str

SHELL_NAMES: dict[str, tuple[str, str]] = {
    "launcherWindow": ("Launcher", "apps"),
    "avatarPicker": ("Avatar picker", "face"),
    "powerMenu": ("Power menu", "power_settings_new"),
    "notepad": ("Notepad", "edit_note"),
    "wallpaper": ("Wallpaper picker", "wallpaper"),
    "cavaWidget": ("Cava widget", "graphic_eq"),
    "pet": ("Pet", "pets"),
    "expose": ("Overview", "view_quilt"),
    "networkPanel": ("Network panel", "wifi"),
    "controlCenter": ("Control center", "tune"),
    "lockscreen": ("Lock screen themes", "lock"),
    "themes": ("Themes", "palette"),
    "widgets": ("Desktop widgets", "widgets"),
    "keybinds": ("Keybinds", "keyboard"),
    "clipboardManager": ("Clipboard", "content_paste"),
    "mediaPanel": ("Media panel", "music_note"),
    "ollamaChat": ("Ollama chat", "chat"),
    "aikiraChat": ("Aikira chat", "forum"),
    "mangaReader": ("Manga reader", "menu_book"),
    "novelReader": ("Novel reader", "auto_stories"),
    "animePlayer": ("Anime player", "movie"),
    "updatesPanel": ("Updates", "system_update"),
    "visBottom": ("Visualizer", "equalizer"),
    "desktopTheme": ("Desktop theme", "palette"),
    "barLayout": ("Bar layout", "view_agenda"),
    "calendarWindow": ("Calendar", "calendar_month"),
}

WRAPPERS = frozenset(
    {
        "prime-run",
        "env",
        "nohup",
        "setsid",
        "exec",
        "uwsm-app",
        "systemd-run",
        "gamemoderun",
        "mangohud",
    }
)
IPC_RE = re.compile(r"^(?:qs|quickshell)(?:\s+-c\s+\S+)?\s+ipc\s+call\s+(\S+)\s+(\S+)(.*)$")
DIRECTIONS: dict[str, str] = {
    "left": "arrow_back",
    "right": "arrow_forward",
    "up": "arrow_upward",
    "down": "arrow_downward",
}
SHORT_DIRS: dict[str, str] = {
    "l": "left",
    "r": "right",
    "u": "up",
    "d": "down",
    "t": "up",
    "b": "down",
}
SIMPLE_ACTIONS: dict[str, tuple[str, str, str, str]] = {
    "window.close": ("Close window", "window", "close", "close"),
    "window.kill": ("Kill window", "window", "dangerous", "kill"),
    "window.pin": ("Pin window", "window", "push_pin", "pin"),
    "window.center": ("Center window", "window", "filter_center_focus", "center"),
    "window.pseudo": ("Pseudotile", "window", "dashboard", "pseudo"),
    "window.drag": ("Drag window", "window", "open_with", "drag"),
    "window.resize": ("Resize window", "window", "aspect_ratio", "resize"),
    "group.toggle": ("Toggle group", "window", "tab", "group"),
    "exit": ("Exit Hyprland", "system", "logout", "exit"),
}
PLAYERCTL_VERBS: tuple[tuple[str, str, str], ...] = (
    ("play-pause", "Play / pause", "play_pause"),
    ("next", "Next track", "skip_next"),
    ("previous", "Previous track", "skip_previous"),
    ("stop", "Stop", "stop"),
    ("pause", "Pause", "pause"),
    ("play", "Play", "play_arrow"),
)


def words(camel: str) -> str:
    """Split camelCase into lowercase words."""
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", camel).lower()


def cap(s: str) -> str:
    """Capitalize the first character of s."""
    return s[:1].upper() + s[1:]


def program_of(cmd: str) -> str:
    """Return the program a command starts, stripping wrappers and env assignments."""
    try:
        tokens = shlex.split(cmd)
    except ValueError:
        tokens = cmd.split()
    i = 0
    while i < len(tokens):
        t = tokens[i]
        if re.match(r"^\w+=", t) or t in WRAPPERS or t.startswith("-"):
            i += 1
        elif t == "uwsm" and tokens[i + 1 : i + 2] == ["app"]:
            i += 2
        elif t == "flatpak" and "run" in tokens[i:]:
            rest = [x for x in tokens[tokens.index("run", i) + 1 :] if not x.startswith("-")]
            return rest[0].split(".")[-1].lower() if rest else "flatpak"
        else:
            return os.path.basename(t)
    return ""


def _describe_ipc(cmd: str) -> ActionDesc | None:
    m = IPC_RE.match(cmd)
    if not m:
        return None
    target, fn, rest = m.group(1), m.group(2), m.group(3).strip()
    name, glyph = SHELL_NAMES.get(target, (words(target).capitalize(), "widgets"))
    if fn in ("toggle", "changeVisible") and not rest:
        return ActionDesc(name, "shell", glyph, preset="ipc")
    suffix = f" {rest}" if rest else ""
    return ActionDesc(f"{name} · {words(fn)}{suffix}", "shell", glyph, preset="ipc")


def _describe_grimblast(cmd: str) -> ActionDesc:
    if re.search(r"\bcopy\b", cmd):
        return ActionDesc("Screenshot to clipboard", "system", "content_copy", preset="exec")
    what = (
        "screen"
        if re.search(r"\b(output|screen)\b", cmd)
        else "area"
        if re.search(r"\barea\b", cmd)
        else "window"
        if re.search(r"\bactive\b", cmd)
        else ""
    )
    glyph = "screenshot_region" if what == "area" else "screenshot_monitor"
    return ActionDesc("Screenshot" + (f" · {what}" if what else ""), "system", glyph, preset="exec")


def _describe_playerctl(cmd: str) -> ActionDesc | None:
    for word, title, glyph in PLAYERCTL_VERBS:
        if re.search(rf"\b{word}\b", cmd):
            return ActionDesc(title, "media", glyph, preset="exec")
    return None


def _describe_media_cmd(cmd: str) -> ActionDesc | None:
    if cmd.startswith("wpctl"):
        return _describe_wpctl(cmd)
    if cmd.startswith("brightnessctl"):
        up = re.search(r"\+\d|\d+%\+", cmd) is not None
        title = "Brightness up" if up else "Brightness down"
        glyph = "brightness_high" if up else "brightness_low"
        return ActionDesc(title, "media", glyph, preset="exec")
    if cmd.startswith("playerctl"):
        return _describe_playerctl(cmd)
    return None


def _describe_wpctl(cmd: str) -> ActionDesc | None:
    mic = "@DEFAULT_AUDIO_SOURCE@" in cmd
    if "set-mute" in cmd:
        title = "Mute microphone" if mic else "Mute"
        glyph = "mic_off" if mic else "volume_off"
        return ActionDesc(title, "media", glyph, preset="exec")
    if "set-volume" in cmd:
        up = re.search(r"\d+%\+|\+\d", cmd) is not None
        title = "Volume up" if up else "Volume down"
        glyph = "volume_up" if up else "volume_down"
        return ActionDesc(title, "media", glyph, preset="exec")
    return None


def _describe_system_cmd(cmd: str) -> ActionDesc | None:
    result: ActionDesc | None = None
    if re.search(r"\b(qs|quickshell)\s+-p\s+\S*Lock\.qml", cmd):
        result = ActionDesc("Lock screen", "shell", "lock", preset="exec")
    elif cmd.startswith("grimblast"):
        result = _describe_grimblast(cmd)
    elif "wf-recorder" in cmd:
        stopping = bool(re.search(r"\b(pkill|kill|killall)\b", cmd))
        title = "Stop recording" if stopping else "Record screen"
        glyph = "stop_circle" if stopping else "screen_record"
        result = ActionDesc(title, "system", glyph, preset="exec")
    elif re.match(r"^(hyprlock|loginctl\s+lock-session)\b", cmd):
        result = ActionDesc("Lock", "system", "lock", preset="exec")
    return result


def describe_exec(cmd: str) -> ActionDesc:
    """Describe an `exec_cmd` shell command."""
    c = " ".join(cmd.split())
    for matcher in (_describe_ipc, _describe_system_cmd, _describe_media_cmd):
        found = matcher(c)
        if found is not None:
            return found
    prog = program_of(c)
    return ActionDesc(prog or c, "app", "rocket_launch", app=prog, preset="exec")


def workspace_phrase(ws: JsonValue) -> str:
    """Return a human-readable workspace target phrase."""
    s = str(ws)
    if s in ("e+1", "r+1", "+1", "m+1"):
        return "next workspace"
    if s in ("e-1", "r-1", "-1", "m-1", "previous"):
        return "previous workspace"
    if s.startswith("special"):
        name = s.split(":", 1)[1] if ":" in s else ""
        return f"scratchpad {name}".strip()
    return f"workspace {s}"


def _describe_focus(t0: JsonObj, keys0: set[str]) -> ActionDesc | None:
    if keys0 == {"direction"}:
        word = str(t0["direction"]).lower()
        word = SHORT_DIRS.get(word, word)
        glyph = DIRECTIONS.get(word, "arrow_forward")
        preset = "focusdir" if word in DIRECTIONS else "lua"
        param = word if word in DIRECTIONS else None
        return ActionDesc(f"Focus {word}", "window", glyph, preset=preset, param=param)
    if keys0 == {"workspace"}:
        ws = str(t0["workspace"])
        phrase = workspace_phrase(ws)
        glyph = (
            f"#{ws}"
            if re.fullmatch(r"\d{1,2}", ws)
            else "arrow_right_alt"
            if phrase.startswith("next")
            else "keyboard_backspace"
            if phrase.startswith("previous")
            else "space_dashboard"
        )
        return ActionDesc(cap(phrase), "workspace", glyph, preset="focusws", param=ws)
    if "window" in keys0:
        return ActionDesc("Focus window", "window", "select_window")
    return None


def _describe_fullscreen(t0: JsonObj, keys0: set[str]) -> ActionDesc:
    mode = as_str(t0.get("mode"), "fullscreen")
    if keys0 <= {"mode"} and mode in ("fullscreen", "maximized"):
        title = "Maximize" if mode == "maximized" else "Fullscreen"
        glyph = "open_in_full" if mode == "maximized" else "fullscreen"
        return ActionDesc(title, "window", glyph, preset="fullscreen", param=mode)
    return ActionDesc("Fullscreen", "window", "fullscreen")


def _describe_window_special(path: str, t0: JsonObj, keys0: set[str]) -> ActionDesc | None:
    if path == "window.float":
        toggle = keys0 == {"action"} and t0.get("action") == "toggle"
        title = "Toggle floating" if toggle else "Floating"
        preset = "float" if toggle else "lua"
        return ActionDesc(title, "window", "picture_in_picture_alt", preset=preset)
    if path == "window.fullscreen":
        return _describe_fullscreen(t0, keys0)
    if path == "window.move" and "workspace" in keys0:
        ws = t0["workspace"]
        exact = keys0 == {"workspace"}
        title = "Move to " + workspace_phrase(ws) + ("" if exact or not t0.get("silent") else " (silent)")
        return ActionDesc(title, "workspace", "move_down", preset="movews" if exact else "lua", param=str(ws) if exact else None)
    return None


def _describe_misc(path: str, args: list[JsonValue], a0: JsonValue) -> ActionDesc | None:
    result: ActionDesc | None = None
    if path == "workspace.toggle_special":
        if isinstance(a0, str) or not args:
            name = a0 if isinstance(a0, str) else ""
            title = "Scratchpad" + (f" · {name}" if name else "")
            result = ActionDesc(title, "workspace", "layers", preset="special", param=name)
        else:
            result = ActionDesc("Scratchpad", "workspace", "layers")
    elif path == "layout" and isinstance(a0, str) and len(args) == 1:
        result = ActionDesc(f"Layout · {a0}", "window", "view_column", preset="layout", param=a0)
    elif path.startswith("group."):
        result = ActionDesc("Group · " + path.split(".", 1)[1].replace("_", " "), "window", "tab")
    elif path == "submap":
        name = a0 if isinstance(a0, str) else ""
        title = "Leave submap" if name == "reset" else f"Submap · {name}"
        result = ActionDesc(title, "system", "keyboard_command_key")
    return result


FALLBACK_EXACT: dict[str, ActionDesc] = {
    "dpms": ActionDesc("Screen power", "system", "monitor"),
    "<function>": ActionDesc("Lua function", "custom", "code"),
    "<nil>": ActionDesc("Invalid action", "custom", "error"),
}


def _describe_fallback(path: str) -> ActionDesc:
    if path in FALLBACK_EXACT:
        return FALLBACK_EXACT[path]
    if path.startswith("window."):
        return ActionDesc(cap(path.split(".", 1)[1].replace("_", " ")) + " window", "window", "web_asset")
    return ActionDesc(path.replace(".", " · ").replace("_", " ") or "Unknown", "custom", "code")


def describe(dsp: JsonObj) -> JsonObj:
    """Return title, category, glyph, app, preset, and param for a dispatcher."""
    path = as_str(dsp.get("path"))
    args = as_list(dsp.get("args"))
    a0: JsonValue = args[0] if args else None
    t0 = as_dict(a0)
    keys0 = set(t0)

    if path == "exec_cmd" and isinstance(a0, str):
        ex = describe_exec(a0)
        return ActionDesc(ex.title, ex.category, ex.glyph, ex.app, ex.preset, a0).to_json()
    if path in SIMPLE_ACTIONS and not args:
        title, cat, glyph, preset = SIMPLE_ACTIONS[path]
        return ActionDesc(title, cat, glyph, preset=preset).to_json()
    found = (
        _describe_window_special(path, t0, keys0)
        or (_describe_focus(t0, keys0) if path == "focus" else None)
        or _describe_misc(path, args, a0)
    )
    return (found or _describe_fallback(path)).to_json()

local util = require("lib.util")
local mod = util.mod

hl.bind(mod .. " + Return",         util.sh("ghostty +new-window || ghostty"))
hl.bind(mod .. " + SHIFT + Return", hl.dsp.exec_cmd("ghostty -e tmux new-session -A -s main"))

hl.bind(mod .. " + B", util.launch_or_focus("zen-beta", "zen-beta"))
-- Little Zen from any workspace: forward Alt+L to Zen Browser
hl.bind("ALT + L", function()
    local wins = hl.get_windows({ class = "zen-beta" })
    if wins and #wins > 0 then
        hl.dispatch(hl.dsp.send_shortcut({ mods = "ALT", key = "L", window = "class:^(zen-beta)$" }))
    else
        hl.exec_cmd("zen-beta")
    end
end)
hl.bind(mod .. " + O", util.launch_or_focus("obsidian", "obsidian"))
hl.bind(mod .. " + C", util.launch_or_focus({ "com.discord.libdiscord", "discord" }, "discord"))

hl.bind(mod .. " + D", hl.dsp.exec_cmd("qs -c rise ipc call launcher toggle"))
hl.bind(mod .. " + CTRL + A", hl.dsp.exec_cmd("qs -c rise ipc call apps toggle"))
hl.bind(mod .. " + A", hl.dsp.exec_cmd("qs -c rise ipc call overview toggle"))
hl.bind(mod .. " + SHIFT + A", hl.dsp.exec_cmd("qs -c rise ipc call ai toggle"))
-- the settings app (Rise Nexus.qml, after Caelestia's)
hl.bind(mod .. " + CTRL + I", hl.dsp.exec_cmd("qs -c rise ipc call nexus toggle"))
hl.bind(mod .. " + U", hl.dsp.exec_cmd("qs -c rise ipc call utilities toggle"))
hl.bind(mod .. " + I", hl.dsp.exec_cmd("qs -c rise ipc call dashboard toggle"))
hl.bind(mod .. " + W", hl.dsp.exec_cmd("qs -c rise ipc call drawer toggle"))
hl.bind(mod .. " + E", hl.dsp.exec_cmd("qs -c rise ipc call picker wallpaper"))
hl.bind(mod .. " + CTRL + SHIFT + SPACE", hl.dsp.exec_cmd("qs -c rise ipc call picker theme"))

hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd("themectl next"))
hl.bind(mod .. " + CTRL + E",  hl.dsp.exec_cmd("themectl bg next"))
hl.bind(mod .. " + N",         hl.dsp.exec_cmd("dots-nightlight toggle"))

hl.bind(mod .. " + V",         hl.dsp.exec_cmd("voxtype toggle"))
hl.bind(mod .. " + period",    hl.dsp.exec_cmd("bemoji -n -t"))
hl.bind(mod .. " + SHIFT + V", hl.dsp.exec_cmd("qs -c rise ipc call clipboard toggle"))

hl.bind(mod .. " + ALT + A", hl.dsp.exec_cmd("dots-look anim pick"))
hl.bind(mod .. " + ALT + S", hl.dsp.exec_cmd("dots-look shader pick"))
hl.bind(mod .. " + ALT + B", hl.dsp.exec_cmd("dots-look blur toggle"))
hl.bind(mod .. " + ALT + V", hl.dsp.exec_cmd("dots-look glass toggle"))
-- depth wallpaper: the wallpaper's subject over the desktop clock and widgets
hl.bind(mod .. " + CTRL + ALT + D", hl.dsp.exec_cmd("qs -c rise ipc call depth toggle"))
-- dev mode: zero gaps, no animations, smart borders, opaque windows
hl.bind(mod .. " + CTRL + D", hl.dsp.exec_cmd("dots-look dev toggle"))
-- game mode: no animations, blur, shadows, gaps or notifications
hl.bind(mod .. " + CTRL + G", hl.dsp.exec_cmd("dots-look game toggle"))
-- Game Bar: capture, resources, tasks, media and sound over a running game;
-- never takes the keyboard (panels/GameBar.qml)
hl.bind(mod .. " + CTRL + SHIFT + G", hl.dsp.exec_cmd("qs -c rise ipc call gamebar toggle"))
-- everything in one searchable menu (Omarchy's SUPER + ALT + Space)
hl.bind(mod .. " + ALT + SPACE", hl.dsp.exec_cmd("dots-menu"))
-- pick a colour anywhere on screen; its hex goes to the clipboard
hl.bind(mod .. " + SHIFT + C", hl.dsp.exec_cmd("hyprpicker -a -n -f hex"))
hl.bind(mod .. " + ALT + M", hl.dsp.exec_cmd("dots-songrec"))
hl.bind(mod .. " + ALT + G", hl.dsp.exec_cmd("dots-lens"))
-- dots-say is only installed with dots.tts.enable (home/desktop-tools.nix)
hl.bind(mod .. " + ALT + T", hl.dsp.exec_cmd("command -v dots-say >/dev/null && dots-say toggle || notify-send -a dots 'Text to speech is off' 'Set dots.tts.enable = true to install dots-say'"))
hl.bind(mod .. " + ALT + I", hl.dsp.exec_cmd("ghostty --class=com.dots.float -e dots-diskio"))
hl.bind(mod .. " + ALT + K", hl.dsp.exec_cmd("qs -c rise ipc call processes toggle"))
hl.bind(mod .. " + ALT + X", hl.dsp.exec_cmd("dots-ocr"))
hl.bind(mod .. " + SHIFT + I", hl.dsp.exec_cmd("qs -c rise ipc call windowinfo toggle"))
hl.bind(mod .. " + comma", hl.dsp.exec_cmd("qs -c rise ipc call settings toggle"))

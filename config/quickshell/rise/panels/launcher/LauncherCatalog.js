.pragma library

function actions() {
    return [
        { name: "Settings", comment: "every bar setting (SUPER+,)", glyph: "\uE8B8", op: "popup", arg: "settings" },
        { name: "Lock", comment: "lock the screen", glyph: "\uE897", op: "sh", cmd: ["dots-lock"] },
        { name: "Suspend", comment: "sleep now", glyph: "\uEF44", op: "sh", cmd: ["systemctl", "suspend"] },
        { name: "Log out", comment: "leave Hyprland", glyph: "\uE9BA", op: "popup", arg: "session" },
        { name: "Restart", comment: "via the session menu (confirms)", glyph: "\uF053", op: "popup", arg: "session" },
        { name: "Shut down", comment: "via the session menu (confirms)", glyph: "\uE8AC", op: "popup", arg: "session" },
        { name: "Dashboard", comment: "clock, weather, media, resources", glyph: "\uE871", op: "popup", arg: "dashboard" },
        { name: "Notifications", comment: "notification centre", glyph: "\uE7F4", op: "popup", arg: "notifications" },
        { name: "Utilities", comment: "quick toggles and captures", glyph: "\uE1BD", op: "popup", arg: "utilities" },
        { name: "Themes", comment: "theme / wallpaper drawer", glyph: "\uE40A", op: "popup", arg: "drawer" },
        { name: "Wallpapers", comment: "wallpaper picker", glyph: "\uE1BC", op: "picker", arg: "wallpaper" },
        { name: "Clipboard", comment: "clipboard history", glyph: "\uE14F", op: "popup", arg: "clipboard" },
        { name: "All apps", comment: "fullscreen GNOME-style app grid (SUPER+CTRL+A)", glyph: "apps", op: "popup", arg: "appGrid" },
        { name: "Overview", comment: "all workspaces", glyph: "\uE9B0", op: "popup", arg: "overview" },
        { name: "Control panel", comment: "bar control panel", glyph: "\uE8B8", op: "popup", arg: "control" },
        { name: "Screenshot", comment: "select a region", glyph: "\uF7D2", op: "later", cmd: ["dots-shot", "region"] },
        { name: "Night light", comment: "toggle", glyph: "\uF03D", op: "sh", cmd: ["dots-nightlight", "toggle"] },
        { name: "HDR", comment: "toggle HDR on HDR-capable output", glyph: "hdr_on", op: "sh", cmd: ["dots-hdr", "toggle"] },
        { name: "Silence", comment: "toggle do-not-disturb", glyph: "\uE7F6", op: "sh", cmd: ["dots-toggle-notification-silencing"] }
    ];
}

function menuTree(dotsDir, gameMode, notifSilenced, glassMode) {
    return [
        { name: "Apps", comment: "search and launch", glyph: "apps", op: "apps" },
        { name: "Learn", comment: "keybindings, docs", glyph: "school", children: [
            { name: "Keybindings", comment: "every key (SUPER + /)", glyph: "keyboard", op: "ipc", cmd: ["keybinds", "toggle"] },
            { name: "Dots docs", comment: "this setup's guide", glyph: "menu_book", op: "sh", cmd: ["xdg-open", dotsDir + "/docs/README.md"] },
            { name: "Hyprland wiki", comment: "wiki.hypr.land", glyph: "public", op: "sh", cmd: ["xdg-open", "https://wiki.hypr.land"] },
            { name: "NixOS options", comment: "search.nixos.org", glyph: "public", op: "sh", cmd: ["xdg-open", "https://search.nixos.org/options"] },
            { name: "Home Manager options", comment: "home-manager-options.extranix.com", glyph: "public", op: "sh", cmd: ["xdg-open", "https://home-manager-options.extranix.com"] }
        ] },
        { name: "Capture", comment: "screenshots, recording, colours", glyph: "photo_camera", children: [
            { name: "Screenshot area", comment: "Print", glyph: "crop", op: "later", cmd: ["dots-shot", "region"] },
            { name: "Screenshot screen", comment: "SUPER + Print", glyph: "desktop_windows", op: "later", cmd: ["dots-shot", "screen"] },
            { name: "Screenshot window", comment: "SUPER + SHIFT + S", glyph: "web_asset", op: "later", cmd: ["dots-shot", "window"] },
            { name: "Record screen", comment: "start", glyph: "radio_button_checked", op: "later", cmd: ["dots-capture-screenrecording"] },
            { name: "Record area", comment: "pick a region", glyph: "screenshot_region", op: "later", cmd: ["dots-capture-screenrecording", "--region"] },
            { name: "Stop recording", comment: "save it", glyph: "stop_circle", op: "sh", cmd: ["dots-capture-screenrecording", "--stop"] },
            { name: "Colour picker", comment: "hex to the clipboard (SUPER + SHIFT + C)", glyph: "colorize", op: "later", cmd: ["hyprpicker", "-a", "-n", "-f", "hex"] },
            { name: "Identify song", comment: "what's playing (SUPER + ALT + M)", glyph: "music_note", op: "sh", cmd: ["dots-songrec"] },
            { name: "Google Lens", comment: "search a region (SUPER + ALT + G)", glyph: "image_search", op: "later", cmd: ["dots-lens"] }
        ] },
        { name: "Share", comment: "LocalSend, phone, clipboard, emoji", glyph: "share", children: [
            { name: "LocalSend", comment: "files and text to devices on the LAN", glyph: "send_to_mobile", op: "sh", cmd: ["localsend_app"] },
            { name: "Phone", comment: "KDE Connect, mirror, webcam, QR, Quick Share", glyph: "smartphone", children: [
                { name: "Send files", comment: "to the phone (KDE Connect)", glyph: "upload_file", op: "sh", cmd: ["dots-phone", "send"] },
                { name: "Send clipboard", comment: "its text, to the phone", glyph: "content_paste_go", op: "sh", cmd: ["dots-phone", "send-clipboard"] },
                { name: "Ring phone", comment: "find it", glyph: "ring_volume", op: "sh", cmd: ["dots-phone", "ring"] },
                { name: "Messages", comment: "read and send SMS (Android)", glyph: "sms", op: "sh", cmd: ["dots-phone", "sms"] },
                { name: "Mirror screen", comment: "see and control it (Android, USB debugging)", glyph: "screen_share", op: "sh", cmd: ["dots-phone", "mirror"] },
                { name: "Phone as webcam", comment: "\"Phone camera\" in apps; again to stop (Android)", glyph: "videocam", op: "sh", cmd: ["dots-phone", "webcam"] },
                { name: "QR of clipboard", comment: "scan it with the phone", glyph: "qr_code", op: "sh", cmd: ["dots-phone", "qr"] },
                { name: "Wi-Fi QR", comment: "join this Wi-Fi by scanning", glyph: "qr_code_2", op: "sh", cmd: ["dots-phone", "wifi-qr"] },
                { name: "Quick Share", comment: "receive from Android's Share → Quick Share", glyph: "share_location", op: "sh", cmd: ["dots-phone", "quickshare"] },
                { name: "Pair a phone", comment: "KDE Connect devices and settings", glyph: "devices", op: "sh", cmd: ["dots-phone", "pair"] }
            ] },
            { name: "Clipboard history", comment: "SUPER + SHIFT + V", glyph: "content_paste", op: "popup", arg: "clipboard" },
            { name: "Emoji", comment: "SUPER + .", glyph: "mood", op: "later", cmd: ["bemoji", "-n", "-t"] }
        ] },
        { name: "Toggle", comment: "game mode, night light, silence…", glyph: "toggle_on", children: [
            { name: "Game mode", comment: gameMode ? "on (SUPER + CTRL + G)" : "off (SUPER + CTRL + G)", glyph: "sports_esports", op: "sh", cmd: ["dots-look", "game", "toggle"] },
            { name: "Night light", comment: "SUPER + N", glyph: "nightlight", op: "sh", cmd: ["dots-nightlight", "toggle"] },
            { name: "HDR", comment: "toggle HDR output", glyph: "hdr_on", op: "sh", cmd: ["dots-hdr", "toggle"] },
            { name: "Do not disturb", comment: notifSilenced ? "on" : "off", glyph: "do_not_disturb_on", op: "sh", cmd: ["dots-toggle-notification-silencing"] },
            { name: "Stay awake", comment: "no idle lock", glyph: "coffee", op: "sh", cmd: ["dots-toggle-idle"] },
            { name: "Glass", comment: glassMode ? "on (SUPER + ALT + V)" : "off (SUPER + ALT + V)", glyph: "blur_on", op: "sh", cmd: ["dots-look", "glass", "toggle"] },
            { name: "Blur", comment: "SUPER + ALT + B", glyph: "blur_circular", op: "sh", cmd: ["dots-look", "blur", "toggle"] },
            { name: "Screensaver now", comment: "any key or the pointer ends it", glyph: "bedtime", op: "later", cmd: ["dots-screensaver", "start"] }
        ] },
        { name: "Style", comment: "theme, wallpaper, layout", glyph: "palette", children: [
            { name: "Theme", comment: "picker", glyph: "palette", op: "picker", arg: "theme" },
            { name: "Next theme", comment: "SUPER + SHIFT + T", glyph: "skip_next", op: "sh", cmd: ["themectl", "next"] },
            { name: "Wallpaper", comment: "picker (SUPER + E)", glyph: "wallpaper", op: "picker", arg: "wallpaper" },
            { name: "Next wallpaper", comment: "SUPER + CTRL + E", glyph: "skip_next", op: "sh", cmd: ["themectl", "bg", "next"] },
            { name: "Theme drawer", comment: "SUPER + W", glyph: "style", op: "popup", arg: "drawer" },
            { name: "Layout: tiling", comment: "this workspace", glyph: "dashboard", op: "sh", cmd: ["dots-layout", "set", "tiling"] },
            { name: "Layout: scrolling", comment: "this workspace", glyph: "view_week", op: "sh", cmd: ["dots-layout", "set", "scrolling"] },
            { name: "Layout: floating", comment: "this workspace", glyph: "filter_none", op: "sh", cmd: ["dots-layout", "set", "floating"] }
        ] },
        { name: "Setup", comment: "settings, audio", glyph: "tune", children: [
            { name: "Settings", comment: "every bar setting (SUPER + ,)", glyph: "settings", op: "popup", arg: "settings" },
            { name: "Settings app", comment: "SUPER + CTRL + I", glyph: "settings_applications", op: "ipc", cmd: ["nexus", "toggle"] },
            { name: "Audio mixer", comment: "wiremix", glyph: "volume_up", op: "sh", cmd: ["ghostty", "--class=com.dots.float.md", "-e", "wiremix"] }
        ] },
        { name: "Web apps", comment: "a website as an app", glyph: "language", children: [
            { name: "Install web app…", comment: "name, address, icon", glyph: "add_circle", op: "sh", cmd: ["ghostty", "--class=com.dots.float.sm", "-e", "dots-webapp", "add"] },
            { name: "Remove web app…", comment: "pick one", glyph: "remove_circle", op: "sh", cmd: ["ghostty", "--class=com.dots.float.sm", "-e", "dots-webapp", "pick-remove"] }
        ] },
        { name: "Update", comment: "rebuild, flatpaks", glyph: "system_update", children: [
            { name: "Rebuild system", comment: "nh os switch", glyph: "build", op: "term", cmd: ["nh", "os", "switch", dotsDir] },
            { name: "Update inputs and rebuild", comment: "nh os switch --update", glyph: "update", op: "term", cmd: ["nh", "os", "switch", "--update", dotsDir] },
            { name: "Update Flatpak apps", comment: "flatpak update", glyph: "apps", op: "term", cmd: ["flatpak", "update"] },
            { name: "Restart the bar", comment: "systemctl --user restart quickshell", glyph: "restart_alt", op: "sh", cmd: ["systemctl", "--user", "restart", "quickshell"] }
        ] },
        { name: "System", comment: "lock, screensaver, power", glyph: "power_settings_new", children: [
            { name: "Lock", comment: "SUPER + L", glyph: "lock", op: "sh", cmd: ["dots-lock"] },
            { name: "Screensaver", comment: "any key or the pointer ends it", glyph: "bedtime", op: "later", cmd: ["dots-screensaver", "start"] },
            { name: "Power…", comment: "log out, restart, shut down", glyph: "power_settings_new", op: "popup", arg: "session" }
        ] }
    ];
}

function resolveMenuNodes(tree, path) {
    var nodes = tree;
    for (var i = 0; i < path.length; i++) {
        var found = null;
        for (var j = 0; j < nodes.length; j++) {
            if (nodes[j].name === path[i] && nodes[j].children) {
                found = nodes[j].children;
                break;
            }
        }
        if (!found)
            return nodes;
        nodes = found;
    }
    return nodes;
}

function scoreApp(d, q) {
    var name = (d.name || "").toLowerCase();
    var gen = (d.genericName || "").toLowerCase();
    var com = (d.comment || "").toLowerCase();
    var kw = (d.keywords || []).join(" ").toLowerCase();
    var cat = (d.categories || []).join(" ").toLowerCase();
    if (name.indexOf(q) === 0) return 0;
    if (name.indexOf(q) >= 0) return 1;
    if (gen.indexOf(q) >= 0) return 2;
    if (kw.indexOf(q) >= 0) return 3;
    if (com.indexOf(q) >= 0 || cat.indexOf(q) >= 0) return 4;
    return -1;
}

function parseAppsJsonl(raw) {
    var out = [];
    if (!raw) return out;
    var lines = String(raw).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line) continue;
        try {
            var o = JSON.parse(line);
            if (o && o.name) out.push(o);
        } catch (e) {}
    }
    return out;
}

function splitExec(execStr) {
    var argv = [];
    var cur = "";
    var quote = "";
    var s = String(execStr || "");
    for (var i = 0; i < s.length; i++) {
        var ch = s.charAt(i);
        if (quote) {
            if (ch === quote) quote = "";
            else cur += ch;
        } else if (ch === "\"" || ch === "'") {
            quote = ch;
        } else if (ch === " " || ch === "\t") {
            if (cur) { argv.push(cur); cur = ""; }
        } else {
            cur += ch;
        }
    }
    if (cur) argv.push(cur);
    return argv.filter(function (tok) {
        return !/^%[fFuUdDnNickvm]$/.test(tok) && tok !== "@@" && tok !== "@@u";
    });
}

function searchApps(vals, q) {
    var scored = [];
    for (var i = 0; i < vals.length; i++) {
        var d = vals[i];
        if (!d.name || d.noDisplay)
            continue;
        var s = q === "" ? 0 : scoreApp(d, q);
        if (s >= 0)
            scored.push({ e: d, s: s });
    }
    scored.sort(function (a, b) {
        return a.s !== b.s ? a.s - b.s : a.e.name.localeCompare(b.e.name);
    });
    return scored.map(function (it) { return it.e; });
}

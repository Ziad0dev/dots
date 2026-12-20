pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Live theme loader for the Quickshell greeter.
// Reads baked defaults.json first, then overlays /var/lib/dots-theme/greeter.json
// written by themectl (validating hex colours and the one local wallpaper path).
Item {
    id: theme

    property color bg: "#161616"
    property color fg: "#f2f4f8"
    property color accent: "#ee5396"
    property color err: "#ee5396"
    property color warn: "#ffe97b"
    property string wallpaper: ""
    property string output: ""
    property string mono: "JetBrainsMono Nerd Font"

    property string _defaultsRaw: ""
    property string _liveRaw: ""
    readonly property bool liveEnabled: Quickshell.env("DOTS_GREETER_LIVE") !== "0"
    readonly property bool wallpaperEnabled: Quickshell.env("DOTS_GREETER_WALLPAPER") === "1"

    readonly property color dim: mix(fg, bg, 0.40)
    readonly property color muted: mix(fg, bg, 0.62)
    readonly property color surface: mix(bg, fg, 0.06)

    function mix(a: color, b: color, w: real): color {
        return Qt.rgba(
            a.r + (b.r - a.r) * w,
            a.g + (b.g - a.g) * w,
            a.b + (b.b - a.b) * w,
            1.0
        )
    }

    function tint(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, a)
    }

    function _hexOr(val: string, fallback: color): color {
        const hex = /^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/
        return hex.test(val) ? val : fallback
    }

    function _applyJson(raw: string, allowAnyLocalWallpaper: bool): void {
        try {
            const j = JSON.parse(raw)
            bg = _hexOr(String(j.background || ""), bg)
            fg = _hexOr(String(j.foreground || ""), fg)
            accent = _hexOr(String(j.accent || ""), accent)
            err = _hexOr(String(j.error || ""), err)
            warn = _hexOr(String(j.warn || ""), warn)
            if (typeof j.output === "string" && /^[A-Za-z0-9._-]+$/.test(j.output)) {
                output = j.output
            }
            if (wallpaperEnabled) {
                const wp = String(j.wallpaper || "")
                if (wp === "file:///var/lib/dots-theme/wallpaper.jpg" || (allowAnyLocalWallpaper && wp.startsWith("file://"))) {
                    wallpaper = wp
                }
            } else {
                wallpaper = ""
            }
        } catch (e) {
        }
    }

    function _reapply(): void {
        if (_defaultsRaw !== "")
            _applyJson(_defaultsRaw, true)
        if (liveEnabled && _liveRaw !== "")
            _applyJson(_liveRaw, false)
    }

    FileView {
        path: Qt.resolvedUrl("defaults.json").toString().replace(/^file:\/\//, "")
        printErrors: false
        onLoaded: {
            theme._defaultsRaw = text()
            theme._reapply()
        }
    }

    FileView {
        path: "/var/lib/dots-theme/greeter.json"
        printErrors: false
        onLoaded: {
            theme._liveRaw = text()
            theme._reapply()
        }
    }
}

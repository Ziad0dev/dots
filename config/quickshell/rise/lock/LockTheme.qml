pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../Palette.js" as Palette

Item {
    id: theme

    readonly property string colorsPath: Quickshell.env("HOME") + "/.local/state/dots/shell/current/theme/colors.sh"

    property color paper: "#161616"
    property color ink: "#f2f4f8"
    property color sumi: "#727169"
    property color color01: "#ee5396"
    property color color02: "#76946a"
    property color color03: "#ffe97b"
    property color color04: "#7e9cd8"
    property color color05: "#957fb8"
    property color color06: "#6a9589"
    property color color07: "#c8c093"
    property color accentHint: "#ee5396"

    property string barColor: ""
    property string paletteBorder: ""
    readonly property color _pb: paletteBorder === "" ? color01 : paletteBorder

    readonly property color bg: paper
    readonly property color fg: ink
    readonly property color accent: /^color0[1-7]$/.test(barColor) ? theme[barColor]
        : barColor === "border" ? _pb : accentHint
    readonly property color err: color01
    readonly property color dim: mix(fg, bg, 0.40)
    readonly property color muted: mix(fg, bg, 0.62)
    readonly property color surface: mix(bg, fg, 0.06)
    readonly property string mono: "JetBrainsMono Nerd Font"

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

    FileView {
        path: Quickshell.env("HOME") + "/.local/state/dots/shell/settings.json"
        printErrors: false
        onLoaded: {
            try { theme.barColor = String(JSON.parse(text()).barColor || "") } catch (e) { theme.barColor = "" }
        }
    }

    FileView {
        path: theme.colorsPath
        printErrors: false
        onLoaded: Palette.apply(theme, Palette.parse(text()))
    }
}

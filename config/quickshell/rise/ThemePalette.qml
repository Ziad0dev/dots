pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Part of Theme: active palette, contrast helpers, tonal depth, and frame visual tokens.
ThemeAiUsage {
    id: theme
    signal reactorTest(string kind, string arg)

    property string dotsStateRoot: Quickshell.env("HOME") + "/.local/state/dots/shell/current"
    property string dotsShellRoot: Quickshell.env("HOME") + "/dots/config/quickshell/rise"
    property bool dotsStateRootResolved: false
    readonly property string themeNamePath: dotsStateRoot + "/theme.name"
    readonly property string colorsPath: dotsStateRoot + "/theme/colors.sh"
    readonly property string currentBackgroundPath: dotsStateRoot + "/background"
    readonly property string currentBackgroundsPath: dotsStateRoot + "/theme/backgrounds"
    property string currentThemeName: ""
    readonly property string userBackgroundsPath: currentThemeName === ""
        ? "" : Quickshell.env("HOME") + "/Pictures/wallpapers"
    readonly property list<string> wallpaperSourcePaths: userBackgroundsPath === ""
        ? [currentBackgroundsPath] : [currentBackgroundsPath, userBackgroundsPath]

    function setCurrentThemeName(rawName: string): void {
        let name = String(rawName || "").trim()
        if (name === "." || name === ".." || name.indexOf("/") >= 0 || name.indexOf("\\") >= 0) name = ""
        currentThemeName = name
    }

    property color paper:   "#181616"
    property color ink:     "#c5c9c5"
    property color sumi:    "#a6a69c"
    property color color01: "#c4746e"
    property color color02: "#8a9a73"
    property color color03: "#c8b36a"
    property color color04: "#658594"
    property color color05: "#957fb8"
    property color color06: "#7aa89f"
    property color color07: "#c8c093"
    readonly property color inkDeep: color07
    readonly property color indigo:  color04
    readonly property color sealRaw: color01
    readonly property color sumiHi:  Qt.rgba(sumi.r * 0.45 + ink.r * 0.55, sumi.g * 0.45 + ink.g * 0.55, sumi.b * 0.45 + ink.b * 0.55, 1.0)
    property color green:   "#8a9a73"
    property color accentHint: sealRaw
    readonly property color foregroundSoft: Qt.rgba(ink.r * 0.88 + paper.r * 0.12, ink.g * 0.88 + paper.g * 0.12, ink.b * 0.88 + paper.b * 0.12, 1.0)
    property string barColor: "color01"
    readonly property bool barColorIsAccent: barColor === "accent"
    readonly property bool useThemeAccent: barColorIsAccent
    readonly property color seal: paletteColor(barColor)
    readonly property list<string> barColorOptions: [
        "color01", "color02", "color03", "color04",
        "color05", "color06", "color07", "foreground", "border"
    ]

    function paletteColor(id: string): color {
        const map = {
            color02: color02, color03: color03, color04: color04, color05: color05,
            color06: color06, color07: color07, foreground: foregroundSoft,
            border: windowBorder, accent: accentHint
        }
        return map[id] !== undefined ? map[id] : color01
    }
    function paletteColorValid(id: string): bool { return barColorOptions.indexOf(id) >= 0 }
    function barColorValid(id: string): bool { return paletteColorValid(id) || id === "red" || id === "accent" }
    function normalizedPaletteId(id: string): string {
        if (id === "red" || id === "accent") return "color01"
        return paletteColorValid(id) ? id : "color01"
    }
    function barColorLabel(id: string): string {
        const labels = {
            color02: "Color 02", color03: "Color 03", color04: "Color 04", color05: "Color 05",
            color06: "Color 06", color07: "Color 07", foreground: "Foreground", border: "Window border"
        }
        return labels[id] || "Color 01"
    }

    function _linearColorChannel(v: real): real { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
    function _relativeLuminance(c: color): real {
        return 0.2126 * _linearColorChannel(c.r) + 0.7152 * _linearColorChannel(c.g) + 0.0722 * _linearColorChannel(c.b)
    }
    function _contrastRatio(a: color, b: color): real {
        const la = _relativeLuminance(a), lb = _relativeLuminance(b)
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
    }
    readonly property bool paperIsDark: _relativeLuminance(paper) < 0.2
    function paletteContrastColor(id: string): color {
        const fill = paletteColor(id)
        return _contrastRatio(fill, paper) >= _contrastRatio(fill, ink) ? paper : ink
    }

    property bool glassMode: false
    property bool liquidGlass: false
    readonly property bool glassActive: glassMode || liquidGlass
    FileView {
        id: glassFile
        path: Quickshell.env("HOME") + "/.local/state/dots/hypr/glass"
        watchChanges: true; printErrors: false
        onFileChanged: glassFile.reload()
        onLoaded: theme.glassMode = glassFile.text().trim() === "on"
        onLoadFailed: theme.glassMode = false
    }

    property bool gameMode: false
    FileView {
        id: gameFile
        path: Quickshell.env("HOME") + "/.local/state/dots/hypr/game"
        watchChanges: true; printErrors: false
        onFileChanged: gameFile.reload()
        onLoaded: theme.gameMode = gameFile.text().trim() === "on"
        onLoadFailed: theme.gameMode = false
    }

    property bool devMode: false
    FileView {
        id: devFile
        path: Quickshell.env("HOME") + "/.local/state/dots/hypr/dev"
        watchChanges: true; printErrors: false
        onFileChanged: devFile.reload()
        onLoaded: theme.devMode = devFile.text().trim() === "on"
        onLoadFailed: theme.devMode = false
    }

    readonly property string mono: _appearanceMono !== "" ? _appearanceMono : "JetBrainsMono Nerd Font"
    property string _appearanceMono: ""
    FileView {
        id: appearanceChoiceFile
        path: Quickshell.env("HOME") + "/.local/state/dots/appearance/choice.json"
        watchChanges: true; printErrors: false
        onFileChanged: appearanceChoiceFile.reload()
        onLoaded: {
            try {
                const c = JSON.parse(appearanceChoiceFile.text() || "{}")
                theme._appearanceMono = (c && typeof c.mono === "string") ? c.mono : ""
            } catch (e) { theme._appearanceMono = "" }
        }
        onLoadFailed: theme._appearanceMono = ""
    }

    FontLoader { id: gothicFont; source: Qt.resolvedUrl("assets/fonts/GrenzeGotisch.ttf") }
    FontLoader { source: Qt.resolvedUrl("assets/fonts/CormorantGaramond.ttf") }
    FontLoader { source: Qt.resolvedUrl("assets/fonts/CormorantGaramond-Italic.ttf") }
    FontLoader { source: Qt.resolvedUrl("assets/fonts/NotoSansRunic.ttf") }
    readonly property string gothic: gothicFont.status === FontLoader.Ready ? gothicFont.name : "serif"

    property real barOpacity:  glassActive ? 0.5 : 0.94
    property real pillOpacity: 0.18
    readonly property color bg: Qt.rgba(paper.r, paper.g, paper.b, barOpacity)
    readonly property color cardFill: liquidGlass ? Qt.rgba(paper.r, paper.g, paper.b, 0.56)
                                    : glassMode ? Qt.rgba(paper.r, paper.g, paper.b, 0.5) : paper
    readonly property color barBg: Qt.rgba(paper.r, paper.g, paper.b, styleFrost ? Math.min(barOpacity, 0.68) : barOpacity)
    readonly property color pill: frameOn ? "transparent" : Qt.rgba(paper.r, paper.g, paper.b, pillOpacity)

    property bool styleDepth: true
    function surfaceTone(t: real, a: real): color {
        return Qt.rgba(paper.r + (ink.r - paper.r) * t, paper.g + (ink.g - paper.g) * t,
                       paper.b + (ink.b - paper.b) * t, a)
    }
    readonly property color cardBg: styleDepth ? surfaceTone(0.06, barOpacity) : bg

    property bool styleFrame: true
    property bool popoutHover: true
    property bool frameAvailable: true
    readonly property bool frameOn: styleFrame && frameAvailable && barStyle === "rise" && !devMode
    property bool styleFrameEdge: true
    property bool styleAutoHide: false
    property bool styleDeskClock: true
    property bool styleDeskVisualiser: false
    property bool notifHoverOpened: false
    property bool utilitiesHoverOpened: false
    property bool dashboardHoverOpened: false
    property bool drawerHoverOpened: false
    readonly property int frameThickness: 10
    readonly property int frameRounding: liquidGlass ? 16 : glassMode ? 14 : 0
    property string paletteBorder: ""
    readonly property real frameEdgeBorderDim: 0.55
    readonly property color _pb: paletteBorder === "" ? color01 : paletteBorder
    readonly property color frameEdge: liquidGlass ? Qt.rgba(1, 1, 1, 0.16)
        : paletteBorder === "" ? color01 : Qt.rgba(
        _pb.r * (1 - frameEdgeBorderDim) + paper.r * frameEdgeBorderDim,
        _pb.g * (1 - frameEdgeBorderDim) + paper.g * frameEdgeBorderDim,
        _pb.b * (1 - frameEdgeBorderDim) + paper.b * frameEdgeBorderDim, 1.0)
    readonly property color windowBorder: _pb
    readonly property real frameOpacity: liquidGlass ? 0.52 : glassMode ? 0.42 : styleFrost ? 0.55 : barOpacity
    readonly property color frameColor: styleDepth ? surfaceTone(0.03, 1) : Qt.rgba(paper.r, paper.g, paper.b, 1)
    readonly property color frameRunFill: surfaceTone(styleDepth ? 0.09 : 0.06, frameOpacity)
    readonly property color frameRunBorder: liquidGlass ? Qt.rgba(1, 1, 1, 0.14) : surfaceTone(0.14, frameOpacity)
    readonly property color frameCardBg: frameOn ? "transparent" : cardBg
    readonly property int frameCardBorderW: frameOn ? 0 : pillBorderW

    property list<QtObject> frameCards: []
    property list<QtObject> _frameCardsPending: []
    property bool _frameCardsDirty: false

    function _editFrameCards(fn: var): void {
        if (!_frameCardsDirty) {
            _frameCardsDirty = true
            _frameCardsPending = Array.from(frameCards)
            Qt.callLater(() => {
                theme.frameCards = theme._frameCardsPending
                theme._frameCardsPending = []
                theme._frameCardsDirty = false
            })
        }
        const arr = Array.from(_frameCardsPending)
        fn(arr)
        _frameCardsPending = arr
    }
    function registerFrameCard(c: QtObject): void {
        _editFrameCards(a => { if (a.indexOf(c) < 0) a.push(c) })
    }
    function unregisterFrameCard(c: QtObject): void {
        _editFrameCards(a => { const i = a.indexOf(c); if (i >= 0) a.splice(i, 1) })
    }

    readonly property color fg:     ink
    readonly property color muted:  sumi
    readonly property color accent: seal
    readonly property color warn:   seal
    readonly property color barValue:     Qt.rgba(ink.r, ink.g, ink.b, 0.92)
    readonly property color barValueSoft: Qt.rgba(ink.r, ink.g, ink.b, 0.55)
    readonly property color barAlert:     color01
    readonly property color sep:          Qt.rgba(ink.r, ink.g, ink.b, 0.18)

    readonly property real  fillActiveAlpha: 0.18
    readonly property real  fillHoverAlpha:  0.10
    readonly property color fillActive:      Qt.rgba(seal.r, seal.g, seal.b, fillActiveAlpha)
    readonly property color fillHover:       Qt.rgba(seal.r, seal.g, seal.b, fillHoverAlpha)
    readonly property color fillIdle:        Qt.rgba(0, 0, 0, 0.12)
    readonly property color frameWeak:       Qt.rgba(ink.r, ink.g, ink.b, 0.05)
    readonly property color fillPrimaryHover: Qt.lighter(seal, 1.15)
    function evenW(w: real): int { return 2 * Math.round(w / 2) }
}

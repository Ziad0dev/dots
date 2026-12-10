pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Part of Theme: bar style tokens, module enable flags, and settings.json persistence.
ShellState {
    id: theme

    property real pillBorderMix: 0.13
    readonly property color pillBorder: liquidGlass ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(
        paper.r * (1 - pillBorderMix) + ink.r * pillBorderMix,
        paper.g * (1 - pillBorderMix) + ink.g * pillBorderMix,
        paper.b * (1 - pillBorderMix) + ink.b * pillBorderMix, 1.0)
    property real islandBorderMix: 0.16
    readonly property color islandBorder: liquidGlass ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(
        paper.r * (1 - islandBorderMix) + ink.r * islandBorderMix,
        paper.g * (1 - islandBorderMix) + ink.g * islandBorderMix,
        paper.b * (1 - islandBorderMix) + ink.b * islandBorderMix, 1.0)

    property bool styleBorder: true
    property bool styleShadow: false
    property bool styleFrost: false
    property bool styleRadiusSmall: false
    property bool styleHeightMin: false
    property bool styleIconLabels: false
    readonly property int pillRadius: liquidGlass ? 14 : glassMode ? 12 : styleRadiusSmall ? 6 : 12
    readonly property int pillH: styleHeightMin ? 20 : 24
    readonly property int pillBorderW: styleBorder && !frameOn ? 1 : 0
    readonly property int islandRadius: liquidGlass ? 18 : glassMode ? 16 : styleRadiusSmall ? 8 : 16
    readonly property int tileRadius: pillRadius - 2
    readonly property int v2ActionIconCellWidth: 22
    readonly property int v2IconGroupPadding: 5
    property real v2BarBorderMix: 0.22
    readonly property color v2BarBorder: Qt.rgba(
        paper.r * (1 - v2BarBorderMix) + ink.r * v2BarBorderMix,
        paper.g * (1 - v2BarBorderMix) + ink.g * v2BarBorderMix,
        paper.b * (1 - v2BarBorderMix) + ink.b * v2BarBorderMix, 1.0)
    readonly property color v2BarShadow: Qt.rgba(0, 0, 0, 0.46)
    property bool panelTooltipBorderEnabled: true
    property string barShellStyle: "full"
    property bool barBorderEnabled: true
    function barShellStyleValid(value: string): bool {
        return ["full", "fit", "dock", "notch"].indexOf(value) >= 0
    }
    readonly property int v2BarHeight: 33
    readonly property int v2NotchFrameThickness: 6
    readonly property int v2NotchFrameRadius: 14
    readonly property int panelRadius: liquidGlass ? 18 : glassMode ? 14 : 6
    readonly property int panelButtonRadius: liquidGlass ? 10 : glassMode ? 8 : 6
    readonly property color panelBorder: liquidGlass ? Qt.rgba(1, 1, 1, 0.14) : v2BarBorder
    readonly property int panelBorderW: 1
    readonly property color panelOuterBorderColor: panelTooltipBorderEnabled ? panelBorder : Qt.rgba(0, 0, 0, 0)
    readonly property int panelOuterBorderW: panelTooltipBorderEnabled ? panelBorderW : 0
    property real panelInsetX: 0
    function setPanelInsetX(x: real): void { if (isFinite(x) && x > 0) panelInsetX = x }

    property real panelInsetReveal: anchoredPanelVisible ? 1 : 0
    Behavior on panelInsetReveal {
        NumberAnimation {
            duration: theme.anchoredPanelVisible ? 160 : 120
            easing.type: theme.anchoredPanelVisible ? Easing.OutCubic : Easing.InCubic
        }
    }

    readonly property int wsPillPad: workspaceStyle === "numbers"
        ? Math.max(1, pillRadius - (styleRadiusSmall ? 5 : 10)) : 4
    readonly property color pillShadow: Qt.rgba(0, 0, 0, 0.55)
    property string lastAppliedName: ""

    // Legacy split booleans kept for ControlPanel compatibility
    property bool splitLeft: false
    property bool splitRight: false
    property bool splitArch: false
    property bool splitMon: false
    property bool splitNet: false
    property bool splitMprisL: false
    property int barAnim: 0
    property bool splitsSubVisible: false
    property bool wwSubVisible: false
    property bool _compactResetting: false

    function mergeAllSplits(): void {
        splitLeft = false; splitRight = false; splitArch = false
        splitMon = false; splitNet = false; splitMprisL = false
    }
    function saveSplits(): void { scheduleSettingsSave() }
    function saveWidgets(): void { scheduleSettingsSave() }
    function saveWidgetColors(): void { scheduleSettingsSave() }

    // Module enable flags
    property bool modStatus: true
    property bool modMemory: true
    property bool modCpu: true
    property bool modGpu: true
    property bool modCpuTemperature: true
    property bool modStorage: true
    property bool modVolume: true
    property bool modWeather: true
    property bool modNetwork: true
    property bool modPower: false
    property bool modBluetooth: false
    property bool modBrightness: true
    property bool modMedia: true
    property bool modQuick: true
    property bool modMpris: true
    property bool modAi: false
    property bool modGithub: true
    property bool hasBacklight: false
    property string networkMode: "none"
    property bool dotsUpdateAvail: false
    property int dotsUpdateCheckTick: 0

    // Per-widget compact modes
    property bool compactNetwork: false
    property bool compactBattery: false
    property bool compactBrightness: false
    property bool compactCpu: false
    property bool compactMemory: false
    property bool compactVolume: false
    property bool compactBluetooth: false
    property bool compactPower: false
    property bool compactMpris: false

    function resetCompactDisplayModes(): void {
        const changed = compactNetwork || compactBattery || compactBrightness || compactCpu
            || compactMemory || compactVolume || compactBluetooth || compactPower || compactMpris
        _compactResetting = true
        compactNetwork = false; compactBattery = false; compactBrightness = false
        compactCpu = false; compactMemory = false; compactVolume = false
        compactBluetooth = false; compactPower = false; compactMpris = false
        _compactResetting = false
        if (changed && _settingsReady) saveWidgets()
    }

    // Bar layout, workspace, motion, and launcher settings
    property string barMonitor: "DP-1"
    property string workspaceMode: "10"
    property string workspaceStyle: "default"
    property bool motionHover: true
    property bool motionSweep: true
    property bool motionDigits: true
    signal barPulse(string kind)
    property string barPosition: "top"
    property string barStyle: "rise"
    property bool styleDynamicIsland: true
    property string dockMode: "autohide"
    property string launcherLogoMode: "text"
    property string launcherLogoText: "nixos"
    property string launcherLogoIcon: "nix"
    property bool weatherImperial: false
    property bool clock12h: false
    property bool archBadgePackages: true
    property bool archBadgeThemes: true
    property bool archBadgeShell: true
    property bool trayBackground: false
    property bool trayCompact: false
    property bool trayRecolour: true
    property bool barFoldDetails: true
    property string trayIconSubsJson: "[]"
    property list<string> trayHiddenIcons: []

    // Settings persistence (~/.local/state/dots/shell/settings.json)
    readonly property string settingsPath: Quickshell.env("HOME") + "/.local/state/dots/shell/settings.json"
    property bool _settingsReady: false

    readonly property list<string> _boolKeys: [
        "modStatus", "modQuick", "modMemory", "modCpu", "modVolume", "modMpris",
        "modBrightness", "modAi", "modPower", "modBluetooth", "modNetwork", "modGithub",
        "modGpu", "modWeather", "modStorage", "modCpuTemperature",
        "compactNetwork", "compactBattery", "compactBrightness", "compactCpu",
        "compactMemory", "compactVolume", "compactBluetooth", "compactPower", "compactMpris",
        "archBadgePackages", "archBadgeThemes", "archBadgeShell",
        "trayBackground", "trayCompact", "trayRecolour", "barFoldDetails",
        "styleBorder", "styleShadow", "styleFrost", "styleRadiusSmall",
        "styleIconLabels", "styleDepth", "styleFrame", "popoutHover",
        "styleFrameEdge", "styleAutoHide", "styleDynamicIsland", "styleDeskClock", "styleDeskVisualiser",
        "motionHover", "motionSweep", "motionDigits", "weatherImperial", "clock12h",
        "splitArch", "splitMon", "splitMprisL", "splitNet"
    ]

    function _enumValid(key: string, v: string): bool {
        const enums = {
            workspaceMode: ["10", "5", "active"],
            dockMode: ["autohide", "floating", "always", "off"],
            workspaceStyle: ["default", "numbers", "magic", "comet", "segments", "occupancy", "icons", "kanji", "runes", "planets", "roman", "lunar"],
            barStyle: ["rise", "island"],
            barPosition: ["top", "bottom"],
            launcherLogoMode: ["text", "icon"]
        }
        return enums[key] !== undefined && enums[key].indexOf(v) >= 0
    }

    function _applyExtraSetting(key: string, v: var): void {
        if (_enumValid(key, String(v))) theme[key] = String(v)
        else if (key === "barMonitor" && typeof v === "string" && v !== "") barMonitor = v
        else if (key === "launcherLogoText" && launcherLogoTextValid(String(v))) launcherLogoText = String(v)
        else if (key === "launcherLogoIcon" && launcherLogoIconValid(String(v))) launcherLogoIcon = String(v)
        else if (key === "barColor" && typeof v === "string" && barColorValid(v)) barColor = normalizedPaletteId(v)
        else if (key === "barAnim" && Number.isInteger(v) && Number(v) >= 0 && Number(v) <= 14) barAnim = Number(v)
    }

    function applySettings(obj: var): void {
        if (!obj || typeof obj !== "object") return
        for (let i = 0; i < _boolKeys.length; i++) {
            const k = _boolKeys[i]
            if (typeof obj[k] === "boolean") theme[k] = obj[k]
        }
        const extras = ["workspaceMode", "dockMode", "workspaceStyle", "barStyle", "barPosition",
            "barMonitor", "launcherLogoMode", "launcherLogoText", "launcherLogoIcon", "barAnim", "barColor"]
        for (let j = 0; j < extras.length; j++) {
            if (extras[j] in obj) _applyExtraSetting(extras[j], obj[extras[j]])
        }
        if (Array.isArray(obj.trayHiddenIcons)) trayHiddenIcons = obj.trayHiddenIcons.filter(x => typeof x === "string")
        if (Array.isArray(obj.trayIconSubs)) trayIconSubsJson = JSON.stringify(obj.trayIconSubs)
        if (obj.widgetColorStyles && typeof obj.widgetColorStyles === "object") applyWidgetColorsJson(obj.widgetColorStyles)
    }

    function settingsSnapshot(): var {
        const out = { version: 1 }
        for (let i = 0; i < _boolKeys.length; i++) out[_boolKeys[i]] = theme[_boolKeys[i]]
        const extras = ["workspaceMode", "dockMode", "workspaceStyle", "barStyle", "barPosition",
            "barMonitor", "launcherLogoMode", "launcherLogoText", "launcherLogoIcon", "barAnim", "barColor"]
        for (let j = 0; j < extras.length; j++) out[extras[j]] = theme[extras[j]]
        out.trayHiddenIcons = Array.from(trayHiddenIcons)
        try { out.trayIconSubs = JSON.parse(trayIconSubsJson) } catch (e) { out.trayIconSubs = [] }
        out.widgetColorStyles = widgetColorsSnapshot()
        return out
    }

    function scheduleSettingsSave(): void { if (_settingsReady) settingsSaveDebounce.restart() }
    function _markSettingsReady(): void { _settingsReady = true }

    Timer {
        id: settingsSaveDebounce
        interval: 150
        onTriggered: settingsFile.setText(JSON.stringify(theme.settingsSnapshot(), null, 2) + "\n")
    }

    FileView {
        id: settingsFile
        path: theme.settingsPath
        atomicWrites: true
        printErrors: false
        onLoaded: {
            try { theme.applySettings(JSON.parse(settingsFile.text())) } catch (e) {}
            theme._markSettingsReady()
        }
        onLoadFailed: theme._markSettingsReady()
        onSaveFailed: error => console.warn("[settings] could not write " + theme.settingsPath + ": " + error)
    }

    Component.onCompleted: {
        const all = Array.from(_boolKeys).concat(["workspaceMode", "dockMode", "workspaceStyle", "barStyle",
            "barPosition", "barMonitor", "launcherLogoMode", "launcherLogoText", "launcherLogoIcon",
            "barAnim", "barColor", "trayHiddenIcons", "trayIconSubsJson"])
        for (let i = 0; i < all.length; i++) {
            const sig = theme[all[i] + "Changed"]
            if (sig) sig.connect(theme.scheduleSettingsSave)
        }
    }
}

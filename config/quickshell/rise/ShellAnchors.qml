pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Part of Theme: slot-aware panel X anchors, tooltip state, and Hyprland workspace dispatch.
ThemePalette {
    id: theme

    property real trayBarX: 10
    property real notifBarX: 0
    property real quickActionsBarX: 0
    property real volumeBarX: 0
    property real languageBarX: 0
    property real networkBarX: 0
    property real batteryBarX: 0
    property real memoryBarX: 0
    property real cpuBarX: 0
    property real aiBarX: 0
    property real githubBarX: 0
    property real workspaceBarX: 0
    property real bluetoothBarX: 0
    property real brightnessBarX: 0
    property real powerBarX: 0
    property real mprisBarX: 0
    property real weatherBarX: 0
    property real launcherBarX: 6
    property real calendarBarX: 0
    property real gpuBarX: 0
    property real thermalBarX: 0
    property real storageBarX: 0

    property int _anchorsRev: 0
    ListModel { id: anchorScreenModel }
    signal barAnchorsByScreenChanged()
    on_AnchorsRevChanged: barAnchorsByScreenChanged()

    function applyAnchor(name: string, x: real): void {
        const prop = name === "notif" ? "notifBarX" : name === "ai" ? "aiBarX"
            : name === "power" ? "powerBarX" : name === "thermal" ? "thermalBarX"
            : name + "BarX"
        if (theme[prop] !== undefined) theme[prop] = x
    }

    function _findAnchorScreen(screenName: string): int {
        for (let i = 0; i < anchorScreenModel.count; i++)
            if (anchorScreenModel.get(i).name === screenName) return i
        return -1
    }

    function applyActiveBarAnchors(): void {
        const idx = _findAnchorScreen(activePopupScreenName)
        if (idx < 0) return
        try {
            const anchors = JSON.parse(anchorScreenModel.get(idx).data)
            for (const name in anchors) applyAnchor(name, anchors[name])
        } catch (e) {}
    }

    function publishBarAnchors(screenName: string, anchors: var): void {
        if (!screenName || !anchors) return
        const idx = _findAnchorScreen(screenName)
        const data = JSON.stringify(anchors)
        if (idx >= 0) anchorScreenModel.setProperty(idx, "data", data)
        else anchorScreenModel.append({ name: screenName, data: data })
        _anchorsRev++
        if (screenName === activePopupScreenName) applyActiveBarAnchors()
    }

    function setPanelAnchor(name: string, x: real, screenName: string): void {
        const target = screenName || activePopupScreenName
        if (target) {
            const idx = _findAnchorScreen(target)
            let cur = {}
            if (idx >= 0) { try { cur = JSON.parse(anchorScreenModel.get(idx).data) } catch (e) {} }
            cur[name] = x
            publishBarAnchors(target, cur)
            return
        }
        applyAnchor(name, x)
    }

    // Tooltip state
    property string tooltipText: ""
    property real tooltipX: 0
    property real tooltipY: 0
    property real tooltipTopY: 0
    property real tooltipBottomY: 0
    property bool tooltipShown: false
    property Item tooltipOwner: null

    function showTooltip(text: string, x: real, topY: real, bottomY: real, owner: Item): void {
        if (!text) return
        tooltipText = text; tooltipX = x; tooltipTopY = topY; tooltipBottomY = bottomY
        tooltipY = (topY + bottomY) / 2; tooltipOwner = owner || null; tooltipShown = true
    }

    function hideTooltip(owner: QtObject): void {
        if (owner === undefined || owner === null || tooltipOwner === owner) {
            tooltipShown = false; tooltipOwner = null
        }
    }

    Connections {
        target: theme.tooltipOwner
        ignoreUnknownSignals: true
        function onVisibleChanged(): void {
            if (theme.tooltipOwner && !theme.tooltipOwner.visible) {
                theme.tooltipShown = false; theme.tooltipOwner = null
            }
        }
    }

    // Hyprland workspace dispatch (Lua vs classic)
    property bool hyprUsesLua: false
    Process {
        id: hyprDispatchProbe
        stdinEnabled: false
        command: ["bash", "-c", "[ \"$(hyprctl eval 'return 1' 2>&1)\" = ok ] && echo lua || echo classic"]
        running: true
        stdout: StdioCollector { onStreamFinished: theme.hyprUsesLua = (this.text.trim() === "lua") }
    }

    function gotoWorkspace(id: int): void {
        Hyprland.dispatch(hyprUsesLua ? "hl.dsp.focus({ workspace = " + id + " })" : "workspace " + id)
    }
    function _windowSelector(address: string): string {
        const hex = String(address || "").replace(/^0x/i, "")
        return /^[0-9a-fA-F]+$/.test(hex) ? ("address:0x" + hex) : ""
    }
    function moveWindowToWorkspace(address: string, targetWs: string, follow: bool): void {
        const sel = _windowSelector(address)
        if (!sel) return
        const isSpecial = String(targetWs).indexOf("special:") === 0
        if (hyprUsesLua) {
            const wsExpr = isSpecial ? ("\"" + targetWs + "\"") : String(Number(targetWs))
            Hyprland.dispatch("hl.dsp.window.move({ window = \"" + sel + "\", workspace = " + wsExpr + ", follow = " + (follow ? "true" : "false") + " })")
        } else {
            Hyprland.dispatch((follow ? "movetoworkspace " : "movetoworkspacesilent ") + targetWs + "," + sel)
        }
    }
    function minimizeWindow(address: string): void { moveWindowToWorkspace(address, "special:minimized", false) }
    function restoreWindow(address: string, workspaceId: int): void {
        const ws = workspaceId || (Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1)
        moveWindowToWorkspace(address, String(ws), false)
    }
}

pragma ComponentBehavior: Bound

import QtQuick

// One morphing popout box per shell driven by Theme.activePanel.
Item {
    id: m
    required property QtObject root

    visible: false
    width: 0
    height: 0

    readonly property list<string> hosted: [
        "volume", "network", "bluetooth", "battery", "brightness", "mpris",
        "weather", "calendar", "cpu", "memory", "gpu", "thermals", "storage",
        "powerProfile", "language", "aiUsage", "github", "tray", "trayMenu",
        "workspace", "tailscale", "worldClock", "reminder", "layout"
    ]
    function hosts(tag: string): bool { return hosted.indexOf(tag) >= 0 }

    readonly property string current: hosts(root.activePanel) ? root.activePanel : ""
    readonly property bool open: current !== ""
    property string last: ""
    onCurrentChanged: {
        if (current !== "") last = current
        else closeTimer.stop()
    }

    // Natural card sizes & widget anchor centers stored in ListModels (zero property var).
    ListModel { id: sizeModel }
    ListModel { id: itemModel }
    property int sizeRev: 0
    property int anchorRev: 0

    function _findRow(model: ListModel, key: string): int {
        for (let i = 0; i < model.count; i++)
            if (model.get(i).key === key) return i
        return -1
    }

    function setSize(tag: string, w: real, h: real): void {
        const idx = _findRow(sizeModel, tag)
        if (idx >= 0) {
            const cur = sizeModel.get(idx)
            if (cur.w === w && cur.h === h) return
            sizeModel.set(idx, { key: tag, w: w, h: h })
        } else {
            sizeModel.append({ key: tag, w: w, h: h })
        }
        sizeRev++
    }

    function _sizeFor(tag: string, field: string): real {
        void(sizeRev)
        const idx = _findRow(sizeModel, tag)
        return idx >= 0 ? sizeModel.get(idx)[field] : 0
    }

    readonly property int barBottom: 35
    readonly property int gap: 8
    readonly property int edgeMargin: 6
    readonly property bool barOnTop: root.barPosition !== "bottom"
    readonly property real screenW: root.activePopupScreen ? root.activePopupScreen.width : 0
    readonly property real screenH: root.activePopupScreen ? root.activePopupScreen.height : 0

    function measure(item: Item): real {
        try { return item ? item.mapToItem(null, item.width / 2, 0).x : 0 } catch (e) { return 0 }
    }

    function refreshX(): void {
        for (let i = 0; i < itemModel.count; i++) {
            const row = itemModel.get(i)
            const x = measure(row.ref)
            if (x > 0) itemModel.setProperty(i, "xPos", x)
        }
        anchorRev++
    }

    Connections {
        target: m.root
        function onBarAnchorsByScreenChanged(): void { m.refreshX() }
    }

    function _anchorFor(tag: string): real {
        void(anchorRev)
        const idx = _findRow(itemModel, tag)
        return idx >= 0 ? itemModel.get(idx).xPos : 0
    }

    property real anchorX: 0
    readonly property real liveAnchorX: _anchorFor(current) > 0 ? _anchorFor(current) : root.activePanelCaretX
    onLiveAnchorXChanged: if (open && liveAnchorX > 0) anchorX = liveAnchorX
    onOpenChanged: if (open && liveAnchorX > 0) anchorX = liveAnchorX

    property real offset: open ? 0 : 1
    Behavior on offset { Anim { kind: m.open ? "spatial" : "exit" } }
    readonly property bool shown: offset < 1
    onShownChanged: if (!shown && !open) hoverMode = false

    property real boxW: _sizeFor(last, "w")
    property real boxH: _sizeFor(last, "h")
    property real centerX: anchorX
    Behavior on boxW    { enabled: m.shown; Anim { kind: "spatial" } }
    Behavior on boxH    { enabled: m.shown; Anim { kind: "spatial" } }
    Behavior on centerX { enabled: m.shown; Anim { kind: "spatial" } }

    readonly property real boxX: Math.round(Math.max(edgeMargin,
        Math.min(centerX - boxW / 2, screenW - boxW - edgeMargin)))
    readonly property real visibleH: Math.max(0, boxH * (1 - offset))
    readonly property real boxY: barOnTop ? barBottom + gap : screenH - barBottom - gap - visibleH

    Item {
        id: blobCard
        x: m.boxX
        y: m.boxY
        width: m.boxW
        height: m.visibleH
        property real radius: m.root.pillRadius
    }
    FrameCard {
        root: m.root
        card: blobCard
        reveal: m.open || m.shown ? 1 : 0
    }

    property bool hoverMode: false
    property bool hoverEnabled: root.popoutHover

    function noteItem(tag: string, item: Item): void {
        if (!item) return
        const x = measure(item)
        const idx = _findRow(itemModel, tag)
        if (idx >= 0) itemModel.set(idx, { key: tag, ref: item, xPos: x > 0 ? x : itemModel.get(idx).xPos })
        else itemModel.append({ key: tag, ref: item, xPos: x })
        anchorRev++
    }

    function hoverOpen(tag: string, item: Item, force: bool): void {
        if ((!hoverEnabled && !force) || !hosts(tag)) return
        if (item) noteItem(tag, item)
        if (open && !hoverMode) return
        closeTimer.stop()
        hoverMode = true
        if (!root.isPanelOpen(tag)) root.openPanel(tag, "")
    }

    function hoverLeave(): void {
        if (hoverMode) closeTimer.restart()
    }

    function boxHovered(hovered: bool): void {
        if (!hoverMode) return
        if (hovered) closeTimer.stop()
        else closeTimer.restart()
    }

    function click(tag: string): void {
        closeTimer.stop()
        if (root.isPanelOpen(tag) && hoverMode) { hoverMode = false; return }
        hoverMode = false
        root.togglePanel(tag, "")
    }

    function pin(): void {
        if (!open || !hoverMode) return
        closeTimer.stop()
        hoverMode = false
    }

    function _resolveName(name: string): string {
        const aliases = {
            media: "mpris", power: "powerProfile", ai: "aiUsage",
            workspaces: "workspace", worldclock: "worldClock", reminders: "reminder"
        }
        return aliases[name] || name
    }

    function command(action: string, name: string): void {
        if (action === "close") { if (current !== "") root.closePopups(); return }
        const tag = _resolveName(name)
        if (!hosts(tag)) return
        if (!open) root.activateFocusedPopupScreen()
        if (action === "hover") {
            hoverOpen(tag, null, true)
        } else if (!root.isPanelOpen(tag) || hoverMode) {
            if (root.isPanelOpen(tag)) hoverMode = false
            else click(tag)
        }
    }

    Timer {
        id: closeTimer
        interval: 160
        onTriggered: if (m.hoverMode && m.current !== "") m.root.closePopups()
    }
}

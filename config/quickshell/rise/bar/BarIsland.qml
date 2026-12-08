pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../modules"

// The bar island: region rows, split state + persistence, narrow-stage auto-compact,
// section pills, sweep pulses, and slot-aware panel anchors.
Item {
    id: island
    required property QtObject barSlot
    required property QtObject reg

    property alias leftRowItem: leftRowItem; property alias centerRowItem: centerRowItem; property alias rightRowItem: rightRowItem
    property alias leftModel: leftModel; property alias centerModel: centerModel; property alias rightModel: rightModel

    anchors.verticalCenter: undefined
    width: barSlot.shellTargetWidth
    x: Math.round((parent.width - width) / 2)
    Behavior on width { Anim { kind: "size"; ms: 250 } }
    Behavior on x { Anim { kind: "size"; ms: 250 } }
    height: 32
    y: barSlot.root.barPosition === "bottom"
        ? (parent.height - height - 3 + (1 - barSlot.shownAmount) * 14)
        : 3 - (1 - barSlot.shownAmount) * 14
    opacity: Math.max(0, Math.min(1, barSlot.shownAmount))
    visible: opacity > 0.01
    z: 2
    focus: barSlot.root.barUnlocked
    Keys.onEscapePressed: barSlot.root.barUnlocked = false

    // edit-mode frame around the bar while unlocked
    Rectangle {
        anchors.fill: parent; anchors.margins: -3
        radius: (island.barSlot.compactShell ? island.barSlot.shellRadius : island.barSlot.root.islandRadius) + 2
        color: "transparent"; border.color: island.barSlot.accent
        border.width: island.barSlot.root.barUnlocked ? 1 : 0; z: 40
        SequentialAnimation on opacity {
            running: island.barSlot.root.barUnlocked; loops: Animation.Infinite
            NumberAnimation { from: 1.0; to: 0.45; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.45; to: 1.0; duration: 900; easing.type: Easing.InOutSine }
        }
    }

    // DOUBLE-click empty bar area → unlock
    MouseArea { anchors.fill: parent; z: -1; onDoubleClicked: island.barSlot.root.barUnlocked = true }

    // ── split state ──
    property variant leftSplits: [false, false, false, false, false, false]
    property variant rightSplits: [false, false, false, false, false, false, false, false, false]
    property variant boundarySplits: [false, false]

    readonly property real lcBoundaryX: leftRowItem.x + leftRowItem.width + 9
    readonly property real crBoundaryX: rightRowItem.x - 9

    // ── G8 collision handling ──
    readonly property int centerGap: 12
    readonly property int rowMargin: 4
    readonly property real centerAvail: rightRowItem.x - (leftRowItem.x + leftRowItem.width) - 2 * centerGap
    readonly property real idealCenterX: Math.round((width - centerRowItem.width) / 2)
    readonly property real minCenterX: Math.round(leftRowItem.x + leftRowItem.width + centerGap)
    readonly property real maxCenterX: Math.round(rightRowItem.x - centerGap - centerRowItem.width)
    readonly property real centerTargetX: maxCenterX < minCenterX
        ? Math.max(4, Math.min(idealCenterX, width - centerRowItem.width - 4))
        : Math.max(minCenterX, Math.min(idealCenterX, maxCenterX))

    // ── side-row auto-compact (portrait/narrow) ──
    property int narrowStage: 0            // 0 normal · 1 compact · 2 portrait · 3 emergency
    property real g8FloorWidth: 80
    function groupVisibleAtStage(gid, stage) {
        if (gid === "G8" || stage <= 0) return true
        if (stage === 1) return ["G7", "G9", "G10", "G18"].indexOf(gid) < 0
        if (stage === 2) return ["G4", "G5", "G7", "G9", "G10", "G18"].indexOf(gid) < 0
        return ["G1", "G2", "G6", "G8", "G11", "G14"].indexOf(gid) >= 0
    }
    function sideNaturalWidth(row, stage) {
        var sum = 0, n = 0
        for (var k = 0; k < row.rep.count; k++) {
            var it = row.rep.itemAt(k)
            if (!it || !it.hasContent || !groupVisibleAtStage(it.gid, stage)) continue
            sum += it.budgetSlotWidth; n++
        }
        return sum + Math.max(0, n - 1) * row.spacing
    }
    function narrowCandidateWidth(stage) {
        return sideNaturalWidth(leftRowItem, stage) + sideNaturalWidth(rightRowItem, stage) + g8FloorWidth + 2 * centerGap + 2 * rowMargin
    }
    function _downshiftStage(s, w) {
        if (s === 0 && narrowCandidateWidth(0) + 24 > w) s = 1
        if (s === 1 && narrowCandidateWidth(1) + 24 > w) s = 2
        if (s === 2 && narrowCandidateWidth(2) + 24 > w) s = 3
        return s
    }
    function _upshiftStage(s, w) {
        if (s === 3 && narrowCandidateWidth(2) + 48 <= w) s = 2
        if (s === 2 && narrowCandidateWidth(1) + 48 <= w) s = 1
        if (s === 1 && narrowCandidateWidth(0) + 48 <= w) s = 0
        return s
    }
    function updateNarrowStage() {
        var w = island.width
        if (w < 1) return
        var s = _upshiftStage(_downshiftStage(narrowStage, w), w)
        if (s !== narrowStage) narrowStage = s
    }
    function scheduleNarrowUpdate() { narrowTimer.restart() }
    Timer { id: narrowTimer; interval: 80; repeat: false; onTriggered: island.updateNarrowStage() }
    onWidthChanged: scheduleNarrowUpdate()
    onG8FloorWidthChanged: scheduleNarrowUpdate()

    // ── split persistence ──
    readonly property string splitCachePath: Quickshell.env("HOME") + "/.cache/quickshell_barsplits"
    property bool _splitsLoaded: false
    function _b2s(a) { return a.map(function (b) { return b ? "1" : "0" }).join("") }
    function _s2b(s, n) { var a = []; for (var i = 0; i < n; i++) a.push(s.charAt(i) === "1"); return a }
    function serializeSplits() { return _b2s(leftSplits) + "|" + _b2s(rightSplits) + "|" + _b2s(boundarySplits) }
    function applySplits(str) {
        var p = str.split("|")
        if (p.length !== 3) return
        if (p[0].length === leftSplits.length) leftSplits = _s2b(p[0], leftSplits.length)
        if (p[1].length === rightSplits.length) rightSplits = _s2b(p[1], rightSplits.length)
        if (p[2].length === boundarySplits.length) boundarySplits = _s2b(p[2], boundarySplits.length)
    }
    function saveSplits() {
        var serialized = serializeSplits()
        splitSaveProc.command = ["bash", "-c",
            "d=$(dirname \"$2\"); mkdir -p \"$d\" && tmp=$(mktemp \"$d/.splits.XXXXXX\") && printf '%s' \"$1\" > \"$tmp\" && mv -f \"$tmp\" \"$2\" || { rm -f \"${tmp:-}\"; exit 1; }",
            "_", serialized, splitCachePath]
        splitSaveProc.running = false; splitSaveProc.running = true
        if (!barSlot.root._barLayoutSyncing) barSlot.root.syncBarSplits(barSlot.screenName, serialized)
    }
    onLeftSplitsChanged: if (_splitsLoaded) saveSplits()
    onRightSplitsChanged: if (_splitsLoaded) saveSplits()
    onBoundarySplitsChanged: if (_splitsLoaded) saveSplits()
    Process { id: splitSaveProc }
    Process {
        id: splitLoadProc
        command: ["cat", island.splitCachePath]; running: true
        stdout: StdioCollector {
            onStreamFinished: { var t = this.text.trim(); if (t.length > 0) island.applySplits(t); island._splitsLoaded = true }
        }
    }

    function gapInterval(rep, i) {
        var a = rep.itemAt(i)
        if (!a || !a.hasContent || !a.autoShown) return null
        var b = null
        for (var k = i + 1; k < rep.count; k++) {
            var it = rep.itemAt(k)
            if (it && it.hasContent && it.autoShown) { b = it; break }
        }
        if (!b) return null
        var aR = a.mapToItem(island, a.width - a.grow, 0).x + 4
        var bL = b.mapToItem(island, 0, 0).x - 4
        return (bL > aR) ? [aR, bL] : null
    }
    function _collectRegionCuts(cuts, splits, rep) {
        for (var i = 0; i < splits.length; i++) {
            if (!splits[i]) continue
            var ci = gapInterval(rep, i)
            if (ci) cuts.push(ci)
        }
    }
    function _pushCut(cuts, l, r) { if (r > l) cuts.push([l, r]) }
    function _collectBoundaryCuts(cuts) {
        var rEnd = rightRowItem.width < 1 ? island.width : rightRowItem.x - 4
        if (boundarySplits[0] && boundarySplits[1] && centerRowItem.width < 1) {
            _pushCut(cuts, leftRowItem.x + leftRowItem.width + 4, rEnd)
            return
        }
        if (boundarySplits[0]) _pushCut(cuts, leftRowItem.x + leftRowItem.width + 4, centerRowItem.x - 4)
        if (boundarySplits[1]) _pushCut(cuts, centerRowItem.x + centerRowItem.width + 4, rEnd)
    }
    function computeRuns() {
        var cuts = []
        _collectRegionCuts(cuts, leftSplits, leftRowItem.rep)
        _collectRegionCuts(cuts, rightSplits, rightRowItem.rep)
        _collectBoundaryCuts(cuts)
        cuts.sort(function (a, b) { return a[0] - b[0] })
        var runs = [], start = 0
        for (var k = 0; k < cuts.length; k++) {
            if (cuts[k][0] > start) runs.push({ x: start, w: cuts[k][0] - start })
            if (cuts[k][1] > start) start = cuts[k][1]
        }
        if (island.width > start) runs.push({ x: start, w: island.width - start })
        return runs
    }
    readonly property variant runs: {
        void(leftSplits); void(rightSplits); void(boundarySplits)
        void(leftRowItem.width); void(rightRowItem.width); void(centerRowItem.width); void(island.width)
        void(centerRowItem.x)
        return computeRuns()
    }

    readonly property bool frameSplit: barSlot.root.frameOn && island.runs.length > 1
    Repeater {
        model: island.runs
        delegate: Rectangle {
            required property variant modelData
            x: modelData.x; width: Math.max(0, modelData.w); height: island.height
            radius: island.barSlot.root.islandRadius
            color: !island.barSlot.root.frameOn ? island.barSlot.root.barBg
                 : island.frameSplit ? island.barSlot.root.frameRunFill : "transparent"
            border.color: island.frameSplit ? island.barSlot.root.frameRunBorder : island.barSlot.root.islandBorder
            border.width: !island.barSlot.root.frameOn ? island.barSlot.root.pillBorderW : island.frameSplit ? 1 : 0
            PillShadow { theme: island.barSlot.root; visible: island.barSlot.root.styleShadow && !island.barSlot.root.frameOn }
        }
    }
    Repeater {
        model: island.runs
        delegate: BarSweep {
            id: runSweep
            required property variant modelData
            theme: island.barSlot.root
            x: runSweep.modelData.x; y: 0; width: Math.max(0, runSweep.modelData.w); height: island.height
            radius: island.barSlot.root.islandRadius; z: 1
            Connections {
                target: island.barSlot.root
                function onBarPulse(kind) { if (island.barSlot.root.motionSweep && kind !== "") runSweep.run() }
            }
        }
    }

    // ── region models (physical L→R order) ──
    ListModel {
        id: leftModel
        ListElement { gid: "G1" } ListElement { gid: "G2" } ListElement { gid: "G3" }
        ListElement { gid: "G4" } ListElement { gid: "G5" } ListElement { gid: "G6" }
        ListElement { gid: "G7" }
    }
    ListModel { id: centerModel; ListElement { gid: "G8" } }
    ListModel {
        id: rightModel
        ListElement { gid: "G9" }  ListElement { gid: "G10" } ListElement { gid: "G11" }
        ListElement { gid: "G14" } ListElement { gid: "G12" } ListElement { gid: "G13" }
        ListElement { gid: "G15" } ListElement { gid: "G16" } ListElement { gid: "G17" }
        ListElement { gid: "G18" }
    }

    BarSlotRow {
        id: leftRowItem
        anchors { left: parent.left; leftMargin: island.rowMargin; verticalCenter: parent.verticalCenter }
        barSlot: island.barSlot; island: island; reg: island.reg
        rmodel: leftModel; splitsArr: island.leftSplits
        toggleGap: function (i) { var a = island.leftSplits.slice(); a[i] = !a[i]; island.leftSplits = a }
    }
    BarSlotRow {
        id: centerRowItem
        anchors.verticalCenter: parent.verticalCenter
        x: island.centerTargetX
        Behavior on x { Anim { kind: "size"; ms: 250 } }
        barSlot: island.barSlot; island: island; reg: island.reg
        rmodel: centerModel
    }
    BarSlotRow {
        id: rightRowItem
        anchors { right: parent.right; rightMargin: island.rowMargin; verticalCenter: parent.verticalCenter }
        barSlot: island.barSlot; island: island; reg: island.reg
        rmodel: rightModel; splitsArr: island.rightSplits
        toggleGap: function (i) { var a = island.rightSplits.slice(); a[i] = !a[i]; island.rightSplits = a }
    }

    // ── slot-aware panel X positions ──
    function _groupXInRow(row, gid, frac) {
        var rep = row.rep
        if (!rep) return -1
        for (var k = 0; k < rep.count; k++) {
            var it = rep.itemAt(k)
            if (it && it.gid === gid) return island.x + row.x + it.x + it.width * frac
        }
        return -1
    }
    function groupX(gid, frac) {
        var rows = [leftRowItem, centerRowItem, rightRowItem]
        for (var r = 0; r < rows.length; r++) {
            var gx = _groupXInRow(rows[r], gid, frac)
            if (gx >= 0) return gx
        }
        return 0
    }

    readonly property string panelScreenName: barSlot.screen ? barSlot.screen.name : ""
    readonly property variant panelAnchors: {
        void(island.width); void(island.x)
        void(leftRowItem.x); void(centerRowItem.x); void(rightRowItem.x)
        void(leftRowItem.width); void(centerRowItem.width); void(rightRowItem.width)
        return {
            tray: island.groupX("G3", 0.0), notif: island.groupX("G3", 0.0),
            quickActions: island.groupX("G10", 0.5), volume: island.groupX("G6", 0.5),
            language: island.groupX("G3", 0.0), network: island.groupX("G11", 0.5),
            battery: island.groupX("G12", 0.5), memory: island.groupX("G4", 0.5),
            cpu: island.groupX("G5", 0.5), gpu: island.groupX("G12", 0.5),
            thermal: island.groupX("G16", 0.5), storage: island.groupX("G17", 0.5),
            ai: island.groupX("G7", 0.5), github: island.groupX("G18", 0.5),
            workspace: island.groupX("G2", 0.5), arch: island.groupX("G3", 0.5),
            bluetooth: island.groupX("G15", 0.5), brightness: island.groupX("G13", 0.5),
            power: island.groupX("G14", 0.5), mpris: island.groupX("G9", 0.5),
            weather: island.groupX("G8", 0.5), launcher: island.groupX("G1", 0.5)
        }
    }
    onPanelAnchorsChanged: barSlot.root.publishBarAnchors(panelScreenName, panelAnchors)
    Component.onCompleted: barSlot.root.publishBarAnchors(panelScreenName, panelAnchors)

    component BoundaryMarker: Item {
        id: bm
        property real bx
        property bool splitOn
        property variant toggleFn
        visible: bx > 0; x: bx - width / 2; width: 14; height: island.height; z: 30
        Text {
            anchors.centerIn: parent
            text: bm.splitOn ? "│" : "•"
            color: bm.splitOn ? island.barSlot.root.seal : island.barSlot.root.sumi
            font.pixelSize: 10; font.family: island.barSlot.root.mono
            opacity: bMa.containsMouse ? 0.9 : 0.0
            Behavior on opacity { Anim { kind: "effects"; ms: 120 } }
        }
        MouseArea {
            id: bMa
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: if (bm.toggleFn) bm.toggleFn()
        }
    }
    BoundaryMarker {
        bx: island.lcBoundaryX; splitOn: island.boundarySplits[0]
        toggleFn: function () { var a = island.boundarySplits.slice(); a[0] = !a[0]; island.boundarySplits = a }
    }
    BoundaryMarker {
        bx: island.crBoundaryX; splitOn: island.boundarySplits[1]
        toggleFn: function () { var a = island.boundarySplits.slice(); a[1] = !a[1]; island.boundarySplits = a }
    }
}

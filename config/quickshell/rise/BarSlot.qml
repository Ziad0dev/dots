pragma ComponentBehavior: Bound

// BarSlot — slot-based bar with unlock/drag-drop, order persistence, auto-hide,
// and slot-aware panel anchors. Subcomponents live under bar/.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland
import "modules"
import "bar"

PanelWindow {
    id: barSlot
    visible: barSlot.root.barStyle === "rise"
    required property QtObject root
    readonly property string screenName: barSlot.screen ? barSlot.screen.name : ""
    readonly property bool compactShell: barSlot.root.barShellStyle !== "full"
    readonly property int shellOuterMargin: 5
    readonly property int shellRadius: barSlot.root.barShellStyle === "dock"
        ? 8
        : barSlot.root.barShellStyle === "notch" ? 0 : barSlot.root.panelRadius
    readonly property real fitNaturalWidth:
        island.leftRowItem.implicitWidth + island.centerRowItem.implicitWidth + island.rightRowItem.implicitWidth
        + 6 * island.rowMargin
    readonly property real shellTargetWidth: compactShell
        ? Math.max(80, Math.min(barSlot.width - 2 * shellOuterMargin, fitNaturalWidth))
        : barSlot.width - 2 * shellOuterMargin

    color: "transparent"
    anchors {
        left: true; right: true
        top: barSlot.root.barPosition === "top"
        bottom: barSlot.root.barPosition === "bottom"
    }
    readonly property int stripHeight: 48
    implicitHeight: barSlot.root.barUnlocked && barSlot.screen ? barSlot.screen.height : stripHeight
    exclusionMode: barSlot.root.frameOn || barSlot.autoHide ? ExclusionMode.Ignore : ExclusionMode.Normal
    exclusiveZone: 38
    mask: Region {
        x: 0
        y: barSlot.root.barUnlocked ? 0
           : (barSlot.root.barPosition === "bottom" ? barSlot.height - barSlot.inputBand : 0)
        width: barSlot.width
        height: barSlot.root.barUnlocked ? barSlot.height : barSlot.inputBand
    }
    WlrLayershell.keyboardFocus: barSlot.root.barUnlocked ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    HoverHandler {
        onHoveredChanged: if (hovered && !barSlot.root.anyPopupVisible) barSlot.root.activatePopupScreen(barSlot.screen)
    }

    IdleInhibitor { window: barSlot; enabled: barSlot.root.idleInhibited }

    Connections {
        target: barSlot.root
        function onBarUnlockedChanged() {
            if (!barSlot.root.barUnlocked && barSlot.dragging) barSlot.cancelDrag()
        }
    }

    readonly property color accent: barSlot.root.seal

    // ── auto-hide (STYLE → Auto-hide) ──
    readonly property bool autoHide: barSlot.root.styleAutoHide
    readonly property bool barOnTop: barSlot.root.barPosition !== "bottom"
    property bool pointerOnBar: false
    readonly property bool barShown: !autoHide || (pointerOnBar && !barSlot.root.styleDynamicIsland)
        || barSlot.root.anyPopupVisible || barSlot.root.anchoredPanelVisible
        || barSlot.root.barUnlocked
    readonly property QtObject hyprMonitor: Hyprland.monitorFor(barSlot.screen)
    readonly property bool underFullscreen: (!!hyprMonitor && !!hyprMonitor.activeWorkspace
        && hyprMonitor.activeWorkspace.hasFullscreen)
        || barSlot.root.anyPopupVisible || barSlot.root.barUnlocked
    readonly property real shownAmount: barShown ? 1 : 0
    readonly property int hiddenBand: barSlot.root.frameOn ? barSlot.root.frameThickness : 3
    readonly property real bandHeight: hiddenBand + (35 - hiddenBand) * Math.min(1, shownAmount)
    readonly property int inputBand: barShown ? 35 : hiddenBand + 2

    Item {
        x: 0; width: barSlot.width; height: barSlot.inputBand
        y: barSlot.barOnTop ? 0 : barSlot.height - height
        HoverHandler {
            onHoveredChanged: {
                if (hovered) { barHideDelay.stop(); barSlot.pointerOnBar = true }
                else barHideDelay.restart()
            }
        }
    }
    Timer { id: barHideDelay; interval: 1500; onTriggered: barSlot.pointerOnBar = false }

    FrameWindow {
        root: barSlot.root
        bar: barSlot
        screen: barSlot.screen
    }

    // dim backdrop while unlocked; click empty → lock
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: barSlot.root.barUnlocked ? 0.4 : 0.0
        visible: opacity > 0.001
        z: 1
        Behavior on opacity { Anim { kind: "effects"; ms: 180 } }
        MouseArea {
            anchors.fill: parent
            enabled: barSlot.root.barUnlocked
            onClicked: barSlot.root.barUnlocked = false
        }
    }

    // ── unlock drag & drop ──
    property bool dragging: false
    property bool dragActive: false
    property Item dragItem: null
    property ListModel srcModel: null
    property int srcIndex: -1
    property ListModel dropModel: null
    property int dropIndex: -1
    property real ghostW: 0
    property real ghostH: 0
    property real ghostHomeX: 0
    property real ghostHomeY: 0
    property real ghostX: 0
    property real ghostY: 0

    function beginDrag(item, hx, hy, w, h, sm, si) {
        dragItem = item; ghostW = w; ghostH = h; ghostHomeX = hx; ghostHomeY = hy
        ghostX = hx; ghostY = hy; srcModel = sm; srcIndex = si
        dropModel = null; dropIndex = -1; dragActive = true; dragging = true
    }
    function _hitInRow(row, wx, wy) {
        var rep = row.rep
        for (var k = 0; k < rep.count; k++) {
            var it = rep.itemAt(k)
            if (!it || !it.visible || !it.autoShown) continue
            var p = it.mapToItem(null, 0, 0)
            if (wx >= p.x && wx <= p.x + it.width && wy >= p.y && wy <= p.y + it.height)
                return { model: row.rmodel, index: k }
        }
        return null
    }
    function slotAt(wx, wy) {
        var rows = [island.leftRowItem, island.centerRowItem, island.rightRowItem]
        for (var r = 0; r < rows.length; r++) {
            var hit = _hitInRow(rows[r], wx, wy)
            if (hit) return hit
        }
        return null
    }
    function moveDrag(wx, wy) {
        ghostX = wx - ghostW / 2; ghostY = wy - ghostH / 2
        var hit = slotAt(wx, wy)
        dropModel = hit ? hit.model : null
        dropIndex = hit ? hit.index : -1
    }
    function endDrag() {
        dragActive = false
        var swapped = false
        if (dropModel && dropIndex >= 0 && !(dropModel === srcModel && dropIndex === srcIndex)) {
            var sg = srcModel.get(srcIndex).gid, tg = dropModel.get(dropIndex).gid
            srcModel.setProperty(srcIndex, "gid", tg)
            dropModel.setProperty(dropIndex, "gid", sg)
            swapped = true
        }
        dropModel = null; dropIndex = -1
        if (swapped) { if (_orderLoaded) saveOrder(); dragging = false }
        else { ghostX = ghostHomeX; ghostY = ghostHomeY; snapTimer.restart() }
    }
    Timer { id: snapTimer; interval: 240; onTriggered: barSlot.dragging = false }
    function cancelDrag() {
        snapTimer.stop()
        dragActive = false; dragging = false; dragItem = null
        dropModel = null; dropIndex = -1
    }

    // ── order persistence ──
    readonly property string orderCachePath: Quickshell.env("HOME") + "/.cache/quickshell_barorder"
    property bool _orderLoaded: false
    function gidsOf(m) { var a = []; for (var i = 0; i < m.count; i++) a.push(m.get(i).gid); return a }
    function serializeOrder() {
        return gidsOf(island.leftModel).join(",") + "|"
            + gidsOf(island.centerModel).join(",") + "|"
            + gidsOf(island.rightModel).join(",")
    }
    function applyTo(m, gids) {
        if (gids.length !== m.count) return
        for (var i = 0; i < m.count; i++) if (reg.registry[gids[i]]) m.setProperty(i, "gid", gids[i])
    }
    function _validPermutation(all) {
        var seen = {}
        for (var i = 0; i < all.length; i++) {
            if (!reg.registry[all[i]] || seen[all[i]]) return false
            seen[all[i]] = true
        }
        return Object.keys(seen).length === Object.keys(reg.registry).length
    }
    function applyOrder(str) {
        var parts = str.split("|")
        if (parts.length !== 3) return
        var l = parts[0].split(","), c = parts[1].split(","), r = parts[2].split(",")
        var sizesOk = l.length === island.leftModel.count
            && c.length === island.centerModel.count
            && r.length === island.rightModel.count
        if (!sizesOk || !_validPermutation(l.concat(c, r))) return
        applyTo(island.leftModel, l)
        applyTo(island.centerModel, c)
        applyTo(island.rightModel, r)
    }
    function saveOrder() {
        var serialized = serializeOrder()
        orderSaveProc.command = ["bash", "-c",
            "d=$(dirname \"$2\"); mkdir -p \"$d\" && tmp=$(mktemp \"$d/.order.XXXXXX\") && printf '%s' \"$1\" > \"$tmp\" && mv -f \"$tmp\" \"$2\" || { rm -f \"${tmp:-}\"; exit 1; }",
            "_", serialized, orderCachePath]
        orderSaveProc.running = false; orderSaveProc.running = true
        if (!barSlot.root._barLayoutSyncing) barSlot.root.syncBarOrder(barSlot.screenName, serialized)
    }
    Process { id: orderSaveProc }
    Process {
        id: orderLoadProc
        command: ["cat", barSlot.orderCachePath]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var t = this.text.trim()
                if (t.length > 0) barSlot.applyOrder(t)
                barSlot._orderLoaded = true
            }
        }
    }
    function resetOrder() {
        var dL = ["G1", "G2", "G3", "G4", "G5", "G6", "G7"]
        var dR = ["G9", "G10", "G11", "G14", "G12", "G13", "G15", "G16", "G17", "G18"]
        for (var i = 0; i < dL.length; i++) island.leftModel.setProperty(i, "gid", dL[i])
        island.centerModel.setProperty(0, "gid", "G8")
        for (var j = 0; j < dR.length; j++) island.rightModel.setProperty(j, "gid", dR[j])
        if (_orderLoaded) saveOrder()
    }

    property variant layoutController: ({
        ready: function () {
            return barSlot._orderLoaded && island._splitsLoaded && barSlot.backingWindowVisible
        },
        splitAll: function () {
            island.leftSplits = [true, true, true, true, true, true]
            island.rightSplits = [true, true, true, true, true, true, true, true, true]
            island.boundarySplits = [true, true]
        },
        mergeAll: function () {
            island.leftSplits = [false, false, false, false, false, false]
            island.rightSplits = [false, false, false, false, false, false, false, false, false]
            island.boundarySplits = [false, false]
            barSlot.root.barAnim = 0
        },
        defaultLayout: function () {
            barSlot.layoutController.mergeAll()
            barSlot.resetOrder()
        },
        applySplits: function (serialized) { island.applySplits(serialized) },
        applyOrder: function (serialized) { barSlot.applyOrder(serialized) }
    })

    Component.onCompleted: {
        if (!barSlot.root.activePopupScreenName) barSlot.root.activatePopupScreen(barSlot.screen)
        barSlot.root.registerBarLayoutController(barSlot.screenName, barSlot.layoutController)
    }
    Component.onDestruction: {
        if (barSlot.root && barSlot.root.isActivePopupScreenName(barSlot.screenName)
                && barSlot.root.anyPopupVisible) {
            barSlot.root.closePopups()
        }
        barSlot.root.unregisterBarLayoutController(barSlot.screenName, barSlot.layoutController)
    }

    ShaderEffectSource {
        id: ghost
        sourceItem: barSlot.dragItem
        width: barSlot.ghostW; height: barSlot.ghostH
        x: barSlot.ghostX; y: barSlot.ghostY
        visible: barSlot.dragging; z: 100
        opacity: barSlot.dragActive ? (barSlot.dropModel ? 0.95 : 0.45) : 0.92
        scale: barSlot.dragActive ? 1.06 : 1.0
        Behavior on opacity { Anim { kind: "effects"; ms: 120 } }
        Behavior on x { enabled: !barSlot.dragActive; Anim { kind: "spatialFast" } }
        Behavior on y { enabled: !barSlot.dragActive; Anim { kind: "spatialFast" } }
        Behavior on scale { Anim { kind: "spatialFast" } }
    }

    BarRegistry {
        id: reg
        root: barSlot.root
        screen: barSlot.screen
        island: island
        centerModel: island.centerModel
    }

    BarIsland {
        id: island
        barSlot: barSlot
        reg: reg
    }
}

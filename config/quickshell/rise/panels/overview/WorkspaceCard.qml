pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.ext.colors
import qs.ext.services as Services
import "../../modules"

Item {
    id: cell
    required property QtObject win
    required property QtObject root
    required property Item rootLayer
    required property QtObject workspace
    required property int index

    readonly property int wsId: workspace ? workspace.id : -1
    readonly property string wsName: workspace ? String(workspace.name || "") : ""
    readonly property list<QtObject> wins: workspace && workspace.toplevels ? workspace.toplevels.values : []
    readonly property bool isActive: Hyprland.focusedWorkspace !== null && Hyprland.focusedWorkspace.id === wsId
    readonly property bool isSel: index === win.sel
    readonly property bool isDropTarget: win.dragWin !== null && win.dragTargetWs === wsId && win.dragFromWs !== wsId

    // Quickshell's screen has the logical, rotated size; Hyprland's monitor reports mode before rotation.
    readonly property QtObject mon: workspace ? workspace.monitor : null
    readonly property QtObject scr: mon ? (Quickshell.screens.find(s => s.name === mon.name) ?? null) : null
    readonly property real monX: scr ? scr.x : mon ? mon.x : 0
    readonly property real monY: scr ? scr.y : mon ? mon.y : 0
    readonly property real monW: scr ? scr.width : mon && mon.width > 0 ? mon.width / (mon.scale || 1) : 1920
    readonly property real monH: scr ? scr.height : mon && mon.height > 0 ? mon.height / (mon.scale || 1) : 1080
    readonly property real k: Math.min(win.cardW / monW, win.cardH / monH)
    readonly property real offX: (win.cardW - monW * k) / 2
    readonly property real offY: (win.cardH - monH * k) / 2

    width: win.cardW
    height: win.cardH + 34

    ClippingRectangle {
        id: screenCard
        width: cell.win.cardW
        height: cell.win.cardH
        radius: 22
        color: Qt.tint(Colors.surface_container_high, Colors.withAlpha(Colors.primary, cell.isDropTarget ? 0.24 : 0.10))
        border.width: cell.isDropTarget || cell.isSel || cell.isActive ? 3 : 0
        border.color: cell.isDropTarget || cell.isActive ? Colors.primary : Colors.withAlpha(Colors.primary, 0.55)
        scale: cell.isDropTarget ? 1.04 : cardArea.containsMouse ? 1.02 : 1
        Behavior on scale { Anim { kind: "spatialFast" } }

        Image {
            anchors.fill: parent
            source: !Services.WallpaperEngine.current ? ""
                : Services.WallpaperEngine.kind(Services.WallpaperEngine.current) === "video"
                    ? "file://" + String(Services.WallpaperEngine.link).split("/").map(encodeURIComponent).join("/") + "?" + Services.WallpaperEngine.stillSerial
                    : "file://" + String(Services.WallpaperEngine.current).split("/").map(encodeURIComponent).join("/")
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 480
            asynchronous: true
            cache: false
            opacity: 0.55
        }

        MouseArea {
            id: cardArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: cell.win.sel = cell.index
            onClicked: cell.win.activate(cell.index)
        }

        Repeater {
            model: cell.wins

            Item {
                id: thumb
                required property QtObject modelData

                function ipcObj(): var { return modelData ? modelData.lastIpcObject : null }
                readonly property bool placed: {
                    const ipc = ipcObj()
                    return Boolean(ipc && ipc.at && ipc.size)
                }
                x: { const ipc = ipcObj(); return placed ? cell.offX + (ipc.at[0] - cell.monX) * cell.k : 8 }
                y: { const ipc = ipcObj(); return placed ? cell.offY + (ipc.at[1] - cell.monY) * cell.k : 8 }
                width: { const ipc = ipcObj(); return placed ? Math.max(24, ipc.size[0] * cell.k) : cell.win.cardW * 0.4 }
                height: { const ipc = ipcObj(); return placed ? Math.max(18, ipc.size[1] * cell.k) : cell.win.cardH * 0.4 }
                visible: { const ipc = ipcObj(); return !ipc || !ipc.hidden }
                opacity: cell.win.dragWin === thumb.modelData ? 0.25 : 1.0
                Behavior on opacity { Anim { kind: "effects" } }

                ClippingRectangle {
                    anchors.fill: parent
                    radius: 8
                    color: Colors.surface_container_highest
                    border.width: thumbArea.containsMouse ? 2 : 0
                    border.color: Colors.primary

                    ScreencopyView {
                        anchors.fill: parent
                        captureSource: cell.win.visible && thumb.modelData.wayland ? thumb.modelData.wayland : null
                        live: cell.root.isPanelOpen("overview")
                    }
                }

                IconImage {
                    id: thumbIcon
                    anchors.centerIn: parent
                    implicitSize: Math.min(40, Math.max(16, Math.min(parent.width, parent.height) * 0.35))
                    source: {
                        const ipc = thumb.ipcObj()
                        const cls = ipc && ipc.class ? ipc.class : ""
                        const entry = cls ? DesktopEntries.heuristicLookup(cls) : null
                        return Quickshell.iconPath(entry ? entry.icon : cls.toLowerCase(), "application-x-executable")
                    }
                }

                MouseArea {
                    id: thumbArea
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    property real pressX: 0
                    property real pressY: 0
                    property bool down: false
                    property bool dragging: false
                    property bool justDragged: false
                    onEntered: cell.win.sel = cell.index
                    onPressed: (e) => {
                        justDragged = false
                        if (e.button === Qt.LeftButton) {
                            down = true
                            pressX = e.x
                            pressY = e.y
                            dragging = false
                        }
                    }
                    onPositionChanged: (e) => {
                        if (!down) return
                        if (!dragging) {
                            const dx = e.x - pressX
                            const dy = e.y - pressY
                            if (dx * dx + dy * dy < 36) return
                            dragging = true
                            const ipc = thumb.ipcObj()
                            cell.win.dragWin = thumb.modelData
                            cell.win.dragAddr = (ipc && ipc.address)
                                ? String(ipc.address) : String(thumb.modelData.address || "")
                            cell.win.dragFromWs = cell.wsId
                            cell.win.dragW = thumb.width
                            cell.win.dragH = thumb.height
                            cell.win.dragIcon = String(thumbIcon.source)
                        }
                        const pt = thumb.mapToItem(cell.rootLayer, e.x, e.y)
                        cell.win.dragX = pt.x - pressX
                        cell.win.dragY = pt.y - pressY
                        cell.win.dragTargetWs = cell.win.workspaceAt(pt.x, pt.y)
                    }
                    onReleased: (e) => {
                        down = false
                        if (dragging) {
                            dragging = false
                            justDragged = true
                            cell.win.finishDrop()
                        }
                    }
                    onCanceled: {
                        down = false
                        if (dragging) {
                            dragging = false
                            cell.win.clearDrag()
                        }
                    }
                    onClicked: (e) => {
                        if (justDragged) { justDragged = false; return }
                        const w = thumb.modelData.wayland
                        if (e.button === Qt.MiddleButton) {
                            if (w) w.close()
                            return
                        }
                        if (w) w.activate()
                        else cell.root.gotoWorkspace(cell.wsId)
                        cell.root.closePanel("overview")
                    }
                }
            }
        }
    }

    Row {
        anchors.top: screenCard.bottom
        anchors.topMargin: 8
        anchors.horizontalCenter: screenCard.horizontalCenter
        spacing: 8

        Rectangle {
            width: Math.max(26, num.implicitWidth + 14)
            height: 24
            radius: 12
            color: cell.isActive ? Colors.primary : Colors.withAlpha(Colors.surface_container_highest, 0.9)
            Text {
                id: num
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: cell.wsName !== "" ? cell.wsName : String(cell.wsId)
                font.family: "Google Sans Flex"
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: cell.isActive ? Colors.on_primary : Colors.on_surface
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: cell.wins.length === 1 ? "1 window" : cell.wins.length + " windows"
            font.family: "Google Sans Flex"
            font.pixelSize: 12
            color: Colors.withAlpha(Colors.on_surface, 0.7)
        }
    }
}

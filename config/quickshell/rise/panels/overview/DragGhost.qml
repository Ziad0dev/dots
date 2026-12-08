pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import Quickshell.Widgets
import qs.ext.colors

// Floating live thumbnail while dragging a window between workspaces.
Item {
    id: ghost
    required property QtObject win

    visible: win.dragWin !== null
    x: win.dragX
    y: win.dragY
    width: win.dragW
    height: win.dragH
    scale: 1.06
    opacity: 0.92
    z: 100

    ClippingRectangle {
        anchors.fill: parent
        radius: 10
        color: Colors.surface_container_highest
        border.width: 2
        border.color: Colors.primary

        ScreencopyView {
            anchors.fill: parent
            captureSource: ghost.win.dragWin && ghost.win.dragWin.wayland ? ghost.win.dragWin.wayland : null
            live: ghost.win.dragWin !== null
        }
    }

    IconImage {
        anchors.centerIn: parent
        implicitSize: Math.min(36, Math.max(16, Math.min(parent.width, parent.height) * 0.35))
        source: ghost.win.dragIcon
    }

    Rectangle {
        visible: ghost.win.dragTargetWs > 0 && ghost.win.dragTargetWs !== ghost.win.dragFromWs
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 6
        width: dropLabel.implicitWidth + 12
        height: 20
        radius: 10
        color: Colors.primary
        Text {
            id: dropLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "→ " + ghost.win.dragTargetWs
            font.family: "Google Sans Flex"
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: Colors.on_primary
        }
    }
}

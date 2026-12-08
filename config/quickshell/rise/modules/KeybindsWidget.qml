pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

Item {
    id: rootMod
    required property QtObject root

    implicitWidth: 20
    implicitHeight: 28

    IconText {
        anchors.centerIn: parent
        text: "\uE312"
        color: rootMod.root.isPanelOpen("keybinds") ? rootMod.root.seal : rootMod.root.ink
        font.pixelSize: 14
        Behavior on color { CAnim { ms: 120 } }
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: "Keybinds" }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: tip.show()
        onExited:  tip.hide()
        onClicked: {
            tip.hide()
            rootMod.root.togglePanel("keybinds", "")
        }
    }
}

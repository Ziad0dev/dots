pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// Combined screenshots/videos browser launcher.
// Left-click = screenshots, right-click = videos. Sits left of the theme icon.
Item {
    id: rootMod
    required property QtObject root
    property ShellScreen screen: null

    implicitWidth: 22
    implicitHeight: 28

    IconText {
        anchors.centerIn: parent
        text: "collections"
        font.pixelSize: 14
        font.weight: Font.Normal
        color: root.isPanelOpen("wallpaperPicker")
            ? root.seal
            : Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.65)
        Behavior on color { CAnim { ms: 150 } }
    }

    TooltipMixin {
        id: tip; root: rootMod.root; owner: rootMod
        text: "L: Screenshots  R: Videos"
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: tip.show()
        onExited:  tip.hide()
        onClicked: function(mouse) {
            tip.hide()
            if (root.isPanelOpen("wallpaperPicker")) {
                root.closePanel("wallpaperPicker")
                return
            }
            root.activatePopupScreen(rootMod.screen)
            root.openPanel("wallpaperPicker", (mouse.button === Qt.RightButton) ? "videos" : "screenshots")
        }
    }
}

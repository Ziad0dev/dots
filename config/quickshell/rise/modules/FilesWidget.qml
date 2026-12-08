pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

Item {
    id: rootMod
    required property QtObject root
    property string colorGid: "G3"
    readonly property color contentColor: root.seal

    implicitWidth: 26
    implicitHeight: 28

    readonly property string tooltipText: "File manager\nClick to open yazi"

    Item {
        anchors.centerIn: parent
        width: 20
        height: 20

        IconText {
            anchors.centerIn: parent
            text: "\uE2C7"
            color: rootMod.contentColor
            font.pixelSize: 14
        }
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onEntered: tip.show()
        onExited:  tip.hide()
        onClicked: {
            tip.hide()
            Quickshell.execDetached(["ghostty", "--class=com.dots.float.md", "-e", "yazi"])
        }
    }
}

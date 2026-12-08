pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../modules"

// One dock icon: grows rightwards, away from the frame, with the pointer.
Item {
    id: di
    required property QtObject dock
    property int slot: 0
    property variant app: null
    property string iconName: ""
    property string glyph: ""
    property string label: ""
    property int windows: 0
    property bool focused: false
    property bool faded: false
    property bool bouncing: false

    signal picked()
    signal middle()
    signal menu(Item item)

    readonly property real size: dock.iconSize + dock.growAt(dock.slotCentre(slot))
    property real hop: 0
    SequentialAnimation on hop {
        running: di.bouncing
        loops: Animation.Infinite
        alwaysRunToEnd: true
        NumberAnimation { to: 16; duration: 260; easing.type: Easing.OutQuad }
        NumberAnimation { to: 0; duration: 260; easing.type: Easing.InQuad }
        PauseAnimation { duration: 120 }
    }
    width: dock.iconSize
    height: di.size

    // hover wash behind the icon
    Rectangle {
        x: -4; y: (parent.height - height) / 2
        width: di.size + 8; height: di.size + 8; radius: 12
        color: iconMa.containsMouse
            ? Qt.rgba(di.dock.root.ink.r, di.dock.root.ink.g, di.dock.root.ink.b, 0.07)
            : "transparent"
        Behavior on color { CAnim { ms: 120 } }
    }

    Image {
        visible: di.glyph === ""
        x: Math.min(di.hop, di.dock.pad - 2 + di.dock.swell - (di.size - di.dock.iconSize))
        anchors.verticalCenter: parent.verticalCenter
        width: di.size; height: di.size
        source: di.glyph === "" ? Quickshell.iconPath(di.iconName, "application-x-executable") : ""
        sourceSize: Qt.size(128, 128)
        smooth: true; mipmap: true
        opacity: di.faded ? 0.5 : 1
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
    IconText {
        visible: di.glyph !== ""
        anchors.verticalCenter: parent.verticalCenter
        width: di.size
        horizontalAlignment: Text.AlignHCenter
        text: di.glyph
        font.pixelSize: di.size * 0.58
        color: iconMa.containsMouse ? di.dock.root.seal : di.dock.root.ink
    }

    // running mark on the frame side
    Rectangle {
        x: -di.dock.pad + 2
        anchors.verticalCenter: parent.verticalCenter
        visible: di.windows > 0
        width: 3
        height: di.focused ? 18 : di.windows > 1 ? 10 : 5
        radius: 1.5
        color: di.focused
            ? di.dock.root.seal
            : Qt.rgba(di.dock.root.ink.r, di.dock.root.ink.g, di.dock.root.ink.b, 0.7)
        Behavior on height { Anim { kind: "spatialFast" } }
    }

    // name tooltip beside icon while hovered (suppressed when live preview card is showing)
    Rectangle {
        visible: iconMa.containsMouse && di.label !== "" && !di.dock.menuOpen && !(di.app && di.windows > 0)
        x: di.size + 14
        anchors.verticalCenter: parent.verticalCenter
        width: tip.implicitWidth + 16; height: tip.implicitHeight + 8; radius: 8
        color: Qt.rgba(di.dock.root.paper.r, di.dock.root.paper.g, di.dock.root.paper.b, 0.9)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.1)
        UiText {
            id: tip
            anchors.centerIn: parent
            text: di.label
            textFormat: Text.PlainText
            color: di.dock.root.ink
            font.family: di.dock.root.mono; font.pixelSize: 11
        }
    }

    MouseArea {
        id: iconMa
        x: 0; y: (parent.height - height) / 2
        width: di.size; height: di.size
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onEntered: {
            if (di.app && di.windows > 0) di.dock.showPreview(di.app, di)
            else di.dock.scheduleHidePreview()
        }
        onExited: di.dock.scheduleHidePreview()
        onClicked: function (e) {
            di.dock.previewApp = null
            if (e.button === Qt.MiddleButton) di.middle()
            else if (e.button === Qt.RightButton) { if (di.app) di.menu(di) }
            else di.picked()
        }
    }
}

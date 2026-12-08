pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Item {
    id: tog
    required property Theme root
    property string label: ""
    property bool active: false
    signal toggled()

    height: 20

    UiText {
        anchors.left: parent.left
        anchors.right: togglePill.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        text: tog.label
        color: tog.active || toggleMa.containsMouse ? tog.root.seal : tog.root.ink
        font.family: tog.root.mono
        font.pixelSize: 11
        font.weight: tog.active ? Font.Medium : Font.Normal
        Behavior on color { CAnim { ms: 120 } }
    }

    Rectangle {
        id: togglePill
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 30
        height: 16
        radius: 8
        color: tog.active ? tog.root.fillActive : (toggleMa.containsMouse ? tog.root.fillHover : tog.root.fillIdle)
        border.color: (tog.active || toggleMa.containsMouse) ? tog.root.seal : tog.root.sep
        border.width: 1
        Behavior on color { CAnim { ms: 120 } }

        Rectangle {
            width: 10
            height: 10
            radius: 5
            anchors.verticalCenter: parent.verticalCenter
            x: tog.active ? parent.width - width - 3 : 3
            color: tog.active ? tog.root.seal : tog.root.sumi
            Behavior on x { Anim { kind: "spatialFast" } }
            Behavior on color { CAnim { ms: 120 } }
        }
    }

    MouseArea {
        id: toggleMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tog.toggled()
    }
}

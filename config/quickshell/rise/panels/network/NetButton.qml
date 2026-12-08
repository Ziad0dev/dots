pragma ComponentBehavior: Bound

import QtQuick
import "../.."

Rectangle {
    id: btn
    required property Theme root
    required property string label
    property bool active: false
    signal clicked()

    implicitHeight: 28
    implicitWidth: txt.implicitWidth + 18
    radius: btn.root.panelButtonRadius
    color: btn.active ? btn.root.fillActive
        : (area.containsMouse ? btn.root.fillHover : btn.root.fillIdle)
    border.color: btn.active ? btn.root.seal : btn.root.panelBorder
    border.width: 1

    Text {
        id: txt
        anchors.centerIn: parent
        text: btn.label
        textFormat: Text.PlainText
        color: btn.active ? btn.root.seal : btn.root.ink
        font.family: btn.root.mono
        font.pixelSize: 11
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}

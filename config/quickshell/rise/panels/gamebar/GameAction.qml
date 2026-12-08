pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Rectangle {
    id: action
    required property Theme root
    property string glyph: ""
    property string label: ""
    property bool active: false
    signal clicked()

    width: (parent.width - 12) / 3
    height: 52
    radius: 10
    color: active ? root.fillActive : (ma.containsMouse ? root.fillHover : root.fillIdle)

    Column {
        anchors.centerIn: parent
        spacing: 2

        IconText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: action.glyph
            color: action.active ? action.root.barAlert : action.root.seal
            font.pixelSize: 18
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: action.label
            color: action.root.ink
            font.family: action.root.mono
            font.pixelSize: 10
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: action.clicked()
    }
}

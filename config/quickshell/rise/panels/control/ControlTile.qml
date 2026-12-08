pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Rectangle {
    id: tile
    required property Theme root
    property string label: ""
    property color accent: root.seal
    property bool active: false
    signal activated()

    height: 25
    radius: root.tileRadius
    opacity: enabled ? 1.0 : 0.4
    color: active ? Qt.rgba(accent.r, accent.g, accent.b, root.fillActiveAlpha)
        : (ma.containsMouse ? Qt.rgba(accent.r, accent.g, accent.b, root.fillHoverAlpha) : root.fillIdle)
    border.color: (active || ma.containsMouse) ? accent : root.sep
    border.width: 1
    Behavior on color { CAnim { ms: 120 } }

    Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: tile.label
        color: (tile.active || ma.containsMouse) ? tile.accent : tile.root.ink
        font.family: tile.root.mono
        font.pixelSize: 11
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.activated()
    }
}

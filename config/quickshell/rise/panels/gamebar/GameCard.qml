pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Rectangle {
    id: card
    required property Theme root
    property string title: ""
    property color panelFill: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, root.glassMode ? 0.62 : 0.9)
    property color hair: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.35)
    default property alias content: inner.data

    width: 280
    height: inner.implicitHeight + 46
    radius: root.glassMode ? 18 : 14
    color: panelFill
    border.width: 1
    border.color: hair

    PillShadow { theme: card.root; visible: card.root.styleShadow }

    Text {
        x: 14
        y: 10
        textFormat: Text.PlainText
        text: card.title
        color: card.root.sumi
        font.family: card.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1.5
    }

    Column {
        id: inner
        x: 14
        y: 32
        width: card.width - 28
        spacing: 8
    }
}

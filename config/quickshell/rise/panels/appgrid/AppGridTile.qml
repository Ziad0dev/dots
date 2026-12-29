pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import "../.."
import "../../modules"

// Single compact app tile for the floating App Grid card.
Item {
    id: tile

    required property int index
    required property string appName
    required property string appIcon
    required property Theme root
    required property bool selected

    signal hovered(int idx)
    signal activated(int idx)

    readonly property bool highlighted: selected || ma.containsMouse
    readonly property string resolvedIcon: appIcon !== ""
        ? (appIcon.startsWith("/") ? ("file://" + appIcon) : Quickshell.iconPath(appIcon, true))
        : ""

    Rectangle {
        id: card
        anchors.fill: parent
        anchors.margins: 4
        radius: 14
        color: tile.selected
            ? tile.root.fillActive
            : (ma.containsMouse ? tile.root.fillHover : "transparent")
        border.width: tile.selected ? 1 : (ma.containsMouse ? 1 : 0)
        border.color: tile.selected
            ? Qt.rgba(tile.root.seal.r, tile.root.seal.g, tile.root.seal.b, 0.45)
            : Qt.rgba(tile.root.ink.r, tile.root.ink.g, tile.root.ink.b, 0.10)
        scale: ma.pressed ? 0.95 : (tile.highlighted ? 1.02 : 1.0)

        Behavior on color { CAnim { ms: 110 } }
        Behavior on border.color { CAnim { ms: 110 } }
        Behavior on scale { Anim { kind: "spatialFast" } }

        Column {
            anchors.centerIn: parent
            width: parent.width - 14
            spacing: 7

            Item {
                width: 48
                height: 48
                anchors.horizontalCenter: parent.horizontalCenter

                Rectangle {
                    anchors.fill: parent
                    radius: 13
                    color: Qt.rgba(tile.root.ink.r, tile.root.ink.g, tile.root.ink.b,
                        tile.highlighted ? 0.08 : 0.04)
                    Behavior on color { CAnim { ms: 110 } }
                }

                IconImage {
                    anchors.centerIn: parent
                    implicitSize: 38
                    source: tile.resolvedIcon
                    visible: tile.resolvedIcon !== ""
                }

                IconText {
                    anchors.centerIn: parent
                    visible: tile.resolvedIcon === ""
                    text: "apps"
                    font.pixelSize: 24
                    color: tile.selected ? tile.root.seal : tile.root.sumiHi
                }
            }

            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: tile.appName
                color: tile.selected ? tile.root.ink : tile.root.foregroundSoft
                font.family: tile.root.mono
                font.pixelSize: 11
                font.weight: tile.selected ? Font.DemiBold : Font.Normal
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: tile.hovered(tile.index)
        onClicked: tile.activated(tile.index)
    }
}

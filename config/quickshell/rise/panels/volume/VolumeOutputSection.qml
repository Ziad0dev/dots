pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Column {
    id: sec
    required property Theme root
    required property VolumeBackend backend

    spacing: 8

    UiText {
        text: "OUTPUT"
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1
    }

    Item {
        width: parent.width
        height: 30

        UiText {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            text: sec.backend.muted ? "Muted" : sec.backend.volume + "%"
            color: sec.backend.muted
                ? Qt.rgba(sec.root.seal.r, sec.root.seal.g, sec.root.seal.b, 0.4)
                : sec.root.seal
            font.family: sec.root.mono
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 8
            radius: 4
            color: sec.root.fillActive

            Rectangle {
                width: parent.width * (sec.backend.muted ? 0 : Math.min(sec.backend.volume / 100, 1))
                height: parent.height
                radius: 4
                color: sec.root.seal
                Behavior on width { Anim { kind: "size"; ms: 300 } }
            }
        }
    }

    UiText {
        text: "OUTPUT DEVICE"
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1
    }

    Column {
        width: parent.width
        spacing: 4

        Repeater {
            model: sec.backend.sinksModel
            delegate: Rectangle {
                id: devTile
                required property int sinkIndex
                required property string name
                required property string desc
                readonly property bool isDef: name === sec.backend.defaultSink
                readonly property bool hovered: devMa.containsMouse

                width: parent.width
                height: 26
                radius: sec.root.tileRadius
                color: isDef ? sec.root.fillActive : (hovered ? sec.root.fillHover : sec.root.fillIdle)
                border.color: (isDef || hovered) ? sec.root.seal : sec.root.sep
                border.width: 1
                Behavior on color { CAnim { ms: 120 } }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 6

                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: devTile.isDef ? "●" : "○"
                        color: devTile.isDef ? sec.root.seal : sec.root.sumi
                        font.family: sec.root.mono
                        font.pixelSize: 10
                    }

                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 22
                        text: devTile.desc
                        color: (devTile.isDef || devTile.hovered) ? sec.root.seal : sec.root.ink
                        font.family: sec.root.mono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: devMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sec.backend.setDefaultSink(devTile.sinkIndex, devTile.name)
                }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    Rectangle {
        width: parent.width
        height: 28
        radius: sec.root.tileRadius
        color: sec.backend.muted ? sec.root.fillActive
            : (muteMa.containsMouse ? sec.root.fillHover : sec.root.fillIdle)
        border.color: (muteMa.containsMouse || sec.backend.muted) ? sec.root.seal : sec.root.sep
        border.width: 1
        Behavior on color { CAnim { ms: 120 } }

        UiText {
            anchors.centerIn: parent
            text: sec.backend.muted ? "Unmute volume" : "Mute volume"
            color: (muteMa.containsMouse || sec.backend.muted) ? sec.root.seal : sec.root.sumi
            font.family: sec.root.mono
            font.pixelSize: 11
        }

        MouseArea {
            id: muteMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sec.backend.toggleOutputMute()
        }
    }
}

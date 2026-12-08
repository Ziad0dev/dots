pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../.."
import "../../modules"

Column {
    id: sec
    required property Theme root
    required property VolumeBackend backend
    signal closeRequested()

    spacing: 8

    Rectangle { width: parent.width; height: 1; color: sec.root.sep; visible: sec.backend.appsModel.count > 0 }

    UiText {
        visible: sec.backend.appsModel.count > 0
        text: "APPS"
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1
    }

    Column {
        width: parent.width
        spacing: 8

        Repeater {
            model: sec.backend.appsModel
            delegate: Item {
                id: appRow
                required property int idx
                required property string name
                required property int vol
                required property bool muted
                property int liveVol: vol

                width: parent.width
                height: 32

                function updateVolFromX(x: real): void {
                    liveVol = Math.max(0, Math.min(100, Math.round(x / appTrack.width * 100)))
                }

                IconText {
                    id: appMute
                    anchors.left: parent.left
                    anchors.top: parent.top
                    text: appRow.muted ? String.fromCodePoint(0xE04F) : String.fromCodePoint(0xE050)
                    font.pixelSize: 15
                    color: appRow.muted ? Qt.rgba(sec.root.ink.r, sec.root.ink.g, sec.root.ink.b, 0.4) : sec.root.seal

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -3
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sec.backend.toggleAppMute(appRow.idx)
                    }
                }

                UiText {
                    anchors.left: appMute.right; anchors.leftMargin: 6
                    anchors.verticalCenter: appMute.verticalCenter
                    anchors.verticalCenterOffset: 1
                    anchors.right: appPct.left; anchors.rightMargin: 6
                    text: appRow.name
                    color: appRow.muted ? sec.root.sumi : sec.root.ink
                    font.family: sec.root.mono
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }

                UiText {
                    id: appPct
                    anchors.right: parent.right
                    anchors.verticalCenter: appMute.verticalCenter
                    anchors.verticalCenterOffset: 1
                    text: appRow.liveVol + "%"
                    color: sec.root.seal
                    font.family: sec.root.mono
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                Rectangle {
                    id: appTrack
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 8
                    radius: 4
                    color: sec.root.fillActive

                    Rectangle {
                        width: parent.width * Math.min(appRow.liveVol / 100, 1)
                        height: parent.height
                        radius: 4
                        color: appRow.muted ? Qt.rgba(sec.root.seal.r, sec.root.seal.g, sec.root.seal.b, 0.4) : sec.root.seal
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -8
                        anchors.bottomMargin: -4
                        cursorShape: Qt.PointingHandCursor
                        onPressed: (m) => appRow.updateVolFromX(m.x)
                        onPositionChanged: (m) => { if (pressed) appRow.updateVolFromX(m.x) }
                        onReleased: sec.backend.setAppVolume(appRow.idx, appRow.liveVol)
                    }
                }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    UiText {
        text: "INPUT"
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 10
        font.letterSpacing: 1
    }

    Row {
        width: parent.width

        UiText {
            text: "Microphone"
            color: sec.root.sumiHi
            font.family: sec.root.mono
            font.pixelSize: 11
            width: parent.width * 0.5
        }

        UiText {
            text: sec.backend.micMuted ? "Muted" : "Active"
            color: sec.backend.micMuted
                ? Qt.rgba(sec.root.seal.r, sec.root.seal.g, sec.root.seal.b, 0.5)
                : Qt.rgba(sec.root.ink.r, sec.root.ink.g, sec.root.ink.b, 0.7)
            font.family: sec.root.mono
            font.pixelSize: 11
            width: parent.width * 0.5
            horizontalAlignment: Text.AlignRight
        }
    }

    Item {
        width: parent.width
        height: visible ? 8 : 0
        visible: sec.backend.micMeterAvailable

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 4
            radius: 2
            color: sec.root.fillIdle
            border.color: sec.root.sep
            border.width: 1

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * sec.backend.micLevel
                radius: parent.radius
                color: sec.backend.micMuted
                    ? Qt.rgba(sec.root.seal.r, sec.root.seal.g, sec.root.seal.b, 0.25)
                    : sec.root.seal
            }
        }
    }

    Rectangle {
        width: parent.width
        height: 28
        radius: sec.root.tileRadius
        color: sec.backend.micMuted ? sec.root.fillActive
            : (micMuteMa.containsMouse ? sec.root.fillHover : sec.root.fillIdle)
        border.color: (micMuteMa.containsMouse || sec.backend.micMuted) ? sec.root.seal : sec.root.sep
        border.width: 1
        Behavior on color { CAnim { ms: 120 } }

        UiText {
            anchors.centerIn: parent
            text: sec.backend.micMuted ? "Unmute mic" : "Mute mic"
            color: (micMuteMa.containsMouse || sec.backend.micMuted) ? sec.root.seal : sec.root.sumi
            font.family: sec.root.mono
            font.pixelSize: 11
        }

        MouseArea {
            id: micMuteMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sec.backend.toggleMicMute()
        }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    Rectangle {
        width: parent.width
        height: 28
        radius: sec.root.tileRadius
        color: audioBtnMa.containsMouse ? sec.root.fillPrimaryHover : sec.root.seal
        Behavior on color { CAnim { ms: 120 } }

        UiText {
            anchors.centerIn: parent
            text: "Open audio"
            color: sec.root.paper
            font.family: sec.root.mono
            font.pixelSize: 11
        }

        MouseArea {
            id: audioBtnMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                sec.closeRequested()
                Quickshell.execDetached(["dots-launch-audio"])
            }
        }
    }
}

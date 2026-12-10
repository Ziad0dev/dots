pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import ".."
import "../modules"

// Expanded command capsule body for DynamicIsland: date, media transport,
// volume control, tray icons, and quick panel launchers.
Column {
    id: body
    required property Theme root
    required property PanelWindow hostWindow
    required property QtObject sel
    required property QtObject audio
    required property date now
    required property bool revealed
    signal panelRequested(string tag)

    spacing: 10
    opacity: body.revealed ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: 180 } }

    ListModel {
        id: actionsModel
        ListElement { glyph: "apps"; panelTag: "launcher" }
        ListElement { glyph: "space_dashboard"; panelTag: "dashboard" }
        ListElement { glyph: "notifications"; panelTag: "notifications" }
        ListElement { glyph: "tune"; panelTag: "control" }
        ListElement { glyph: "power_settings_new"; panelTag: "session" }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: Qt.formatDate(body.now, "dddd d MMMM")
        color: body.root.sumi
        font.family: body.root.mono
        font.pixelSize: 11
    }

    Row {
        visible: body.sel.player !== null
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 10

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            text: "skip_previous"
            font.pixelSize: 18
            color: prevMa.containsMouse ? body.root.seal : body.root.ink
            MouseArea {
                id: prevMa
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (body.sel.player) body.sel.player.previous()
            }
        }

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            text: body.sel.playing ? "pause" : "play_arrow"
            font.pixelSize: 20
            color: playMa.containsMouse ? body.root.seal : body.root.ink
            MouseArea {
                id: playMa
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (body.sel.player) body.sel.player.togglePlaying()
            }
        }

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            text: "skip_next"
            font.pixelSize: 18
            color: nextMa.containsMouse ? body.root.seal : body.root.ink
            MouseArea {
                id: nextMa
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (body.sel.player) body.sel.player.next()
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, 240)
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: body.sel.player ? ((body.sel.player.trackTitle || "") + (body.sel.player.trackArtist ? "  ·  " + body.sel.player.trackArtist : "")) : ""
            color: body.root.ink
            font.family: body.root.mono
            font.pixelSize: 11
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 14

        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: volRow.implicitWidth
            height: volRow.implicitHeight
            Row {
                id: volRow
                spacing: 4
                IconText { text: body.audio.muted ? "volume_off" : "volume_up"; color: body.root.seal; font.pixelSize: 16 }
                Text {
                    textFormat: Text.PlainText
                    text: body.audio.volume + "%"
                    color: body.root.ink
                    font.family: body.root.mono
                    font.pixelSize: 11
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (body.audio.sink && body.audio.sink.audio) body.audio.sink.audio.muted = !body.audio.sink.audio.muted
                onWheel: function(w) {
                    if (!body.audio.sink || !body.audio.sink.audio) return
                    body.audio.sink.audio.volume = Math.max(0, Math.min(1, body.audio.sink.audio.volume + (w.angleDelta.y > 0 ? 0.05 : -0.05)))
                }
            }
        }

        Repeater {
            model: SystemTray.items
            delegate: Image {
                id: trayItem
                required property SystemTrayItem modelData
                anchors.verticalCenter: parent.verticalCenter
                width: 16
                height: 16
                sourceSize.width: 32
                sourceSize.height: 32
                source: trayItem.modelData.icon
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(m) {
                        const it = trayItem.modelData
                        if (m.button === Qt.RightButton || it.onlyMenu) {
                            if (it.hasMenu) {
                                const p = trayItem.mapToItem(null, 0, trayItem.height + 6)
                                it.display(body.hostWindow, p.x, p.y)
                            }
                        } else {
                            it.activate()
                        }
                    }
                }
            }
        }

        Repeater {
            model: actionsModel
            delegate: IconText {
                id: actIcon
                required property string glyph
                required property string panelTag
                anchors.verticalCenter: parent.verticalCenter
                text: actIcon.glyph
                color: actMa.containsMouse ? body.root.seal : body.root.ink
                font.pixelSize: 17
                MouseArea {
                    id: actMa
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: body.panelRequested(actIcon.panelTag)
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import "../.."
import "../../modules"

GameCard {
    id: mediaCard
    title: "MEDIA"

    MprisSelect { id: sel }
    readonly property MprisPlayer player: sel.player

    ListModel {
        id: controlsModel
        ListElement { glyph: "skip_previous"; action: "prev" }
        ListElement { glyph: "play_pause"; action: "toggle" }
        ListElement { glyph: "skip_next"; action: "next" }
    }

    function runAction(action: string): void {
        const p = player
        if (!p)
            return
        if (action === "prev" && p.canGoPrevious)
            p.previous()
        else if (action === "next" && p.canGoNext)
            p.next()
        else if (action === "toggle" && p.canTogglePlaying)
            p.togglePlaying()
    }

    Row {
        width: parent.width
        spacing: 10

        Rectangle {
            width: 56
            height: 56
            radius: 8
            color: mediaCard.root.fillIdle
            clip: true

            Image {
                anchors.fill: parent
                source: mediaCard.player && mediaCard.player.trackArtUrl ? mediaCard.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 112
                sourceSize.height: 112
            }
        }

        Column {
            width: parent.width - 66
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: mediaCard.player ? (mediaCard.player.trackTitle || "Unknown") : "Nothing playing"
                color: mediaCard.root.ink
                font.family: mediaCard.root.mono
                font.pixelSize: 12
                font.bold: true
            }

            Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: mediaCard.player ? (mediaCard.player.trackArtist || "") : ""
                color: mediaCard.root.sumi
                font.family: mediaCard.root.mono
                font.pixelSize: 11
            }
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 18
        enabled: !!mediaCard.player
        opacity: enabled ? 1 : 0.4

        Repeater {
            model: controlsModel
            delegate: IconText {
                id: ctrlBtn
                required property string glyph
                required property string action
                text: glyph
                color: mma.containsMouse ? mediaCard.root.seal : mediaCard.root.ink
                font.pixelSize: 22

                MouseArea {
                    id: mma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mediaCard.runAction(ctrlBtn.action)
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

GameCard {
    id: audioCard
    title: "SOUND"

    AudioData { id: audio }

    function setVolumeFrom(x: real): void {
        if (!audio.sink || !audio.sink.audio)
            return
        audio.sink.audio.volume = Math.max(0, Math.min(1, (x - 8) / track.width))
    }

    Item {
        width: parent.width
        height: 22

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 70
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: audio.sink ? (audio.sink.description || audio.sink.name || "Output") : "No output"
            color: audioCard.root.sumi
            font.family: audioCard.root.mono
            font.pixelSize: 11
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: audio.muted ? "muted" : audio.volume + "%"
            color: audioCard.root.ink
            font.family: audioCard.root.mono
            font.pixelSize: 16
            font.bold: true
        }
    }

    Rectangle {
        id: track
        width: parent.width
        height: 8
        radius: 4
        color: audioCard.root.fillIdle

        Rectangle {
            width: parent.width * Math.min(1, audio.volume / 100)
            height: parent.height
            radius: 4
            color: audio.muted ? audioCard.root.sumi : audioCard.root.seal
        }

        MouseArea {
            anchors.fill: parent
            anchors.margins: -8
            cursorShape: Qt.PointingHandCursor
            onPressed: (m) => audioCard.setVolumeFrom(m.x)
            onPositionChanged: (m) => { if (pressed) audioCard.setVolumeFrom(m.x) }
        }
    }

    GameAction {
        root: audioCard.root
        width: parent.width
        height: 34
        glyph: audio.muted ? "volume_off" : "volume_up"
        label: audio.muted ? "Unmute" : "Mute"
        active: audio.muted
        onClicked: if (audio.sink && audio.sink.audio) audio.sink.audio.muted = !audio.sink.audio.muted
    }
}

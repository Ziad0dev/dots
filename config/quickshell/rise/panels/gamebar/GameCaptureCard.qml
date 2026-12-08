pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../.."

GameCard {
    id: captureCard
    property bool capturing: false
    property string pendingShot: ""
    signal captureStarted()
    signal captureEnded()

    title: "CAPTURE"

    Timer {
        id: shotDelay
        interval: 220
        onTriggered: {
            Quickshell.execDetached(["dots-shot", captureCard.pendingShot])
            shotBack.restart()
        }
    }

    Timer {
        id: shotBack
        interval: 4000
        onTriggered: {
            captureCard.capturing = false
            captureCard.captureEnded()
        }
    }

    Timer {
        id: recordRefresh
        interval: 900
        onTriggered: captureCard.root.refreshRecordingStatus()
    }

    function shoot(mode: string): void {
        if (capturing)
            return
        pendingShot = mode
        capturing = true
        captureStarted()
        shotDelay.restart()
    }

    function toggleRecording(): void {
        Quickshell.execDetached(root.screenRecording
            ? ["dots-capture-screenrecording", "--stop"]
            : ["dots-capture-screenrecording"])
        recordRefresh.restart()
    }

    function fmtElapsed(s: int): string {
        const m = Math.floor(s / 60)
        const r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    Row {
        width: parent.width
        spacing: 6

        GameAction { root: captureCard.root; glyph: "crop"; label: "Region"; onClicked: captureCard.shoot("region") }
        GameAction { root: captureCard.root; glyph: "web_asset"; label: "Window"; onClicked: captureCard.shoot("window") }
        GameAction { root: captureCard.root; glyph: "desktop_windows"; label: "Screen"; onClicked: captureCard.shoot("screen") }
    }

    Row {
        width: parent.width
        spacing: 6

        GameAction {
            root: captureCard.root
            width: (parent.width - 6) * 2 / 3
            glyph: captureCard.root.screenRecording ? "stop_circle" : "radio_button_checked"
            label: captureCard.root.screenRecording
                ? "Stop  " + captureCard.fmtElapsed(captureCard.root.screenRecordingElapsed)
                : "Record"
            active: captureCard.root.screenRecording
            onClicked: captureCard.toggleRecording()
        }

        GameAction {
            root: captureCard.root
            width: (parent.width - 6) / 3
            glyph: "replay"
            label: "Replay"
            onClicked: Quickshell.execDetached(["dots-capture-screenrecording", "--save-replay"])
        }
    }
}

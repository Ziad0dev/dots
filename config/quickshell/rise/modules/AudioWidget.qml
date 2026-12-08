pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: rootMod
    // folded readings show while true (the bar sets it from hover)
    property bool detail: true
    required property QtObject root
    property string gid: "G6"

    AudioData { id: audio; poll: true }
    readonly property int    volume:   audio.volume
    readonly property bool   muted:    audio.muted
    readonly property string compactVolumeIcon: "graphic_eq"

    readonly property string tooltipText: muted
        ? "Muted · " + volume + "%"
        : "Audio " + volume + "%"

    visible: implicitWidth > 0.5
    implicitWidth: root.modVolume ? row.implicitWidth + 18 : 0
    implicitHeight: 28
    opacity: root.modVolume ? 1 : 0
    Behavior on opacity      { Anim { kind: "effects"; ms: 140 } }

    Rectangle {
        x: 0; anchors.verticalCenter: parent.verticalCenter
        width: Math.round(row.width) + 18
        height: root.pillH
        radius: root.pillRadius
        color: root.widgetFillColor(rootMod.gid)
        border.color: root.widgetBorderColor(rootMod.gid)
        border.width: root.widgetBorderWidth(rootMod.gid)
        PillShadow { theme: root }
        PulseRing {
            id: volRing
            theme: root
            tint: rootMod.muted ? root.color01 : root.seal
        }
    }

    onVolumeChanged: if (root.motionHover) volRing.pulse()
    onMutedChanged:  if (root.motionHover) volRing.pulse()

    Row {
        id: row
        anchors.centerIn: parent
        spacing: root.compactVolume ? 4 : 5

        BarLabel {
            root: rootMod.root
            anchors.verticalCenter: parent.verticalCenter
            visible: !root.compactVolume
            label: "VOL"
            glyph: "volume_up"
            tint: rootMod.muted
                ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.25)
                : Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.6)
        }

        // ── workspace-capsule style slider ──
        Item {
            id: slider
            visible: !root.compactVolume
            width: 34
            height: 14
            anchors.verticalCenter: parent.verticalCenter

            readonly property real ratio: rootMod.muted ? 0 : Math.min(rootMod.volume / 100, 1)

            // track capsule
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 8
                radius: 4
                color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.18)
            }

            // fill capsule — seal pill like the active workspace
            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(slider.ratio > 0 ? 8 : 0, parent.width * slider.ratio)
                height: 8
                radius: 4
                color: root.seal
                Behavior on width { Anim { kind: "size"; ms: 250 } }
            }
        }

        DetailFold {
            anchors.verticalCenter: parent.verticalCenter
            shown: (rootMod.detail || rootMod.muted) && !root.compactVolume
            contentWidth: foldValue1.implicitWidth
            contentHeight: foldValue1.implicitHeight
            UiText {
                id: foldValue1
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.compactVolume
                text: String(rootMod.volume).padStart(2, '0') + "%"
                color: rootMod.muted ? root.barValueSoft : root.barValue
                font.family: root.mono
                font.pixelSize: 12
            }
        }

        IconText {
            id: compactVolumeGlyph
            anchors.verticalCenter: parent.verticalCenter
            visible: root.compactVolume
            text: rootMod.compactVolumeIcon
            color: rootMod.muted ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.35) : root.seal
            font.pixelSize: 15
            font.weight: Font.Medium
            fill: 1
            Behavior on color { CAnim { ms: 160 } }
        }

        DetailFold {
            anchors.verticalCenter: parent.verticalCenter
            shown: (rootMod.detail || rootMod.muted) && root.compactVolume
            contentWidth: foldValue2.implicitWidth
            contentHeight: foldValue2.implicitHeight
            UiText {
                id: foldValue2
                anchors.verticalCenter: parent.verticalCenter
                visible: root.compactVolume
                text: String(rootMod.volume).padStart(2, '0') + "%"
                color: rootMod.muted ? root.barValueSoft : root.barValue
                font.family: root.mono
                font.pixelSize: 12
                Behavior on color { CAnim { ms: 160 } }
            }
        }

    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText; popout: "volume" }

    property bool audioErrorNotified: false
    property int pendingVolumeSteps: 0

    readonly property string muteCommand:
        "(command -v dots-swayosd-client >/dev/null 2>&1 && dots-swayosd-client --output-volume mute-toggle) || " +
        "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle || " +
        "pamixer -t || pactl set-sink-mute @DEFAULT_SINK@ toggle"

    function volumeCommand(steps) {
        var amount = Math.min(100, Math.abs(steps) * 5)
        var up = steps > 0
        return "wpctl set-volume " + (up ? "-l 1.0 " : "") + "@DEFAULT_AUDIO_SINK@ " + amount + "%" + (up ? "+" : "-") + " || " +
            "pamixer " + (up ? "--increase " : "--decrease ") + amount + " || pactl set-sink-volume @DEFAULT_SINK@ " + (up ? "+" : "-") + amount + "%"
    }

    function runPendingVolumeCommand() {
        if (volumeRunner.running || pendingVolumeSteps === 0) return
        var steps = pendingVolumeSteps
        pendingVolumeSteps = 0
        volumeRunner.action = steps > 0 ? "Volume up" : "Volume down"
        volumeRunner.command = ["bash", "-c", volumeCommand(steps)]
        volumeRunner.running = true
    }

    function queueVolumeStep(step) {
        pendingVolumeSteps += step
        runPendingVolumeCommand()
    }

    function notifyAudioError(action, exitCode) {
        if (exitCode === 0 || audioErrorNotified) return
        audioErrorNotified = true
        audioErrNotify.command = ["bash", "-c",
            "notify-send -a QS-Shell 'Audio command failed' \"$1 failed; audio backend unavailable.\" 2>/dev/null || true", "_", action]
        audioErrNotify.running = false
        audioErrNotify.running = true
    }

    Process { id: audioErrNotify }
    // the volume panel's microphone mute
    Process {
        id: micMute
        command: ["bash", "-c", "if command -v dots-audio-input-mute >/dev/null 2>&1; then exec dots-audio-input-mute; fi; wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"]
    }
    Process {
        id: muteRunner
        command: ["bash", "-c", rootMod.muteCommand]
        onExited: (code) => {
            rootMod.notifyAudioError("Mute", code)
            audio.refresh()
        }
    }
    Process {
        id: volumeRunner
        property string action: ""
        onExited: (code) => {
            rootMod.notifyAudioError(action, code)
            audio.refresh()
            rootMod.runPendingVolumeCommand()
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onEntered: tip.show()
        onExited: { tip.hide() }
        onWheel: (e) => {
            rootMod.queueVolumeStep(e.angleDelta.y > 0 ? 1 : -1)
        }
        onClicked: (e) => {
            tip.hide()
            if (e.button === Qt.RightButton)       { if (!muteRunner.running) muteRunner.running = true }
            else if (e.button === Qt.MiddleButton) { micMute.running = false; micMute.running = true }
            else                                   { root.popout.click("volume") }
        }
    }
}

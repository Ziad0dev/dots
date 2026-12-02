import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Widgets
import "modules"

// Dynamic Island notch melted into Rise's top frame band via FrameCard ("bar"):
// appears only while media is playing, screen recording is active, or dictation
// is running (unmapped when idle or under fullscreen windows). Hovering melts
// it smoothly downward into interactive controls using Rise's native IconText
// glyphs and grimoire/themectl palette.
PanelWindow {
    id: island
    required property var root

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-island"

    readonly property var mon: screen ? Hyprland.monitorFor(screen) : null
    readonly property var ws: mon ? mon.activeWorkspace : null
    readonly property bool fullscreen: !!ws && ws.hasFullscreen

    readonly property var activePlayer: {
        var list = Mpris.players ? Mpris.players.values : []
        for (var i = 0; i < list.length; i++) {
            var p = list[i]
            if (p && p.isPlaying) return p
        }
        return null
    }
    readonly property bool recActive: root.screenRecording
    readonly property bool voxActive: root.voxAvailable && root.voxState !== "" && root.voxState !== "idle"
    readonly property bool mediaActive: activePlayer !== null
    readonly property bool hasContent: recActive || voxActive || mediaActive

    readonly property string mode: recActive ? "record" : voxActive ? "vox" : mediaActive ? "media" : ""
    property bool expanded: false

    readonly property bool shown: root.styleDynamicIsland && hasContent && !fullscreen && !root.anyPopupVisible && root.barStyle !== "island"
    property real reveal: shown ? 1 : 0
    Behavior on reveal { Anim { kind: shown ? "spatial" : "exit" } }
    visible: reveal > 0.01

    mask: Region {
        Region { item: island.visible ? pill : null }
    }

    Timer {
        id: collapseTimer
        interval: 260
        onTriggered: island.expanded = false
    }

    readonly property int targetW: expanded ? 336 : (mode === "record" ? 138 : mode === "vox" ? 156 : 212)
    readonly property int targetH: expanded ? (mode === "media" ? 94 : 60) : 28

    FrameCard {
        root: island.root
        card: pill
        reveal: island.reveal
        edge: "bar"
        screenName: island.screen ? island.screen.name : ""
    }

    Rectangle {
        id: pill
        x: Math.round((parent.width - width) / 2)
        y: root.barPosition === "bottom"
            ? parent.height - height - (root.frameOn ? 35 : 44)
            : (root.frameOn ? 35 : 44)
        width: island.targetW
        height: island.targetH
        radius: root.frameOn ? (island.expanded ? root.panelRadius : 14) : (island.expanded ? 16 : 14)
        Behavior on width { Anim { kind: "spatial" } }
        Behavior on height { Anim { kind: "spatial" } }
        Behavior on radius { Anim { kind: "spatialFast" } }

        opacity: island.reveal
        color: root.frameCardBg
        border.width: root.frameCardBorderW
        border.color: island.mode === "record" ? root.barAlert : root.pillBorder
        PillShadow { theme: root; visible: root.styleShadow && !root.frameOn }
        clip: true

        HoverHandler {
            onHoveredChanged: {
                if (hovered) {
                    collapseTimer.stop()
                    island.expanded = true
                } else {
                    collapseTimer.restart()
                }
            }
        }

        // ── Compact notch ──
        Row {
            visible: !island.expanded
            anchors.centerIn: parent
            spacing: 7

            IconText {
                visible: island.mode === "record"
                anchors.verticalCenter: parent.verticalCenter
                text: "fiber_manual_record"
                fill: 1
                font.pixelSize: 12
                color: root.barAlert
                SequentialAnimation on opacity {
                    running: island.visible && island.mode === "record"
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: 600 }
                    NumberAnimation { to: 1.0; duration: 600 }
                }
            }
            UiText {
                visible: island.mode === "record"
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: {
                    var s = Math.max(0, Math.floor(Number(root.screenRecordingElapsed) || 0))
                    var m = Math.floor(s / 60), r = s % 60
                    return "REC " + (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
                }
                color: root.ink
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }

            IconText {
                visible: island.mode === "vox"
                anchors.verticalCenter: parent.verticalCenter
                text: "mic"
                fill: 1
                font.pixelSize: 13
                color: root.seal
            }
            UiText {
                visible: island.mode === "vox"
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.voxState
                color: root.ink
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }

            ClippingRectangle {
                visible: island.mode === "media"
                anchors.verticalCenter: parent.verticalCenter
                width: 18; height: 18; radius: 6
                color: root.fillIdle
                Image {
                    anchors.fill: parent
                    source: island.activePlayer && island.activePlayer.trackArtUrl ? island.activePlayer.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(48, 48)
                }
            }
            UiText {
                visible: island.mode === "media"
                anchors.verticalCenter: parent.verticalCenter
                width: 136
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: island.activePlayer ? String(island.activePlayer.trackTitle || "Playing") : ""
                color: root.barValue
                font.family: root.mono
                font.pixelSize: 10
            }
            Row {
                visible: island.mode === "media"
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: 3
                    delegate: Rectangle {
                        required property int index
                        width: 2
                        height: 5 + (index % 2) * 4
                        radius: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.seal
                        SequentialAnimation on height {
                            running: island.visible && island.mode === "media" && !island.expanded
                            loops: Animation.Infinite
                            NumberAnimation { to: 11; duration: 320 + index * 110; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 4;  duration: 320 + index * 90;  easing.type: Easing.InOutSine }
                        }
                    }
                }
            }
        }

        // ── Expanded: Media ──
        Row {
            visible: island.expanded && island.mode === "media"
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            ClippingRectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 64; height: 64; radius: root.tileRadius
                color: root.fillIdle
                Image {
                    anchors.fill: parent
                    source: island.activePlayer && island.activePlayer.trackArtUrl ? island.activePlayer.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(128, 128)
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 76
                spacing: 3

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: island.activePlayer ? String(island.activePlayer.trackTitle || "Unknown track") : ""
                    color: root.ink
                    font.family: root.mono
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: island.activePlayer ? String(island.activePlayer.trackArtist || "") : ""
                    color: root.sumi
                    font.family: "Cormorant Garamond"
                    font.italic: true
                    font.pixelSize: 13
                }
                Row {
                    spacing: 6
                    Repeater {
                        model: [
                            { glyph: "skip_previous", fn: function () { if (island.activePlayer) island.activePlayer.previous() } },
                            { glyph: island.activePlayer && island.activePlayer.isPlaying ? "pause" : "play_arrow", fn: function () { if (island.activePlayer) island.activePlayer.togglePlaying() } },
                            { glyph: "skip_next", fn: function () { if (island.activePlayer) island.activePlayer.next() } }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: 28; height: 22; radius: root.tileRadius - 2
                            color: ctrlMa.containsMouse ? root.fillActive : root.fillIdle
                            Behavior on color { CAnim { ms: 120 } }
                            IconText {
                                anchors.centerIn: parent
                                text: parent.modelData.glyph
                                fill: 1
                                color: ctrlMa.containsMouse ? root.seal : root.ink
                                font.pixelSize: 15
                            }
                            MouseArea {
                                id: ctrlMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: parent.modelData.fn()
                            }
                        }
                    }
                }
            }
        }

        // ── Expanded: Recording / Dictation ──
        Row {
            visible: island.expanded && (island.mode === "record" || island.mode === "vox")
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            UiText {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - stopBtn.width - 10
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: {
                    if (island.mode !== "record") return "Dictation · " + root.voxState
                    var s = Math.max(0, Math.floor(Number(root.screenRecordingElapsed) || 0))
                    var m = Math.floor(s / 60), r = s % 60
                    return "Recording · " + (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
                }
                color: root.ink
                font.family: root.mono
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }

            Rectangle {
                id: stopBtn
                anchors.verticalCenter: parent.verticalCenter
                width: 64; height: 26; radius: root.tileRadius
                color: Qt.rgba(root.barAlert.r, root.barAlert.g, root.barAlert.b, actMa.containsMouse ? 0.32 : 0.18)
                border.width: 1
                border.color: root.barAlert
                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    IconText { anchors.verticalCenter: parent.verticalCenter; text: "stop"; fill: 1; font.pixelSize: 13; color: root.barAlert }
                    UiText { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "Stop"; color: root.ink; font.family: root.mono; font.pixelSize: 10; font.weight: Font.DemiBold }
                }
                MouseArea {
                    id: actMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (island.mode === "record") Quickshell.execDetached(["dots-capture-screenrecording"])
                        else Quickshell.execDetached(["voxtype", "toggle"])
                    }
                }
            }
        }
    }
}

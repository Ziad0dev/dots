import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Widgets
import "modules"

// Dynamic Island floating bar: active only when bar auto-hide (`styleAutoHide`)
// is on (hides when auto-hide is off and the full bar is already visible).
// At rest it sits as a compact top-center pill (clock + workspace, or live
// media / recording / dictation status). Hovering expands it smoothly into a
// full floating bar with clickable workspaces, clock, system stats, quick panel
// triggers, and live media/recording controls.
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
    readonly property int activeWsId: ws ? ws.id : 1
    readonly property bool fullscreen: !!ws && ws.hasFullscreen

    readonly property var workspaces: {
        var list = Hyprland.workspaces ? Hyprland.workspaces.values : []
        var out = []
        for (var i = 0; i < list.length; i++) {
            var w = list[i]
            if (w && w.id > 0) out.push(w)
        }
        out.sort(function (a, b) { return a.id - b.id })
        return out
    }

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

    readonly property string mode: recActive ? "record" : voxActive ? "vox" : mediaActive ? "media" : "idle"
    property bool expanded: false

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // Active when auto-hide is ON (replaces the hidden bar with a floating pill ->
    // floating bar on hover); hides when auto-hide is OFF.
    readonly property bool shown: root.styleDynamicIsland && root.styleAutoHide && !fullscreen && !root.anyPopupVisible && root.barStyle !== "island"
    property real reveal: shown ? 1 : 0
    Behavior on reveal { Anim { kind: shown ? "spatial" : "exit" } }
    visible: reveal > 0.01

    mask: Region {
        Region { item: island.visible ? pill : null }
    }

    Timer {
        id: collapseTimer
        interval: 280
        onTriggered: island.expanded = false
    }

    readonly property int compactW: mode === "record" ? 128 : mode === "vox" ? 144 : mode === "media" ? 210 : 120
    readonly property int targetW: expanded ? 560 : compactW
    readonly property int targetH: expanded
        ? (mode === "media" ? 104 : (mode === "record" || mode === "vox") ? 86 : 42)
        : 20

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
            ? parent.height - height - (root.frameOn ? (island.expanded ? root.frameThickness : 0) : 8)
            : (root.frameOn ? (island.expanded ? root.frameThickness : 0) : 8)
        width: island.targetW
        height: island.targetH
        radius: root.frameOn ? (island.expanded ? root.panelRadius : 10) : (island.expanded ? 18 : 10)
        Behavior on width { Anim { kind: "spatial" } }
        Behavior on height { Anim { kind: "spatial" } }
        Behavior on y { Anim { kind: "spatial" } }
        Behavior on radius { Anim { kind: "spatialFast" } }

        opacity: island.reveal
        color: root.frameCardBg
        border.width: root.frameCardBorderW
        border.color: island.mode === "record" ? root.barAlert : root.pillBorder
        PillShadow { theme: root; visible: root.styleShadow && !root.frameOn }
        clip: true

        // Specular top-edge highlight only when standalone (not melted into frame)
        Rectangle {
            visible: root.liquidGlass && !root.frameOn
            z: 10
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 1
            height: 1
            color: Qt.rgba(1, 1, 1, 0.22)
        }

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

        // ── Compact floating pill ──
        Row {
            visible: !island.expanded
            anchors.centerIn: parent
            spacing: 7

            // Idle: active workspace badge + live clock
            Rectangle {
                visible: island.mode === "idle"
                anchors.verticalCenter: parent.verticalCenter
                width: 18; height: 18; radius: 9
                color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.22)
                UiText {
                    anchors.centerIn: parent
                    text: String(island.activeWsId)
                    color: root.seal
                    font.family: root.mono
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                }
            }
            UiText {
                visible: island.mode === "idle"
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatTime(clock.date, root.clock12h ? "h:mm ap" : "HH:mm")
                color: root.ink
                font.family: root.mono
                font.pixelSize: 11
                font.weight: Font.Medium
            }

            // Recording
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

            // Dictation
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

            // Media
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
                width: 146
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

        // ── Expanded floating bar ──
        Column {
            visible: island.expanded
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 8
            anchors.bottomMargin: 8
            spacing: 8

            // Top row: workspaces (left) · clock/date (center) · stats + quick actions (right)
            Item {
                width: parent.width
                height: 26

                Row {
                    id: wsRow
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Repeater {
                        model: island.workspaces.slice(0, 6)
                        delegate: Rectangle {
                            id: wsChip
                            required property var modelData
                            readonly property bool isCurrent: modelData.id === island.activeWsId
                            width: isCurrent ? 26 : 22
                            height: 22
                            radius: 11
                            color: isCurrent ? root.seal : (wsMa.containsMouse ? root.fillHover : root.fillIdle)
                            Behavior on width { Anim { kind: "spatialFast" } }
                            Behavior on color { CAnim { ms: 120 } }

                            UiText {
                                anchors.centerIn: parent
                                text: String(wsChip.modelData.id)
                                color: wsChip.isCurrent ? root.paper : root.ink
                                font.family: root.mono
                                font.pixelSize: 10
                                font.weight: wsChip.isCurrent ? Font.Bold : Font.Normal
                            }
                            MouseArea {
                                id: wsMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = " + wsChip.modelData.id + " })"])
                            }
                        }
                    }
                }

                // Center: clock + date (opens Calendar)
                Rectangle {
                    anchors.centerIn: parent
                    width: clockRow.implicitWidth + 16
                    height: 24
                    radius: 12
                    color: clockMa.containsMouse ? root.fillHover : "transparent"
                    Behavior on color { CAnim { ms: 120 } }

                    Row {
                        id: clockRow
                        anchors.centerIn: parent
                        spacing: 6
                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatTime(clock.date, root.clock12h ? "h:mm ap" : "HH:mm")
                            color: root.ink
                            font.family: root.mono
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatDate(clock.date, "ddd d")
                            color: root.sumi
                            font.family: root.mono
                            font.pixelSize: 10
                        }
                    }
                    MouseArea {
                        id: clockMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            island.expanded = false
                            root.calendarVisible = true
                        }
                    }
                }

                // Right: CPU / RAM + quick panel triggers
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "CPU " + (root.cpuHist && root.cpuHist.length ? Math.round(root.cpuHist[root.cpuHist.length - 1]) : 0) + "%"
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 10
                    }
                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "MEM " + (root.memHist && root.memHist.length ? Math.round(root.memHist[root.memHist.length - 1]) : 0) + "%"
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 10
                    }

                    Repeater {
                        model: [
                            { glyph: "dashboard", fn: function () { island.expanded = false; root.dashboardVisible = true } },
                            { glyph: "tune", fn: function () { island.expanded = false; root.controlVisible = true } }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: 24; height: 24; radius: 12
                            color: qaMa.containsMouse ? root.fillActive : root.fillIdle
                            Behavior on color { CAnim { ms: 120 } }
                            IconText {
                                anchors.centerIn: parent
                                text: parent.modelData.glyph
                                font.pixelSize: 14
                                color: qaMa.containsMouse ? root.seal : root.ink
                            }
                            MouseArea {
                                id: qaMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: parent.modelData.fn()
                            }
                        }
                    }
                }
            }

            // Second row: Media controls (when media is playing)
            Row {
                visible: island.mode === "media"
                width: parent.width
                height: 52
                spacing: 12

                ClippingRectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48; height: 48; radius: root.tileRadius
                    color: root.fillIdle
                    Image {
                        anchors.fill: parent
                        source: island.activePlayer && island.activePlayer.trackArtUrl ? island.activePlayer.trackArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(96, 96)
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - 48 - 12 - mediaBtns.width - 12)
                    spacing: 2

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
                    UiText {
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: island.activePlayer ? String(island.activePlayer.trackArtist || "") : ""
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 10
                    }
                }

                Row {
                    id: mediaBtns
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Repeater {
                        model: [
                            { glyph: "skip_previous", fn: function () { if (island.activePlayer) island.activePlayer.previous() } },
                            { glyph: island.activePlayer && island.activePlayer.isPlaying ? "pause" : "play_arrow", fn: function () { if (island.activePlayer) island.activePlayer.togglePlaying() } },
                            { glyph: "skip_next", fn: function () { if (island.activePlayer) island.activePlayer.next() } }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: 28; height: 24; radius: root.tileRadius - 2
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

            // Second row: Recording / Dictation controls
            Row {
                visible: island.mode === "record" || island.mode === "vox"
                width: parent.width
                height: 34
                spacing: 10

                UiText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - stopBtn.width - 10)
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
}

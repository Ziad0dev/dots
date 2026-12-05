import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import "modules"

// Dynamic Island melted into Rise's frame band via FrameCard: active when
// auto-hide (`styleAutoHide`) and `styleDynamicIsland` are on (replaces the
// hover-revealed full bar). At rest it tucks flush into the frame edge; hover
// springs it open into a borderless command capsule with workspaces, clock,
// PipeWire audio, tray, notifications, seekable media deck, live telemetry,
// and direct panel / toggle integration.
PanelWindow {
    id: island
    required property var root

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-island"

    readonly property var mon: screen ? Hyprland.monitorFor(screen) : null
    readonly property var ws: mon ? mon.activeWorkspace : null
    readonly property int activeWsId: ws ? ws.id : 1
    readonly property bool fullscreen: !!ws && ws.hasFullscreen
    readonly property bool onBottom: root.barPosition === "bottom"

    readonly property var workspaces: {
        var list = Hyprland.workspaces ? Hyprland.workspaces.values : []
        var out = []
        for (var i = 0; i < list.length; i++) {
            var w = list[i]
            if (w && w.id > 0) out.push(w)
        }
        out.sort(function (a, b) { return a.id - b.id })
        return out.slice(0, 8)
    }

    readonly property int activeWsIdx: {
        for (var i = 0; i < workspaces.length; i++) {
            if (workspaces[i].id === activeWsId) return i
        }
        return 0
    }

    // Native Rise media & PipeWire services
    MprisSelect { id: sel }
    AudioData { id: audio }

    readonly property var activePlayer: sel.player
    readonly property bool mediaPlaying: sel.playing
    readonly property bool mediaAvailable: sel.active
    readonly property bool recActive: root.screenRecording
    readonly property bool voxActive: root.voxAvailable && root.voxState !== "" && root.voxState !== "idle"

    // Live notification toast preview
    property var toastNotif: null
    readonly property bool notifActive: toastNotif !== null

    Connections {
        target: island.root.notifService
        function onReceived(entry) {
            if (!entry || island.root.notifSilenced) return
            island.toastNotif = entry
            toastTimer.restart()
            if (island.visible) sweepAnim.restart()
        }
    }

    Timer {
        id: toastTimer
        interval: 4500
        onTriggered: {
            if (!island.expanded) island.toastNotif = null
        }
    }

    // Mode priority: recording > dictation > fresh notification > media > idle
    readonly property string compactMode: recActive ? "record"
        : voxActive ? "vox"
        : notifActive ? "notif"
        : mediaPlaying ? "media"
        : "idle"

    readonly property string expandedStage: recActive ? "record"
        : voxActive ? "vox"
        : notifActive ? "notif"
        : mediaAvailable ? "media"
        : "none"

    property bool expanded: false
    property real mediaPos: 0
    property real mediaLen: 0
    readonly property real mediaProgress: mediaLen > 0 ? Math.max(0, Math.min(1, mediaPos / mediaLen)) : 0

    function fmtTime(sec) {
        var s = Math.max(0, Math.floor(Number(sec) || 0))
        var m = Math.floor(s / 60)
        var r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    function openPanel(flag) {
        island.expanded = false
        island.toastNotif = null
        if (island.screen) root.activatePopupScreen(island.screen)
        root[flag] = true
    }

    function stepWorkspace(delta) {
        if (workspaces.length < 2) return
        var nextIdx = (activeWsIdx + delta + workspaces.length) % workspaces.length
        root.gotoWorkspace(workspaces[nextIdx].id)
    }

    function stepVolume(delta) {
        if (!audio.sink || !audio.sink.audio) return
        audio.sink.audio.volume = Math.max(0, Math.min(1.5, audio.sink.audio.volume + delta))
    }

    Process {
        id: dndToggleProc
        command: ["bash", "-c", "if command -v dots-toggle-notification-silencing >/dev/null 2>&1; then exec dots-toggle-notification-silencing; fi; exec dots toggle notification silencing"]
        onExited: island.root.refreshStatusIndicators()
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // Polls track position only while expanded with an active player (zero idle cost)
    Timer {
        interval: 1000
        running: island.visible && island.expanded && island.expandedStage === "media" && island.activePlayer !== null
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            var p = island.activePlayer
            if (p && p.length > 0) {
                island.mediaPos = p.position || 0
                island.mediaLen = p.length || 0
            } else {
                island.mediaPos = 0
                island.mediaLen = 0
            }
        }
    }

    readonly property bool otherOverlayOpen: root.anyPopupVisible
        || root.appLauncherVisible || root.clipboardVisible
        || root.overviewVisible || root.gameBarVisible

    // Active when auto-hide + Dynamic Island are on; yields cleanly to popups & fullscreen.
    readonly property bool shown: root.styleDynamicIsland && root.styleAutoHide
        && !fullscreen && !otherOverlayOpen && root.barStyle !== "island"
    property real reveal: shown ? 1 : 0
    Behavior on reveal { Anim { kind: shown ? "spatial" : "exit" } }
    visible: reveal > 0.01

    // Secondary guard when the compositor drops the layer surface without
    // replacing the ShellScreen (output reset / DPMS): toggle visible through
    // its binding so QuickShell recreates the backing layer-shell window.
    property int recoverAttempts: 0
    onBackingWindowVisibleChanged: if (backingWindowVisible) recoverAttempts = 0
    Connections {
        target: island
        function onResourcesLost() { if (island.reveal > 0.01) recoverTimer.restart() }
        function onClosed() { if (island.reveal > 0.01) recoverTimer.restart() }
    }
    Timer {
        id: recoverTimer
        interval: 750
        repeat: false
        onTriggered: {
            if (!island.screen || island.screen.name === ""
                || island.screen.width <= 0 || island.screen.height <= 0) return
            if (island.reveal <= 0.01 || island.backingWindowVisible) return
            island.recoverAttempts++
            console.warn("[DynamicIsland] window lost; recreating layer window (attempt "
                + island.recoverAttempts + "/3)")
            island.expanded = false
            island.visible = false
            island.visible = Qt.binding(function () { return island.reveal > 0.01 })
            if (island.recoverAttempts < 3) recoverVerifyTimer.restart()
        }
    }
    Timer {
        id: recoverVerifyTimer
        interval: 1200
        repeat: false
        onTriggered: {
            if (island.reveal > 0.01 && !island.backingWindowVisible
                && island.recoverAttempts < 3) {
                recoverTimer.restart()
            }
        }
    }

    mask: Region {
        Region { item: island.visible ? hoverZone : null }
    }

    Timer {
        id: collapseTimer
        interval: 340
        onTriggered: {
            island.expanded = false
            if (!toastTimer.running) island.toastNotif = null
        }
    }

    onExpandedChanged: if (expanded) sweepAnim.restart()
    onCompactModeChanged: if (visible) sweepAnim.restart()

    readonly property color modeAccent: compactMode === "record" ? root.barAlert : root.seal

    readonly property int compactW: {
        if (compactMode === "record") return 134
        if (compactMode === "vox") return 156
        if (compactMode === "notif") return 268
        if (compactMode === "media") return 234
        return (root.notifCount > 0 || root.notifSilenced || audio.muted) ? 148 : 124
    }

    readonly property int targetW: expanded ? 568 : compactW
    readonly property int targetH: {
        if (!expanded) return 22
        if (expandedStage === "media") return 148
        if (expandedStage === "notif") return 136
        if (expandedStage === "record" || expandedStage === "vox") return 122
        return 81
    }

    FrameCard {
        root: island.root
        card: pill
        reveal: island.reveal
        edge: "bar"
        screenName: island.screen ? island.screen.name : ""
    }

    // Covers both `pill` and the frame-thickness gap between `pill` and the
    // screen edge so hovering the edge pixels never drops hover when `pill.y`
    // shifts by `frameThickness` on expand.
    Item {
        id: hoverZone
        x: pill.x
        width: pill.width
        y: island.onBottom ? pill.y : 0
        height: island.onBottom ? Math.max(0, parent.height - pill.y) : (pill.y + pill.height)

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
    }

    Rectangle {
        id: pill
        x: Math.round((parent.width - width) / 2)
        y: island.onBottom
            ? parent.height - height - (root.frameOn ? (island.expanded ? root.frameThickness : 0) : 8)
            : (root.frameOn ? (island.expanded ? root.frameThickness : 0) : 8)
        width: island.targetW
        height: island.targetH
        radius: root.frameOn ? (island.expanded ? root.panelRadius : 11) : (island.expanded ? 20 : 11)

        // All four dimensions share the same overshoot-free curve so FrameBlobs
        // doesn't wobble or pinch while expanding/collapsing.
        Behavior on width { Anim { kind: "size" } }
        Behavior on height { Anim { kind: "size" } }
        Behavior on y { Anim { kind: "size" } }
        Behavior on radius { Anim { kind: "size" } }

        opacity: island.reveal
        color: root.frameCardBg
        border.width: root.frameCardBorderW
        border.color: island.compactMode === "record" ? root.barAlert : root.pillBorder
        PillShadow { theme: root; visible: root.styleShadow && !root.frameOn }
        clip: true

        // ── Ambient living wash (blurred album art or subtle accent aura; zero boxes) ──
        Item {
            id: ambientArtLayer
            anchors.fill: parent
            z: 0
            opacity: island.expanded && island.expandedStage === "media" && artBackdrop.status === Image.Ready ? 0.18 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

            Image {
                id: artBackdrop
                anchors.fill: parent
                source: island.expanded && island.expandedStage === "media" && island.activePlayer && island.activePlayer.trackArtUrl
                    ? island.activePlayer.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(96, 96)
                asynchronous: true
                visible: false
            }

            MultiEffect {
                anchors.fill: parent
                source: artBackdrop
                blurEnabled: true
                blurMax: 48
                blur: 0.85
                saturation: 0.35
            }
        }

        // Subtle directional accent glow for recording / dictation / notification
        Rectangle {
            anchors.fill: parent
            z: 0
            opacity: (island.compactMode === "record" || island.compactMode === "vox" || island.compactMode === "notif")
                ? (island.expanded ? 0.12 : 0.08) : 0
            visible: opacity > 0.005
            Behavior on opacity { NumberAnimation { duration: 260 } }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: island.modeAccent }
                GradientStop { position: 0.55; color: "transparent" }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // One-shot specular sheen along the outer rim on morph / mode change
        Rectangle {
            id: lightSweep
            z: 20
            y: island.onBottom ? 0 : parent.height - 2
            x: -width
            width: Math.max(90, parent.width * 0.36)
            height: 2
            radius: 1
            opacity: 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: island.modeAccent }
                GradientStop { position: 1.0; color: "transparent" }
            }

            SequentialAnimation {
                id: sweepAnim
                ParallelAnimation {
                    NumberAnimation { target: lightSweep; property: "x"; from: -lightSweep.width; to: pill.width; duration: 640; easing.type: Easing.InOutCubic }
                    SequentialAnimation {
                        NumberAnimation { target: lightSweep; property: "opacity"; from: 0; to: 0.80; duration: 150 }
                        NumberAnimation { target: lightSweep; property: "opacity"; to: 0; duration: 490; easing.type: Easing.OutQuad }
                    }
                }
            }
        }

        // Subtle glass rim only when standalone (not melted into frame)
        Rectangle {
            visible: root.liquidGlass && !root.frameOn
            z: 10
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 1
            height: 1
            color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.16)
        }

        // Scroll on compact notch adjusts volume directly
        WheelHandler {
            enabled: !island.expanded
            onWheel: (ev) => {
                island.stepVolume(ev.angleDelta.y > 0 ? 0.05 : -0.05)
            }
        }

        // ══════════════════════════════════════════════════════════════════════
        // COMPACT NOTCH (tucked flush into the frame edge, zero window overlap)
        // ══════════════════════════════════════════════════════════════════════
        Row {
            id: compactRow
            z: 2
            anchors.centerIn: parent
            spacing: 7
            opacity: island.expanded ? 0 : 1
            scale: island.expanded ? 0.92 : 1.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            // ── Idle: workspace dot + number · clock · subtle status flags ──
            Rectangle {
                visible: island.compactMode === "idle"
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: root.seal
            }
            UiText {
                visible: island.compactMode === "idle"
                anchors.verticalCenter: parent.verticalCenter
                text: String(island.activeWsId)
                color: root.sumi
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }
            Rectangle {
                visible: island.compactMode === "idle"
                anchors.verticalCenter: parent.verticalCenter
                width: 1; height: 9
                color: root.sep
            }
            UiText {
                visible: island.compactMode === "idle"
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatTime(clock.date, root.clock12h ? "h:mm ap" : "HH:mm")
                color: root.ink
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }
            IconText {
                visible: island.compactMode === "idle" && audio.muted
                anchors.verticalCenter: parent.verticalCenter
                text: "volume_off"
                font.pixelSize: 11
                color: root.sumi
            }
            IconText {
                visible: island.compactMode === "idle" && root.notifSilenced
                anchors.verticalCenter: parent.verticalCenter
                text: "notifications_off"
                font.pixelSize: 11
                color: root.seal
            }
            Rectangle {
                visible: island.compactMode === "idle" && root.notifCount > 0 && !root.notifSilenced
                anchors.verticalCenter: parent.verticalCenter
                width: 5; height: 5; radius: 2.5
                color: root.seal
            }

            // ── Recording ──
            IconText {
                visible: island.compactMode === "record"
                anchors.verticalCenter: parent.verticalCenter
                text: "fiber_manual_record"
                fill: 1
                font.pixelSize: 11
                color: root.barAlert
                SequentialAnimation on opacity {
                    running: island.visible && island.compactMode === "record"
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: 600 }
                    NumberAnimation { to: 1.0; duration: 600 }
                }
            }
            UiText {
                visible: island.compactMode === "record"
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "REC " + island.fmtTime(root.screenRecordingElapsed)
                color: root.ink
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }

            // ── Dictation ──
            IconText {
                visible: island.compactMode === "vox"
                anchors.verticalCenter: parent.verticalCenter
                text: "mic"
                fill: 1
                font.pixelSize: 12
                color: root.seal
            }
            UiText {
                visible: island.compactMode === "vox"
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.voxState
                color: root.ink
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }

            // ── Live Notification Toast ──
            Rectangle {
                visible: island.compactMode === "notif"
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: root.seal
            }
            UiText {
                visible: island.compactMode === "notif"
                anchors.verticalCenter: parent.verticalCenter
                width: 224
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: island.toastNotif
                    ? ((island.toastNotif.appName ? island.toastNotif.appName + " · " : "") + (island.toastNotif.summary || "Notification"))
                    : ""
                color: root.ink
                font.family: root.mono
                font.pixelSize: 10
                font.weight: Font.Medium
            }

            // ── Media: circular mini art + title + 5-bar micro equalizer ──
            ClippingRectangle {
                visible: island.compactMode === "media"
                anchors.verticalCenter: parent.verticalCenter
                width: 15; height: 15; radius: 7.5
                color: root.fillIdle
                Image {
                    anchors.fill: parent
                    source: island.activePlayer && island.activePlayer.trackArtUrl ? island.activePlayer.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(32, 32)
                    asynchronous: true
                }
            }
            UiText {
                visible: island.compactMode === "media"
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
                visible: island.compactMode === "media"
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: 5
                    delegate: Rectangle {
                        required property int index
                        width: 2
                        height: 4 + (index % 3) * 3
                        radius: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.seal
                        SequentialAnimation on height {
                            running: island.visible && island.compactMode === "media" && !island.expanded
                            loops: Animation.Infinite
                            NumberAnimation { to: 11; duration: 250 + index * 70; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 3;  duration: 250 + index * 60; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }
        }

        // ══════════════════════════════════════════════════════════════════════
        // EXPANDED COMMAND CAPSULE (borderless, unified surface, zero nested boxes)
        // ══════════════════════════════════════════════════════════════════════
        Column {
            id: expandedCol
            z: 2
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 9
            anchors.bottomMargin: 9
            spacing: 6

            opacity: island.expanded ? 1 : 0
            scale: island.expanded ? 1.0 : 0.96
            visible: opacity > 0.01
            transform: Translate {
                y: island.expanded ? 0 : (island.onBottom ? 5 : -5)
                Behavior on y { SpringAnimation { spring: 5.0; damping: 0.42; epsilon: 0.1 } }
            }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: 5.0; damping: 0.42; epsilon: 0.005 } }

            // ── Row 1: Workspaces · Clock & Date · Audio + Tray + Notifications ──
            Item {
                width: parent.width
                height: 28

                // Left: borderless morphing workspaces (click via root.gotoWorkspace, scroll to cycle)
                Row {
                    id: wsRow
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    WheelHandler {
                        onWheel: (ev) => island.stepWorkspace(ev.angleDelta.y > 0 ? -1 : 1)
                    }

                    Repeater {
                        model: island.workspaces
                        delegate: Item {
                            id: wsItem
                            required property var modelData
                            readonly property bool isCurrent: modelData.id === island.activeWsId
                            width: isCurrent ? 26 : 18
                            height: 22
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on width { SpringAnimation { spring: 6.0; damping: 0.42; epsilon: 0.2 } }

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width
                                height: wsItem.isCurrent ? 20 : 18
                                radius: 10
                                color: wsItem.isCurrent ? root.seal : (wsMa.containsMouse ? root.fillHover : "transparent")
                                Behavior on color { CAnim { ms: 120 } }
                            }

                            UiText {
                                anchors.centerIn: parent
                                text: String(wsItem.modelData.id)
                                color: wsItem.isCurrent ? root.paper : (wsMa.containsMouse ? root.ink : root.sumi)
                                font.family: root.mono
                                font.pixelSize: 10
                                font.weight: wsItem.isCurrent ? Font.Bold : Font.Medium
                                Behavior on color { CAnim { ms: 120 } }
                            }

                            MouseArea {
                                id: wsMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: island.root.gotoWorkspace(wsItem.modelData.id)
                            }
                        }
                    }
                }

                // Center: expressive typography clock + date (LMB Calendar, RMB Dashboard)
                Item {
                    anchors.centerIn: parent
                    width: clockRow.implicitWidth + 16
                    height: 26

                    Rectangle {
                        anchors.fill: parent
                        radius: 13
                        color: clockMa.containsMouse ? root.fillHover : "transparent"
                        Behavior on color { CAnim { ms: 120 } }
                    }

                    Row {
                        id: clockRow
                        anchors.centerIn: parent
                        spacing: 7
                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatTime(clock.date, root.clock12h ? "h:mm ap" : "HH:mm")
                            color: root.ink
                            font.family: root.mono
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3; height: 3; radius: 1.5
                            color: root.seal
                        }
                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Qt.formatDate(clock.date, "ddd d MMM").toUpperCase()
                            color: root.sumi
                            font.family: root.mono
                            font.pixelSize: 10
                            font.letterSpacing: 0.6
                        }
                    }

                    MouseArea {
                        id: clockMa
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (m) => island.openPanel(m.button === Qt.RightButton ? "dashboardVisible" : "calendarVisible")
                    }
                }

                // Right: PipeWire volume · live SystemTray · Notifications
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    // Volume (LMB mute, RMB Volume panel, wheel ±5%)
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: volRow.implicitWidth + 8
                        height: 24

                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: volMa.containsMouse ? root.fillHover : "transparent"
                            Behavior on color { CAnim { ms: 120 } }
                        }

                        Row {
                            id: volRow
                            anchors.centerIn: parent
                            spacing: 4
                            IconText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: audio.muted || audio.volume === 0 ? "volume_off" : audio.volume < 45 ? "volume_down" : "volume_up"
                                font.pixelSize: 14
                                color: audio.muted ? root.sumi : root.seal
                            }
                            UiText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: audio.volume + "%"
                                color: audio.muted ? root.sumi : root.ink
                                font.family: root.mono
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: volMa
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (m) => {
                                if (m.button === Qt.RightButton) {
                                    island.openPanel("volVisible")
                                } else if (audio.sink && audio.sink.audio) {
                                    audio.sink.audio.muted = !audio.sink.audio.muted
                                }
                            }
                            onWheel: (w) => island.stepVolume(w.angleDelta.y > 0 ? 0.05 : -0.05)
                        }
                    }

                    // Compact SystemTray icons (up to 4 inline)
                    Row {
                        visible: SystemTray.items && SystemTray.items.values.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Repeater {
                            model: SystemTray.items
                            delegate: Item {
                                required property var modelData
                                required property int index
                                visible: index < 4
                                width: visible ? 16 : 0
                                height: 16
                                anchors.verticalCenter: parent.verticalCenter
                                Image {
                                    anchors.fill: parent
                                    source: parent.modelData.icon
                                    sourceSize: Qt.size(32, 32)
                                    smooth: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (m) => {
                                        var it = parent.modelData
                                        if (m.button === Qt.RightButton || it.onlyMenu) {
                                            if (it.hasMenu) {
                                                var p = parent.mapToItem(null, 0, parent.height + 6)
                                                it.display(island, p.x, p.y)
                                            }
                                        } else {
                                            it.activate()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Notifications bell + unread count (LMB panel, RMB DND toggle)
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: notifRow.implicitWidth + 8
                        height: 24

                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: notifMa.containsMouse ? root.fillHover : "transparent"
                            Behavior on color { CAnim { ms: 120 } }
                        }

                        Row {
                            id: notifRow
                            anchors.centerIn: parent
                            spacing: 3
                            IconText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.notifSilenced ? "notifications_off" : (root.notifCount > 0 ? "notifications_active" : "notifications")
                                font.pixelSize: 14
                                color: (root.notifSilenced || root.notifCount > 0 || notifMa.containsMouse) ? root.seal : root.sumi
                            }
                            UiText {
                                visible: root.notifCount > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(root.notifCount)
                                color: root.seal
                                font.family: root.mono
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }

                        MouseArea {
                            id: notifMa
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (m) => {
                                if (m.button === Qt.RightButton) {
                                    dndToggleProc.running = false
                                    dndToggleProc.running = true
                                } else {
                                    island.openPanel("notifVisible")
                                }
                            }
                        }
                    }
                }
            }

            // ── Row 2: Contextual Live Stage (Media / Notification / Recording / Vox) ──
            Rectangle {
                visible: island.expandedStage !== "none"
                width: parent.width
                height: 1
                color: root.sep
            }

            // Stage A: Media Deck (art + track/artist + seekable scrubber + borderless transport)
            Row {
                visible: island.expandedStage === "media"
                width: parent.width
                height: 54
                spacing: 12

                // Borderless rounded album art (click opens full MPRIS panel)
                ClippingRectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48; height: 48
                    radius: Math.max(8, root.tileRadius)
                    color: root.fillIdle

                    Image {
                        anchors.fill: parent
                        source: island.activePlayer && island.activePlayer.trackArtUrl ? island.activePlayer.trackArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(96, 96)
                        asynchronous: true
                    }

                    IconText {
                        visible: !island.activePlayer || !island.activePlayer.trackArtUrl
                        anchors.centerIn: parent
                        text: "music_note"
                        font.pixelSize: 20
                        color: root.sumi
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: island.openPanel("mprisVisible")
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - 48 - 12 - mediaBtns.width - 12)
                    spacing: 3

                    Item {
                        width: parent.width
                        height: 15
                        UiText {
                            anchors.fill: parent
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: island.activePlayer ? String(island.activePlayer.trackTitle || "Unknown track") : ""
                            color: root.ink
                            font.family: root.mono
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: island.openPanel("mprisVisible")
                        }
                    }

                    UiText {
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: island.activePlayer ? String(island.activePlayer.trackArtist || island.activePlayer.identity || "") : ""
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 10
                    }

                    // Interactive seekable scrubber + timestamps
                    Row {
                        width: parent.width
                        spacing: 7
                        visible: island.mediaLen > 0

                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: island.fmtTime(island.mediaPos)
                            color: root.sumiHi
                            font.family: root.mono
                            font.pixelSize: 9
                        }

                        Item {
                            id: seekBar
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(40, parent.width - 68)
                            height: 12

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                height: seekMa.containsMouse ? 4 : 3
                                radius: 2
                                color: root.sep
                                Behavior on height { NumberAnimation { duration: 120 } }

                                Rectangle {
                                    width: parent.width * island.mediaProgress
                                    height: parent.height
                                    radius: 2
                                    color: root.seal
                                    Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                                }
                            }

                            Rectangle {
                                visible: seekMa.containsMouse && island.activePlayer && island.activePlayer.canSeek
                                anchors.verticalCenter: parent.verticalCenter
                                x: Math.max(0, Math.min(parent.width - width, parent.width * island.mediaProgress - width / 2))
                                width: 8; height: 8; radius: 4
                                color: root.seal
                            }

                            MouseArea {
                                id: seekMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: island.activePlayer && island.activePlayer.canSeek ? Qt.PointingHandCursor : Qt.ArrowCursor
                                function seekAt(mx) {
                                    var p = island.activePlayer
                                    if (!p || !p.canSeek || p.length <= 0) return
                                    var frac = Math.max(0, Math.min(1, mx / width))
                                    p.position = frac * p.length
                                    island.mediaPos = frac * p.length
                                }
                                onClicked: (m) => seekAt(m.x)
                                onPositionChanged: (m) => { if (pressed) seekAt(m.x) }
                            }
                        }

                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: island.fmtTime(island.mediaLen)
                            color: root.sumiHi
                            font.family: root.mono
                            font.pixelSize: 9
                        }
                    }
                }

                // Borderless transport controls (static model avoids rebuilding buttons on play/pause)
                Row {
                    id: mediaBtns
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Repeater {
                        model: ["prev", "play", "next"]
                        delegate: Item {
                            required property string modelData
                            readonly property bool mainBtn: modelData === "play"
                            width: mainBtn ? 32 : 26
                            height: 32

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.mainBtn ? 30 : 24
                                height: parent.mainBtn ? 30 : 24
                                radius: width / 2
                                color: parent.mainBtn
                                    ? (ctrlMa.containsMouse ? root.fillPrimaryHover : root.seal)
                                    : (ctrlMa.containsMouse ? root.fillHover : "transparent")
                                scale: ctrlMa.containsMouse ? 1.08 : 1.0
                                Behavior on color { CAnim { ms: 120 } }
                                Behavior on scale { SpringAnimation { spring: 6.0; damping: 0.36 } }
                            }

                            IconText {
                                anchors.centerIn: parent
                                text: parent.modelData === "prev" ? "skip_previous"
                                    : parent.modelData === "next" ? "skip_next"
                                    : (island.mediaPlaying ? "pause" : "play_arrow")
                                fill: 1
                                color: parent.mainBtn ? root.paper : (ctrlMa.containsMouse ? root.seal : root.ink)
                                font.pixelSize: parent.mainBtn ? 18 : 16
                            }

                            MouseArea {
                                id: ctrlMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    var p = island.activePlayer
                                    if (!p) return
                                    if (parent.modelData === "prev") p.previous()
                                    else if (parent.modelData === "next") p.next()
                                    else p.togglePlaying()
                                }
                            }
                        }
                    }
                }
            }

            // Stage B: Fresh Notification Preview
            Row {
                visible: island.expandedStage === "notif"
                width: parent.width
                height: 42
                spacing: 12

                IconText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "notifications_active"
                    fill: 1
                    font.pixelSize: 20
                    color: root.seal
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - 20 - 12 - notifActs.width - 12)
                    spacing: 2

                    UiText {
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: island.toastNotif
                            ? ((island.toastNotif.appName ? island.toastNotif.appName + " · " : "") + (island.toastNotif.summary || "Notification"))
                            : ""
                        color: root.ink
                        font.family: root.mono
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    UiText {
                        visible: text !== ""
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: island.toastNotif && island.toastNotif.body ? String(island.toastNotif.body).replace(/\s+/g, " ").trim() : ""
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 10
                    }
                }

                Row {
                    id: notifActs
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Item {
                        width: 28; height: 28
                        Rectangle { anchors.fill: parent; radius: 14; color: openNotifMa.containsMouse ? root.fillHover : "transparent" }
                        IconText { anchors.centerIn: parent; text: "open_in_new"; font.pixelSize: 15; color: openNotifMa.containsMouse ? root.seal : root.ink }
                        MouseArea {
                            id: openNotifMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: island.openPanel("notifVisible")
                        }
                    }
                    Item {
                        width: 28; height: 28
                        Rectangle { anchors.fill: parent; radius: 14; color: dismissNotifMa.containsMouse ? root.fillHover : "transparent" }
                        IconText { anchors.centerIn: parent; text: "close"; font.pixelSize: 15; color: dismissNotifMa.containsMouse ? root.barAlert : root.sumi }
                        MouseArea {
                            id: dismissNotifMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { toastTimer.stop(); island.toastNotif = null }
                        }
                    }
                }
            }

            // Stage C: Recording / Dictation Live Strip
            Row {
                visible: island.expandedStage === "record" || island.expandedStage === "vox"
                width: parent.width
                height: 28
                spacing: 10

                IconText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: island.expandedStage === "record" ? "fiber_manual_record" : "mic"
                    fill: 1
                    font.pixelSize: 15
                    color: island.expandedStage === "record" ? root.barAlert : root.seal
                }

                UiText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - 15 - 10 - stopBtn.width - 10)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: island.expandedStage === "record"
                        ? ("Screen recording · " + island.fmtTime(root.screenRecordingElapsed))
                        : ("Dictation · " + root.voxState + (root.voxHint ? " · " + root.voxHint : ""))
                    color: root.ink
                    font.family: root.mono
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

                Item {
                    id: stopBtn
                    anchors.verticalCenter: parent.verticalCenter
                    width: 62; height: 24

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: Qt.rgba(root.barAlert.r, root.barAlert.g, root.barAlert.b, actMa.containsMouse ? 0.28 : 0.14)
                        Behavior on color { CAnim { ms: 120 } }
                    }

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
                            if (island.expandedStage === "record") Quickshell.execDetached(["dots-capture-screenrecording"])
                            else Quickshell.execDetached(["voxtype", "toggle"])
                        }
                    }
                }
            }

            // ── Row 3: Unified Telemetry & Quick Actions Footer (borderless) ──
            Rectangle {
                width: parent.width
                height: 1
                color: root.sep
            }

            Item {
                width: parent.width
                height: 22

                // Left: clickable telemetry with subtle 2px accent underline (zero boxes)
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    // Static descriptors so live telemetry updates don't destroy/recreate delegates every tick
                    Repeater {
                        model: [
                            { label: "CPU", prop: "systemCpuPercent", unit: "%", warn: 80, panel: "cpuVisible", showProp: "" },
                            { label: "MEM", prop: "systemMemPercent", unit: "%", warn: 88, panel: "memVisible", showProp: "" },
                            { label: "GPU", prop: "gpuPercent", unit: "%", warn: 85, panel: "gpuVisible", showProp: "gpuAvailable" },
                            { label: "", prop: "cpuTemperatureC", unit: "°", warn: 82, panel: "thermalVisible", showProp: "cpuTemperatureAvailable" }
                        ]
                        delegate: Item {
                            required property var modelData
                            readonly property real val: Number(root[modelData.prop]) || 0
                            readonly property bool shownStat: modelData.showProp === "" || !!root[modelData.showProp]
                            readonly property bool hot: val >= modelData.warn
                            visible: shownStat
                            width: visible ? statCol.implicitWidth : 0
                            height: 20
                            anchors.verticalCenter: parent.verticalCenter

                            Column {
                                id: statCol
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Row {
                                    spacing: 3
                                    UiText {
                                        visible: modelData.label !== ""
                                        text: modelData.label
                                        color: statMa.containsMouse ? root.ink : root.sumi
                                        font.family: root.mono
                                        font.pixelSize: 9
                                    }
                                    UiText {
                                        text: Math.round(val) + modelData.unit
                                        color: hot ? root.barAlert : (statMa.containsMouse ? root.seal : root.ink)
                                        font.family: root.mono
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                    }
                                }
                                // Whisper-thin 2px progress hairline for percentage gauges
                                Rectangle {
                                    visible: modelData.unit === "%"
                                    width: parent.width
                                    height: 2
                                    radius: 1
                                    color: root.sep
                                    Rectangle {
                                        width: parent.width * Math.max(0, Math.min(1, val / 100))
                                        height: parent.height
                                        radius: 1
                                        color: hot ? root.barAlert : root.seal
                                        Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }

                            MouseArea {
                                id: statMa
                                anchors.fill: parent
                                anchors.margins: -3
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: island.openPanel(modelData.panel)
                            }
                        }
                    }

                    // Active window whisper (when idle and space permits)
                    UiText {
                        visible: island.expandedStage === "none"
                            && ToplevelManager.activeToplevel !== null
                            && String(ToplevelManager.activeToplevel.title || "") !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        width: 118
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: ToplevelManager.activeToplevel ? String(ToplevelManager.activeToplevel.title || "") : ""
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 9
                    }
                }

                // Right: borderless status toggles & panel launchers
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    // Network status → NetworkPanel
                    Item {
                        width: 24; height: 22
                        Rectangle { anchors.fill: parent; radius: 11; color: netMa.containsMouse ? root.fillHover : "transparent" }
                        IconText {
                            anchors.centerIn: parent
                            text: root.networkMode === "ethernet" ? "lan" : root.networkMode === "wifi" ? "wifi" : "wifi_off"
                            font.pixelSize: 14
                            color: root.networkMode === "none" ? root.barAlert : (netMa.containsMouse ? root.seal : root.sumi)
                        }
                        MouseArea {
                            id: netMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: island.openPanel("networkVisible")
                        }
                    }

                    // Idle Inhibitor / Caffeine direct toggle
                    Item {
                        width: 24; height: 22
                        Rectangle { anchors.fill: parent; radius: 11; color: idleMa.containsMouse ? root.fillHover : "transparent" }
                        IconText {
                            anchors.centerIn: parent
                            text: root.idleInhibited ? "coffee" : "bedtime"
                            font.pixelSize: 14
                            color: root.idleInhibited || idleMa.containsMouse ? root.seal : root.sumi
                        }
                        MouseArea {
                            id: idleMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.idleInhibited = !root.idleInhibited
                        }
                    }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 1; height: 11
                        color: root.sep
                    }

                    // Panel launchers: Launcher · Dashboard · Control Center · Session
                    Repeater {
                        model: [
                            { glyph: "apps", panel: "appLauncherVisible" },
                            { glyph: "space_dashboard", panel: "dashboardVisible" },
                            { glyph: "tune", panel: "controlVisible" },
                            { glyph: "power_settings_new", panel: "sessionVisible" }
                        ]
                        delegate: Item {
                            required property var modelData
                            width: 24; height: 22
                            Rectangle {
                                anchors.fill: parent
                                radius: 11
                                color: qaMa.containsMouse ? root.fillHover : "transparent"
                                Behavior on color { CAnim { ms: 120 } }
                            }
                            IconText {
                                anchors.centerIn: parent
                                text: parent.modelData.glyph
                                font.pixelSize: 14
                                color: qaMa.containsMouse ? root.seal : root.ink
                                Behavior on color { CAnim { ms: 120 } }
                            }
                            MouseArea {
                                id: qaMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: island.openPanel(parent.modelData.panel)
                            }
                        }
                    }
                }
            }
        }
    }
}

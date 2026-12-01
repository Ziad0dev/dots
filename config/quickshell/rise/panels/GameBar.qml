import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import "../modules"

// Game Bar (after Ryoku's): an overlay over whatever runs on the focused
// monitor, usually a fullscreen game. A strip of widget buttons at the top
// and one card per open widget: capture, resources, tasks, media, sound.
// SUPER + CTRL + SHIFT + G or `qs -c rise ipc call gamebar toggle`.
//
// It never takes keyboard focus, so the game keeps its input, and it takes
// the pointer only where the strip and the cards are drawn (the mask below).
// Nothing of it exists while closed: VariantRoot loads it lazily. The set of
// open cards is kept in ~/.local/state/dots/gamebar.json.
PanelWindow {
    id: bar
    required property var root

    // the monitor it was opened on; opening a panel elsewhere doesn't move it.
    // Set, not bound: it's created lazily once gameBarVisible is already true,
    // so the first opening is Component.onCompleted, a later one (while
    // PanelLife still keeps it) the change handler.
    property var openedOn: null
    Component.onCompleted: { openedOn = root.activePopupScreen; loaded = true }
    Connections {
        target: bar.root
        function onGameBarVisibleChanged() { if (bar.root.gameBarVisible) bar.openedOn = bar.root.activePopupScreen }
    }
    screen: openedOn
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-gamebar"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // input only over the strip and the cards; clicks elsewhere reach the game
    mask: Region {
        item: strip
        Region { item: cardRow }
    }

    property bool loaded: false
    // hidden for a moment while a screenshot runs, so it's never in its own shot
    property bool capturing: false
    property real reveal: loaded && root.gameBarVisible && !capturing ? 1 : 0
    Behavior on reveal { Anim { kind: root.gameBarVisible ? "spatial" : "exit" } }
    visible: reveal > 0.001

    // ── open cards, remembered between openings ──
    readonly property var widgets: [
        { id: "capture", glyph: "photo_camera", label: "Capture" },
        { id: "resources", glyph: "monitoring", label: "Resources" },
        { id: "tasks", glyph: "list_alt", label: "Tasks" },
        { id: "media", glyph: "music_note", label: "Media" },
        { id: "audio", glyph: "volume_up", label: "Sound" }
    ]
    property var openCards: ["resources", "media"]

    function isOpen(id) { return openCards.indexOf(id) >= 0 }
    function toggleCard(id) {
        var next = openCards.slice()
        var i = next.indexOf(id)
        if (i >= 0) next.splice(i, 1); else next.push(id)
        // keep the strip's order, whatever order they were opened in
        openCards = widgets.map(function (w) { return w.id }).filter(function (w) { return next.indexOf(w) >= 0 })
        stateFile.setText(JSON.stringify({ cards: openCards }) + "\n")
    }

    FileView {
        id: stateFile
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/dots/gamebar.json"
        printErrors: false
        onLoaded: {
            try {
                var d = JSON.parse(text())
                var known = bar.widgets.map(function (w) { return w.id })
                if (d && Array.isArray(d.cards))
                    bar.openCards = d.cards.filter(function (c) { return known.indexOf(c) >= 0 })
            } catch (e) { /* first run or a hand-edited file: keep the default */ }
        }
    }

    // ── capture ──
    // dots-shot is detached: it waits on the region picker and the editor,
    // and must outlive the bar if it's closed meanwhile (a Process here would
    // die with it). The bar comes back after a few seconds either way.
    property string pendingShot: ""
    Timer {
        id: shotDelay
        interval: 220   // one frame or two after the bar fades, so it's not in the shot
        onTriggered: { Quickshell.execDetached(["dots-shot", bar.pendingShot]); shotBack.restart() }
    }
    Timer { id: shotBack; interval: 4000; onTriggered: bar.capturing = false }
    function shoot(mode) {
        if (capturing) return
        pendingShot = mode
        capturing = true
        shotDelay.restart()
    }
    function toggleRecording() {
        Quickshell.execDetached(root.screenRecording
            ? ["dots-capture-screenrecording", "--stop"]
            : ["dots-capture-screenrecording"])
        recordRefresh.restart()
    }
    Timer { id: recordRefresh; interval: 900; onTriggered: root.refreshRecordingStatus() }

    function fmtElapsed(s) {
        var m = Math.floor(s / 60), r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }

    // ── tasks: your five busiest processes ──
    property var tasks: []
    property string armedPid: ""
    readonly property var protectedComms: ["Hyprland", "quickshell", "qs", "systemd", "dbus-broker",
        "dbus-daemon", "pipewire", "pipewire-pulse", "wireplumber", "Xwayland", "gamescope", "xdg-desktop-portal"]
    // as ps prints them: Nix wrappers run as ".Hyprland-wrapped", and names
    // are cut to 15 characters ("xdg-desktop-por", ".Hyprland-wrapp")
    function isProtected(comm) {
        const raw = String(comm || "")
        const c = raw.replace(/^\./, "").replace(/-wrap\w*$/, "")
        return protectedComms.some(p => p === c || p.startsWith(c) && raw.length >= 15 || c.startsWith(p + "-"))
    }
    Timer { id: disarm; interval: 3000; onTriggered: bar.armedPid = "" }
    Timer {
        interval: 2000
        running: bar.visible && bar.isOpen("tasks")
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!psProc.running) psProc.running = true
    }
    Process {
        id: psProc
        // -u without -e: only this user's processes
        command: ["ps", "-u", Quickshell.env("USER") || "root", "-o", "pid=,pcpu=,rss=,comm=", "--sort=-pcpu"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = []
                var lines = String(this.text || "").split("\n")
                for (var i = 0; i < lines.length && out.length < 5; i++) {
                    var m = lines[i].trim().match(/^(\d+)\s+([0-9.]+)\s+(\d+)\s+(.+)$/)
                    if (!m || m[4] === "ps") continue
                    var mib = Math.round(Number(m[3]) / 1024)
                    out.push({ pid: m[1], cpu: m[2], mem: mib >= 1024 ? (mib / 1024).toFixed(1) + "G" : mib + "M", comm: m[4].trim() })
                }
                bar.tasks = out
            }
        }
    }
    function endTask(t) {
        if (isProtected(t.comm)) return
        if (armedPid !== t.pid) { armedPid = t.pid; disarm.restart(); return }
        armedPid = ""
        // only if that pid is still the same program in the latest listing
        if (!tasks.some(x => x.pid === t.pid && x.comm === t.comm)) return
        Quickshell.execDetached(["kill", "-TERM", "--", t.pid])
    }

    // ── media + sound ──
    MprisSelect { id: sel }
    readonly property var player: sel.player
    AudioData { id: audio }

    // ── look ──
    readonly property color panelFill: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, root.glassMode ? 0.62 : 0.9)
    readonly property color hair: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.35)

    component Card: Rectangle {
        default property alias content: inner.data
        property string title: ""
        width: 280
        height: inner.implicitHeight + 46
        radius: root.glassMode ? 18 : 14
        color: bar.panelFill
        border.width: 1
        border.color: bar.hair
        PillShadow { theme: bar.root; visible: bar.root.styleShadow }
        Text {
            x: 14; y: 10
            textFormat: Text.PlainText
            text: parent.title
            color: bar.root.sumi
            font.family: bar.root.mono
            font.pixelSize: 10
            font.letterSpacing: 1.5
        }
        Column {
            id: inner
            x: 14; y: 32
            width: parent.width - 28
            spacing: 8
        }
    }

    component Action: Rectangle {
        property string glyph: ""
        property string label: ""
        property bool active: false
        signal clicked()
        width: (parent.width - 12) / 3
        height: 52
        radius: 10
        color: active ? bar.root.fillActive : (ma.containsMouse ? bar.root.fillHover : bar.root.fillIdle)
        Column {
            anchors.centerIn: parent
            spacing: 2
            IconText { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.glyph; color: parent.parent.active ? bar.root.barAlert : bar.root.seal; font.pixelSize: 18 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: parent.parent.label; color: bar.root.ink; font.family: bar.root.mono; font.pixelSize: 10 }
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }

    component Spark: Canvas {
        property var values: []
        property color tint: bar.root.seal
        width: parent.width
        height: 34
        onValuesChanged: requestPaint()
        onTintChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var v = values || []
            if (v.length < 2) return
            ctx.beginPath()
            for (var i = 0; i < v.length; i++) {
                var x = i * width / (v.length - 1)
                var y = height - 2 - (Math.max(0, Math.min(100, v[i])) / 100) * (height - 4)
                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
            }
            ctx.strokeStyle = tint
            ctx.lineWidth = 1.5
            ctx.stroke()
            ctx.lineTo(width, height); ctx.lineTo(0, height); ctx.closePath()
            ctx.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, 0.14)
            ctx.fill()
        }
    }

    component Reading: Item {
        property string label: ""
        property string value: ""
        property string sub: ""
        width: parent.width
        height: 22
        Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: parent.label; color: bar.root.sumi; font.family: bar.root.mono; font.pixelSize: 11 }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text { anchors.baseline: big.baseline; textFormat: Text.PlainText; text: parent.parent.sub; color: bar.root.sumi; font.family: bar.root.mono; font.pixelSize: 10 }
            Text { id: big; textFormat: Text.PlainText; text: parent.parent.value; color: bar.root.ink; font.family: bar.root.mono; font.pixelSize: 16; font.bold: true }
        }
    }

    Item {
        anchors.fill: parent
        opacity: bar.reveal

        // ── the strip ──
        Rectangle {
            id: strip
            anchors.horizontalCenter: parent.horizontalCenter
            y: 14 + (1 - bar.reveal) * -24
            width: stripRow.implicitWidth + 20
            height: 48
            radius: 24
            color: bar.panelFill
            border.width: 1
            border.color: bar.hair
            PillShadow { theme: bar.root; visible: bar.root.styleShadow }

            Row {
                id: stripRow
                anchors.centerIn: parent
                spacing: 4
                Repeater {
                    model: bar.widgets
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool on: bar.isOpen(modelData.id)
                        width: 38; height: 38; radius: 19
                        color: on ? bar.root.fillActive : (wma.containsMouse ? bar.root.fillHover : "transparent")
                        IconText { anchors.centerIn: parent; text: parent.modelData.glyph; color: parent.on ? bar.root.seal : bar.root.ink; font.pixelSize: 18 }
                        MouseArea {
                            id: wma
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: bar.toggleCard(parent.modelData.id)
                        }
                    }
                }
                Rectangle { width: 1; height: 24; anchors.verticalCenter: parent.verticalCenter; color: bar.hair }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 6; rightPadding: 6
                    textFormat: Text.PlainText
                    text: Qt.formatTime(clock.date, "HH:mm")
                    color: bar.root.ink
                    font.family: bar.root.mono
                    font.pixelSize: 14
                    SystemClock { id: clock; precision: SystemClock.Minutes }
                }
                Rectangle {
                    width: 38; height: 38; radius: 19
                    color: cma.containsMouse ? bar.root.fillHover : "transparent"
                    IconText { anchors.centerIn: parent; text: "close"; color: bar.root.sumi; font.pixelSize: 18 }
                    MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bar.root.gameBarVisible = false }
                }
            }
        }

        // ── the cards ──
        Row {
            id: cardRow
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: strip.bottom
            anchors.topMargin: 12
            spacing: 12

            Card {
                visible: bar.isOpen("capture")
                title: "CAPTURE"
                Row {
                    width: parent.width
                    spacing: 6
                    Action { glyph: "crop"; label: "Region"; onClicked: bar.shoot("region") }
                    Action { glyph: "web_asset"; label: "Window"; onClicked: bar.shoot("window") }
                    Action { glyph: "desktop_windows"; label: "Screen"; onClicked: bar.shoot("screen") }
                }
                Row {
                    width: parent.width
                    spacing: 6
                    Action {
                        width: (parent.width - 6) * 2 / 3
                        glyph: bar.root.screenRecording ? "stop_circle" : "radio_button_checked"
                        label: bar.root.screenRecording ? "Stop  " + bar.fmtElapsed(bar.root.screenRecordingElapsed) : "Record"
                        active: bar.root.screenRecording
                        onClicked: bar.toggleRecording()
                    }
                    Action {
                        width: (parent.width - 6) / 3
                        glyph: "replay"; label: "Replay"
                        onClicked: Quickshell.execDetached(["dots-capture-screenrecording", "--save-replay"])
                    }
                }
            }

            Card {
                visible: bar.isOpen("resources")
                title: "RESOURCES"
                Reading { label: "CPU"; value: bar.root.systemCpuPercent + "%"; sub: bar.root.cpuTemperatureC > 0 ? bar.root.cpuTemperatureC + "°C" : "" }
                Spark { values: bar.root.cpuHist }
                Reading {
                    visible: bar.root.gpuAvailable
                    label: "GPU"; value: bar.root.gpuPercent + "%"
                    sub: (bar.root.gpuTemperatureC > 0 ? bar.root.gpuTemperatureC + "°C  " : "")
                        + (bar.root.gpuMemoryTotalMiB > 0 ? (bar.root.gpuMemoryUsedMiB / 1024).toFixed(1) + "/" + (bar.root.gpuMemoryTotalMiB / 1024).toFixed(0) + "G" : "")
                }
                Spark { visible: bar.root.gpuAvailable; values: bar.root.gpuHist; tint: bar.root.barAlert }
                Reading { label: "Memory"; value: bar.root.systemMemPercent + "%"; sub: bar.root.systemMemUsedGiB.toFixed(1) + "/" + bar.root.systemMemTotalGiB.toFixed(0) + "G" }
                Spark { values: bar.root.memHist }
            }

            Card {
                visible: bar.isOpen("tasks")
                title: "TASKS  ·  click End twice"
                Repeater {
                    model: bar.tasks
                    delegate: Item {
                        required property var modelData
                        readonly property bool guarded: bar.isProtected(modelData.comm)
                        readonly property bool armed: bar.armedPid === modelData.pid
                        width: parent.width
                        height: 26
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 120
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: parent.modelData.comm
                            color: bar.root.ink; font.family: bar.root.mono; font.pixelSize: 12
                        }
                        Text {
                            anchors.right: endBtn.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: parent.modelData.cpu + "%  " + parent.modelData.mem
                            color: bar.root.sumi; font.family: bar.root.mono; font.pixelSize: 10
                        }
                        Rectangle {
                            id: endBtn
                            visible: !parent.guarded
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 20; radius: 10
                            color: parent.armed ? bar.root.barAlert : (ema.containsMouse ? bar.root.fillHover : bar.root.fillIdle)
                            Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: parent.parent.armed ? "Sure?" : "End"; color: parent.parent.armed ? bar.root.paper : bar.root.ink; font.family: bar.root.mono; font.pixelSize: 10 }
                            MouseArea { id: ema; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bar.endTask(parent.parent.modelData) }
                        }
                    }
                }
                Text {
                    visible: bar.tasks.length === 0
                    textFormat: Text.PlainText
                    text: "…"
                    color: bar.root.sumi; font.family: bar.root.mono; font.pixelSize: 12
                }
            }

            Card {
                visible: bar.isOpen("media")
                title: "MEDIA"
                Row {
                    width: parent.width
                    spacing: 10
                    Rectangle {
                        width: 56; height: 56; radius: 8
                        color: bar.root.fillIdle
                        clip: true
                        Image {
                            anchors.fill: parent
                            source: bar.player && bar.player.trackArtUrl ? bar.player.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 112; sourceSize.height: 112
                        }
                    }
                    Column {
                        width: parent.width - 66
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: bar.player ? (bar.player.trackTitle || "Unknown") : "Nothing playing"; color: bar.root.ink; font.family: bar.root.mono; font.pixelSize: 12; font.bold: true }
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: bar.player ? (bar.player.trackArtist || "") : ""; color: bar.root.sumi; font.family: bar.root.mono; font.pixelSize: 11 }
                    }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 18
                    enabled: !!bar.player
                    opacity: enabled ? 1 : 0.4
                    Repeater {
                        model: [
                            { g: "skip_previous", f: "prev" },
                            { g: "play_pause", f: "toggle" },
                            { g: "skip_next", f: "next" }
                        ]
                        delegate: IconText {
                            required property var modelData
                            text: modelData.g
                            color: mma.containsMouse ? bar.root.seal : bar.root.ink
                            font.pixelSize: 22
                            MouseArea {
                                id: mma
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    var p = bar.player
                                    if (!p) return
                                    if (parent.modelData.f === "prev" && p.canGoPrevious) p.previous()
                                    else if (parent.modelData.f === "next" && p.canGoNext) p.next()
                                    else if (parent.modelData.f === "toggle" && p.canTogglePlaying) p.togglePlaying()
                                }
                            }
                        }
                    }
                }
            }

            Card {
                visible: bar.isOpen("audio")
                title: "SOUND"
                Reading { label: audio.sink ? (audio.sink.description || audio.sink.name || "Output") : "No output"; value: audio.muted ? "muted" : audio.volume + "%" }
                Rectangle {
                    id: track
                    width: parent.width; height: 8; radius: 4
                    color: bar.root.fillIdle
                    Rectangle { width: parent.width * Math.min(1, audio.volume / 100); height: parent.height; radius: 4; color: audio.muted ? bar.root.sumi : bar.root.seal }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -8
                        cursorShape: Qt.PointingHandCursor
                        function setFrom(x) {
                            if (!audio.sink || !audio.sink.audio) return
                            audio.sink.audio.volume = Math.max(0, Math.min(1, (x - 8) / track.width))
                        }
                        onPressed: (m) => setFrom(m.x)
                        onPositionChanged: (m) => { if (pressed) setFrom(m.x) }
                    }
                }
                Action {
                    width: parent.width; height: 34
                    glyph: audio.muted ? "volume_off" : "volume_up"
                    label: audio.muted ? "Unmute" : "Mute"
                    active: audio.muted
                    onClicked: if (audio.sink && audio.sink.audio) audio.sink.audio.muted = !audio.sink.audio.muted
                }
            }
        }
    }
}

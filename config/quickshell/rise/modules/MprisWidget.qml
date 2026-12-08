pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "mpris"

Item {
    id: rootMod
    required property QtObject root
    property string gid: "G9"

    // shared player selection (ghost-filtering) — see MprisSelect.qml
    MprisSelect { id: sel }
    readonly property QtObject player: sel.player
    readonly property bool active: sel.active
    readonly property bool playing: sel.playing
    readonly property bool fullMode: root.compactMpris

    readonly property string trackLabel: {
        if (!player) return ""
        var t = player.trackTitle || ""
        var a = player.trackArtist || ""
        return a ? t + "  ·  " + a : t
    }

    // ── FULL / muse: compact real-audio waveform ───────────────────
    readonly property int museBands: 24
    property variant museLevels: []

    function resetMuseLevels() {
        var rest = []
        for (var i = 0; i < museBands; i++) rest.push(0.04)
        museLevels = rest
    }

    Component.onCompleted: resetMuseLevels()

    Process {
        id: museCava
        running: rootMod.visible && rootMod.active && rootMod.fullMode && rootMod.playing
        command: ["bash", "-c",
            "command -v cava >/dev/null 2>&1 || exit 0; " +
            "exec cava -p <(printf '%s\\n' " +
            "'[general]' 'bars = 24' 'framerate = 30' 'autosens = 1' 'sleep_timer = 0' " +
            "'[input]' 'method = pipewire' 'source = auto' " +
            "'[output]' 'method = raw' 'raw_target = /dev/stdout' " +
            "'data_format = ascii' 'ascii_max_range = 100' " +
            "'[smoothing]' 'monstercat = 0' 'waves = 0' 'noise_reduction = 20')"
        ]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                if (!rootMod.playing || !rootMod.fullMode) return
                var parts = line.split(";")
                var out = []
                for (var i = 0; i < rootMod.museBands; i++) {
                    var value = parseInt(parts[i])
                    out.push(isNaN(value) ? 0 : Math.min(1, value / 100))
                }
                rootMod.museLevels = out
            }
        }
    }

    // ── equalizer bar heights (0.0 – 1.0) ──
    property real barH1: 0.08
    property real barH2: 0.08
    property real barH3: 0.08

    Timer {
        running: rootMod.visible && rootMod.playing && !rootMod.fullMode
        interval: 50
        repeat: true
        onTriggered: {
            rootMod.barH1 = 0.10 + Math.random() * 0.80
            rootMod.barH2 = 0.10 + Math.random() * 0.80
            rootMod.barH3 = 0.10 + Math.random() * 0.80
        }
    }

    // drop bars to rest when paused
    ParallelAnimation {
        id: dropAnim
        NumberAnimation { target: rootMod; property: "barH1"; to: 0.08; duration: 380; easing.type: Easing.OutCubic }
        NumberAnimation { target: rootMod; property: "barH2"; to: 0.08; duration: 430; easing.type: Easing.OutCubic }
        NumberAnimation { target: rootMod; property: "barH3"; to: 0.08; duration: 480; easing.type: Easing.OutCubic }
    }
    onPlayingChanged: {
        if (!playing) {
            dropAnim.restart()
            resetMuseLevels()
        }
    }
    onFullModeChanged: {
        resetMuseLevels()
        if (!fullMode) marqueeClip.resetMarquee()
    }

    visible: implicitWidth > 0.5
    implicitWidth: root.modMpris
        ? (active
            ? ((fullMode ? fullRow.implicitWidth : defaultRow.implicitWidth) + 18)
            : (idleNote.implicitWidth + 16))
        : 0
    implicitHeight: 28
    opacity: root.modMpris ? 1 : 0

    Behavior on opacity { Anim { kind: "effects"; ms: 140 } }
    Behavior on implicitWidth { Anim { kind: "size"; ms: 250 } }

    Rectangle {
        x: 0; anchors.verticalCenter: parent.verticalCenter
        width: rootMod.active
            ? (Math.round(rootMod.fullMode ? fullRow.implicitWidth : defaultRow.implicitWidth) + 18)
            : (Math.round(idleNote.implicitWidth) + 16)
        height: rootMod.root.pillH
        radius: rootMod.root.pillRadius
        color: rootMod.root.widgetFillColor(rootMod.gid)
        border.color: rootMod.root.widgetBorderColor(rootMod.gid)
        border.width: rootMod.root.widgetBorderWidth(rootMod.gid)
        PillShadow { theme: rootMod.root }
    }

    // ── idle: a single music-note, clickable to open the no-song panel ──
    IconText {
        id: idleNote
        anchors.centerIn: parent
        visible: !rootMod.active
        text: ""   // music_note
        font.pixelSize: 15
        color: Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.45)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: rootMod.root.popout.click("mpris")
        }
    }

    Row {
        id: defaultRow
        visible: rootMod.active && !rootMod.fullMode
        anchors.centerIn: parent
        spacing: 4

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            text: ""
            font.pixelSize: 13
            color: (rootMod.player && rootMod.player.canGoPrevious)
                ? Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.7)
                : Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.22)
            Behavior on color { CAnim { ms: 150 } }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: if (rootMod.player) rootMod.player.previous()
            }
        }

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            text: rootMod.playing ? "" : ""
            font.pixelSize: 13
            color: rootMod.root.seal
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: if (rootMod.player) rootMod.player.togglePlaying()
            }
        }

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            text: ""
            font.pixelSize: 13
            color: (rootMod.player && rootMod.player.canGoNext)
                ? Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.7)
                : Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.22)
            Behavior on color { CAnim { ms: 150 } }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: if (rootMod.player) rootMod.player.next()
            }
        }

        // hidden alpha-mask source for the marquee fade — defined BEFORE the masked
        // item so the layer.effect can resolve the id; visible:false → no Row layout.
        Item {
            id: marqueeFadeMask
            width: 88; height: 28
            visible: false
            layer.enabled: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "white" }
                    GradientStop { position: 0.92; color: "white" }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }

        Item {
            id: marqueeClip
            implicitWidth: 88; width: 88; height: 28
            anchors.verticalCenter: parent.verticalCenter
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: marqueeFadeMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 0.5
            }

            Text {
                id: marqueeText
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: rootMod.trackLabel
                color: rootMod.playing
                    ? Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.85)
                    : Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.4)
                font.family: rootMod.root.mono
                font.pixelSize: 12
                x: 0
                Behavior on color { CAnim { ms: 200 } }
                onTextChanged: marqueeClip.resetMarquee()
            }

            function resetMarquee() {
                marqueeAnim.stop()
                marqueeAnim.phase = 0
                marqueeText.x = 0
                if (rootMod.visible && rootMod.playing && marqueeText.implicitWidth > marqueeClip.width)
                    marqueeAnim.start()
            }

            Connections {
                target: rootMod
                function onPlayingChanged() { marqueeClip.resetMarquee() }
                function onVisibleChanged() { marqueeClip.resetMarquee() }
            }

            // Whole-pixel steps on a timer (50 px/s, 2 s hold, 0.9 s hold at the end).
            Timer {
                id: marqueeAnim
                property int phase: 0   // 0 = hold at start, 1 = scrolling, 2 = hold at end
                interval: phase === 1 ? 20 : phase === 0 ? 2000 : 900
                repeat: true
                onTriggered: {
                    if (phase === 0) { phase = 1; return }
                    if (phase === 2) { marqueeText.x = 0; phase = 0; return }
                    var end = -(marqueeText.implicitWidth - marqueeClip.width + 4)
                    marqueeText.x = Math.max(end, marqueeText.x - 1)
                    if (marqueeText.x <= end) phase = 2
                }
            }
        }

        // ── equalizer: three rounded bars ──
        Item {
            id: eqBars
            implicitWidth: 16; width: 16; height: 14
            anchors.verticalCenter: parent.verticalCenter
            readonly property list<real> levels: [rootMod.barH1, rootMod.barH2, rootMod.barH3]

            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    width: 3; radius: 1.5
                    height: Math.max(3, eqBars.levels[index] * (eqBars.height - 1))
                    x: (eqBars.width - 13) / 2 + index * 5
                    y: eqBars.height - height
                    color: rootMod.root.seal
                }
            }
        }
    }

    MprisMuseFull {
        id: fullRow
        anchors.centerIn: parent
        root: rootMod.root
        player: rootMod.player
        active: rootMod.active
        fullMode: rootMod.fullMode
        playing: rootMod.playing
        widgetVisible: rootMod.visible
        museBands: rootMod.museBands
        museLevels: rootMod.museLevels
    }

    readonly property string tooltipText: player
        ? (player.trackArtist ? player.trackArtist + " — " + player.trackTitle : player.trackTitle)
        : ""

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText; popout: "mpris" }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.RightButton | Qt.MiddleButton
        onEntered: { if (rootMod.tooltipText) tip.show() }
        onExited: tip.hide()
        onClicked: (e) => {
            tip.hide()
            if (e.button === Qt.MiddleButton) { if (rootMod.player) rootMod.player.togglePlaying() }
            else rootMod.root.popout.click("mpris")
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "../../modules"

// Live cava spectrum (when playing) + gentle idle wave (when paused) + no-song label.
Item {
    id: vizRoot
    required property QtObject root
    required property bool panelVisible
    required property bool active
    required property bool playing

    readonly property int bands: 12
    property variant levels: []
    property real phase: 0

    Component.onCompleted: {
        var a = []
        for (var i = 0; i < bands; i++) a.push(0.06)
        levels = a
    }

    // Captures the DEFAULT SINK's monitor explicitly — otherwise cava's "auto"
    // can grab the microphone on this PipeWire box, so the bars react to room
    // noise instead of the music. 60fps + direct drive = tight sync.
    Process {
        id: cava
        running: vizRoot.panelVisible && vizRoot.playing
        command: ["bash", "-c",
            "command -v cava >/dev/null 2>&1 || exit 0; " +
            "sink=$(pactl get-default-sink 2>/dev/null); " +
            "src=auto; [ -n \"$sink\" ] && src=\"${sink}.monitor\"; " +
            "exec cava -p <(printf '%s\\n' " +
            "'[general]' 'bars = 12' 'framerate = 60' " +
            "'[input]' 'method = pulse' \"source = $src\" " +
            "'[output]' 'method = raw' 'raw_target = /dev/stdout' " +
            "'data_format = ascii' 'ascii_max_range = 100')"
        ]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                if (!vizRoot.playing) return
                var parts = line.split(";")
                var lv = vizRoot.levels
                var out = []
                for (var i = 0; i < vizRoot.bands; i++) {
                    var v = parseInt(parts[i]); v = isNaN(v) ? 0 : Math.min(1, v / 100)
                    var prev = (lv[i] === undefined) ? 0 : lv[i]
                    out.push(prev * 0.3 + v * 0.7)
                }
                vizRoot.levels = out
            }
        }
    }

    // Idle wave: only when active+paused (cava drives the bars while playing)
    FrameAnimation {
        running: vizRoot.panelVisible && vizRoot.active && !vizRoot.playing
        onTriggered: {
            var k = Math.min(frameTime, 0.1) / 0.033
            var ease = 1 - Math.pow(0.75, k)
            vizRoot.phase += 0.12 * k
            var out = []
            var lv = vizRoot.levels
            for (var i = 0; i < vizRoot.bands; i++) {
                var goal
                if (vizRoot.active) {
                    goal = 0.05
                } else {
                    var d = Math.abs(i - (vizRoot.bands - 1) / 2)
                    goal = 0.10 + 0.09 * (0.5 + 0.5 * Math.sin(vizRoot.phase - i * 0.55))
                                * (1 - d / vizRoot.bands)
                }
                var cur = lv[i] === undefined ? 0.06 : lv[i]
                out.push(cur + (goal - cur) * ease)
            }
            vizRoot.levels = out
        }
    }

    Canvas {
        id: viz
        anchors.fill: parent
        visible: vizRoot.active
        opacity: vizRoot.playing ? 1.0 : 0.5
        property color tint: vizRoot.root.seal
        onTintChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var lv = vizRoot.levels
            if (!lv || lv.length === 0) return
            var n = lv.length
            var bw = 4
            var gap = (width - n * bw) / (n + 1)
            var maxH = height - 2
            var r = bw / 2
            ctx.fillStyle = viz.tint
            for (var i = 0; i < n; i++) {
                var bh = Math.max(bw, lv[i] * maxH)
                var x = gap + i * (bw + gap)
                var y = height - bh
                ctx.beginPath()
                ctx.moveTo(x + r, y)
                ctx.lineTo(x + bw - r, y)
                ctx.arcTo(x + bw, y, x + bw, y + r, r)
                ctx.lineTo(x + bw, y + bh)
                ctx.lineTo(x, y + bh)
                ctx.lineTo(x, y + r)
                ctx.arcTo(x, y, x + r, y, r)
                ctx.closePath()
                ctx.fill()
            }
        }
        Connections {
            target: vizRoot
            function onLevelsChanged() { viz.requestPaint() }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 1
        visible: !vizRoot.active
        UiText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "No song playing"
            color: Qt.rgba(vizRoot.root.ink.r, vizRoot.root.ink.g, vizRoot.root.ink.b, 0.55)
            font.family: vizRoot.root.mono; font.pixelSize: 12; font.weight: Font.Medium
        }
        UiText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "no active player"
            color: Qt.rgba(vizRoot.root.ink.r, vizRoot.root.ink.g, vizRoot.root.ink.b, 0.3)
            font.family: vizRoot.root.mono; font.pixelSize: 10
        }
    }
}

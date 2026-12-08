pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell.Io
import "../../modules"

// Cookie-shaped album cover ringed by a live 48-bar cava radial visualiser.
Item {
    id: coverSection
    required property QtObject dash
    required property bool tabVisible
    required property bool playing
    required property string artUrl

    property variant bars: []
    readonly property int barCount: 48

    Process {
        running: coverSection.tabVisible && coverSection.playing
        command: ["bash", "-c",
            "command -v cava >/dev/null 2>&1 || exit 0; " +
            "exec cava -p <(printf '%s\\n' " +
            "'[general]' 'bars = 48' 'framerate = 30' 'autosens = 1' 'sleep_timer = 0' " +
            "'[input]' 'method = pipewire' 'source = auto' " +
            "'[output]' 'method = raw' 'raw_target = /dev/stdout' " +
            "'data_format = ascii' 'ascii_max_range = 100' " +
            "'[smoothing]' 'monstercat = 1' 'noise_reduction = 60')"]
        stdout: SplitParser {
            onRead: function (line) {
                var p = line.split(";"), out = []
                for (var i = 0; i < coverSection.barCount; i++) {
                    var v = parseInt(p[i])
                    out.push(isNaN(v) ? 0 : Math.min(1, v / 100))
                }
                coverSection.bars = out
            }
        }
        onRunningChanged: if (!running) coverSection.bars = []
    }

    Canvas {
        id: vis
        anchors.fill: parent
        property variant bars: coverSection.bars
        property color c: coverSection.dash.primary
        onBarsChanged: requestPaint()
        onCChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var n = coverSection.barCount, b = bars || []
            if (b.length === 0) return
            var cx = width / 2, cy = height / 2
            var reach = (Math.min(width, height) - cover.width) / 2 - 12
            ctx.strokeStyle = c
            ctx.lineCap = "round"
            ctx.lineWidth = Math.max(2, 2 * Math.PI * (cover.width / 2) / n - 3)
            for (var i = 0; i < n; i++) {
                var a = i / n * 2 * Math.PI - Math.PI / 2
                var edge = cover.width / 2 * (1 - 0.07 * (1 - Math.cos(9 * (a + Math.PI / 2))) / 2) + 12
                var len = Math.max(0.01, b[i]) * reach
                ctx.beginPath()
                ctx.moveTo(cx + edge * Math.cos(a), cy + edge * Math.sin(a))
                ctx.lineTo(cx + (edge + len) * Math.cos(a), cy + (edge + len) * Math.sin(a))
                ctx.stroke()
            }
        }
    }

    Item {
        id: cover
        anchors.centerIn: parent
        width: 200; height: 200
        DashShape {
            anchors.fill: parent
            kind: "cookie"; sides: 9; spin: -90
            color: coverSection.dash.surfaceContainerHigh
        }
        DashShape {
            id: coverMask
            anchors.fill: parent
            kind: "cookie"; sides: 9; spin: -90
            visible: false
            layer.enabled: true
        }
        IconText {
            anchors.centerIn: parent
            visible: coverImg.status !== Image.Ready
            text: "art_track"
            color: coverSection.dash.onSurfaceVariant
            font.pointSize: 44
        }
        Image {
            id: coverImg
            anchors.fill: parent
            source: coverSection.artUrl
            sourceSize.width: 400
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: coverImg
            visible: coverImg.status === Image.Ready
            maskEnabled: true
            maskSource: coverMask
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors
import qs.ext.components

Item {
    id: dialRoot

    required property real progress
    required property bool running
    required property bool finished
    required property int remainingSeconds
    required property string displayText

    // Outer glow ring for finished state
    Rectangle {
        anchors.centerIn: parent
        width: 192
        height: 192
        radius: 96
        color: "transparent"
        border.width: dialRoot.finished ? 2 : 0
        border.color: Colors.withAlpha(Colors.tertiary, 0.3)
        opacity: dialRoot.finished ? 0.5 : 0

        Behavior on opacity { NumberAnimation { duration: 300 } }
        Behavior on border.width { NumberAnimation { duration: 300 } }
    }

    // Background track with subtle inner track
    Canvas {
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.beginPath()
            ctx.arc(width / 2, height / 2, 88, 0, Math.PI * 2)
            ctx.strokeStyle = Colors.surface_container_highest
            ctx.lineWidth   = 6
            ctx.stroke()

            ctx.beginPath()
            ctx.arc(width / 2, height / 2, 82, 0, Math.PI * 2)
            ctx.strokeStyle = Colors.withAlpha(Colors.surface_container_highest, 0.3)
            ctx.lineWidth   = 1
            ctx.stroke()
        }
    }

    // Progress arc with glow effect
    Canvas {
        id: arcCanvas
        anchors.fill: parent

        Connections {
            target: dialRoot
            function onProgressChanged() { arcCanvas.requestPaint() }
            function onFinishedChanged()  { arcCanvas.requestPaint() }
        }

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (dialRoot.progress <= 0 && !dialRoot.finished) return

            if (dialRoot.finished) {
                ctx.beginPath()
                ctx.arc(width / 2, height / 2, 94, 0, Math.PI * 2)
                ctx.strokeStyle = Colors.withAlpha(Colors.tertiary, 0.2)
                ctx.lineWidth   = 12
                ctx.stroke()
            }

            ctx.beginPath()
            ctx.arc(width / 2, height / 2, 88,
                -Math.PI / 2,
                -Math.PI / 2 + (dialRoot.finished ? Math.PI * 2 : dialRoot.progress * Math.PI * 2))
            ctx.strokeStyle = dialRoot.finished ? Colors.tertiary : Colors.primary
            ctx.lineWidth   = dialRoot.finished ? 8 : 6
            ctx.lineCap     = "round"
            ctx.stroke()
        }
    }

    StyledText {
        anchors.centerIn: parent
        text: (dialRoot.running || dialRoot.finished || dialRoot.remainingSeconds > 0)
            ? dialRoot.displayText
            : "00:00:00"
        font.pixelSize: 32
        font.weight:    Font.Light
        font.family:    "monospace"
        color: dialRoot.finished ? Colors.tertiary : Colors.on_surface
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom:           parent.bottom
        anchors.bottomMargin:     16
        visible:                  dialRoot.finished

        width: 60
        height: 24
        radius: 12
        color: Colors.withAlpha(Colors.tertiary, 0.15)

        StyledText {
            anchors.centerIn: parent
            text:               "DONE"
            font.pixelSize:     10
            font.letterSpacing: 2
            font.weight:        Font.Medium
            color:              Colors.tertiary
        }
    }
}

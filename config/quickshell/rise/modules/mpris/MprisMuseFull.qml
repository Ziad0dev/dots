pragma ComponentBehavior: Bound

import QtQuick

// FULL / muse-style vinyl · centered waveform · transport state for MprisWidget.
Item {
    id: fullRow
    required property QtObject root
    required property QtObject player
    required property bool active
    required property bool fullMode
    required property bool playing
    required property bool widgetVisible
    required property int museBands
    required property variant museLevels

    visible: active && fullMode
    implicitWidth: fullMuseCore.width
    implicitHeight: 28

    Item {
        id: fullMuseCore
        anchors.centerIn: parent
        width: 144
        height: 28

        Row {
            id: museRow
            anchors.centerIn: parent
            spacing: 7

            Item {
                id: vinylMark
                width: 18
                height: 18
                anchors.verticalCenter: parent.verticalCenter
                transformOrigin: Item.Center

                Canvas {
                    id: vinylCanvas
                    anchors.fill: parent
                    antialiasing: true
                    property color tint: fullRow.root.seal
                    onTintChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = tint
                        ctx.fillStyle = tint
                        ctx.lineWidth = 1.4

                        ctx.beginPath()
                        ctx.arc(width / 2, height / 2, 7.2, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.globalAlpha = 0.55
                        ctx.beginPath()
                        ctx.arc(width / 2, height / 2, 4.6, -0.35, 2.35)
                        ctx.stroke()
                        ctx.beginPath()
                        ctx.arc(width / 2, height / 2, 4.6, 2.8, 5.5)
                        ctx.stroke()
                        ctx.globalAlpha = 1
                        ctx.beginPath()
                        ctx.arc(width / 2, height / 2, 1.45, 0, Math.PI * 2)
                        ctx.fill()
                    }
                    Component.onCompleted: requestPaint()
                }

                NumberAnimation on rotation {
                    from: 0
                    to: 360
                    duration: 3200
                    loops: Animation.Infinite
                    running: fullRow.widgetVisible && fullRow.fullMode && fullRow.playing
                }
            }

            Item {
                id: museWaveform
                width: 96
                height: 22
                anchors.verticalCenter: parent.verticalCenter

                // 24 Rectangles, not a Canvas repainted on the CPU per cava frame
                Repeater {
                    model: fullRow.museBands
                    Rectangle {
                        required property int index
                        readonly property real level: fullRow.museLevels[index] !== undefined ? fullRow.museLevels[index] : 0.04
                        readonly property real gap: (museWaveform.width - fullRow.museBands * 2) / (fullRow.museBands - 1)
                        width: 2
                        radius: 1
                        height: 2 * (1 + level * (museWaveform.height / 2 - 2))
                        x: index * (2 + gap)
                        y: (museWaveform.height - height) / 2
                        color: fullRow.root.seal
                    }
                }
            }

            Item {
                id: transportMark
                anchors.verticalCenter: parent.verticalCenter
                width: 16
                height: 18

                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    visible: fullRow.playing
                    Repeater {
                        model: 2
                        Rectangle {
                            width: 3
                            height: 10
                            radius: 1
                            color: fullRow.root.seal
                        }
                    }
                }

                Canvas {
                    id: playCanvas
                    anchors.centerIn: parent
                    width: 11
                    height: 12
                    visible: !fullRow.playing
                    antialiasing: true
                    property color tint: fullRow.root.seal
                    onTintChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = tint
                        ctx.beginPath()
                        ctx.moveTo(2, 1)
                        ctx.lineTo(width - 1, height / 2)
                        ctx.lineTo(2, height - 1)
                        ctx.closePath()
                        ctx.fill()
                    }
                    Component.onCompleted: requestPaint()
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            z: 2
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: if (fullRow.player) fullRow.player.togglePlaying()
            onWheel: function(wheel) {
                if (!fullRow.player || wheel.angleDelta.y === 0) return
                if (wheel.angleDelta.y > 0) {
                    if (fullRow.player.canGoNext) fullRow.player.next()
                } else if (fullRow.player.canGoPrevious) {
                    fullRow.player.previous()
                }
                wheel.accepted = true
            }
        }
    }
}

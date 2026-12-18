pragma ComponentBehavior: Bound

import QtQuick
import "../rise/NixosArt.js" as NixosArt

// Crisp pixel-grid NixOS logo rendered from NixosArt.js quarter-blocks
// with a subtle breathing accent glow (Omarchy-inspired minimal aesthetic).
Item {
    id: root

    required property color accentColor
    required property color secondaryColor
    property real cellSize: 4.5

    readonly property int artCols: NixosArt.cols()
    readonly property int artRows: NixosArt.lines.length

    implicitWidth: Math.ceil(artCols * cellSize)
    implicitHeight: Math.ceil(artRows * cellSize * 2)

    onAccentColorChanged: canvas.requestPaint()
    onSecondaryColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Threaded

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const cw = root.cellSize
            const ch = root.cellSize * 2
            const halfW = cw / 2
            const halfH = ch / 2
            const cells = NixosArt.cells()

            for (let i = 0; i < cells.length; i++) {
                const cell = cells[i]
                const q = cell.q
                const x = cell.c * cw
                const y = cell.r * ch
                ctx.fillStyle = ((cell.r + cell.c) % 2 === 0) ? root.accentColor : root.secondaryColor
                if (q & 1) ctx.fillRect(x, y, halfW + 0.3, halfH + 0.3)
                if (q & 2) ctx.fillRect(x + halfW, y, halfW + 0.3, halfH + 0.3)
                if (q & 4) ctx.fillRect(x, y + halfH, halfW + 0.3, halfH + 0.3)
                if (q & 8) ctx.fillRect(x + halfW, y + halfH, halfW + 0.3, halfH + 0.3)
            }
        }
    }

    SequentialAnimation on opacity {
        loops: Animation.Infinite
        NumberAnimation { from: 0.88; to: 1.0; duration: 2400; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1.0; to: 0.88; duration: 2400; easing.type: Easing.InOutSine }
    }
}

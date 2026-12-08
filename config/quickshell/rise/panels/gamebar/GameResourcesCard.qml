pragma ComponentBehavior: Bound

import QtQuick
import "../.."

GameCard {
    id: resCard
    title: "RESOURCES"

    component Spark: Canvas {
        id: spark
        property list<real> values
        property color tint: resCard.root.seal
        width: parent.width
        height: 34
        onValuesChanged: requestPaint()
        onTintChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const v = spark.values
            if (!v || v.length < 2)
                return
            ctx.beginPath()
            for (let i = 0; i < v.length; i++) {
                const x = i * width / (v.length - 1)
                const y = height - 2 - (Math.max(0, Math.min(100, v[i])) / 100) * (height - 4)
                if (i === 0)
                    ctx.moveTo(x, y)
                else
                    ctx.lineTo(x, y)
            }
            ctx.strokeStyle = tint
            ctx.lineWidth = 1.5
            ctx.stroke()
            ctx.lineTo(width, height)
            ctx.lineTo(0, height)
            ctx.closePath()
            ctx.fillStyle = Qt.rgba(tint.r, tint.g, tint.b, 0.14)
            ctx.fill()
        }
    }

    component Reading: Item {
        id: reading
        property string label: ""
        property string value: ""
        property string sub: ""
        width: parent.width
        height: 22

        Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: reading.label
            color: resCard.root.sumi
            font.family: resCard.root.mono
            font.pixelSize: 11
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Text {
                anchors.baseline: big.baseline
                textFormat: Text.PlainText
                text: reading.sub
                color: resCard.root.sumi
                font.family: resCard.root.mono
                font.pixelSize: 10
            }

            Text {
                id: big
                textFormat: Text.PlainText
                text: reading.value
                color: resCard.root.ink
                font.family: resCard.root.mono
                font.pixelSize: 16
                font.bold: true
            }
        }
    }

    Reading {
        label: "CPU"
        value: resCard.root.systemCpuPercent + "%"
        sub: resCard.root.cpuTemperatureC > 0 ? resCard.root.cpuTemperatureC + "°C" : ""
    }
    Spark { values: resCard.root.cpuHist }

    Reading {
        visible: resCard.root.gpuAvailable
        label: "GPU"
        value: resCard.root.gpuPercent + "%"
        sub: (resCard.root.gpuTemperatureC > 0 ? resCard.root.gpuTemperatureC + "°C  " : "")
            + (resCard.root.gpuMemoryTotalMiB > 0
                ? (resCard.root.gpuMemoryUsedMiB / 1024).toFixed(1) + "/" + (resCard.root.gpuMemoryTotalMiB / 1024).toFixed(0) + "G"
                : "")
    }
    Spark { visible: resCard.root.gpuAvailable; values: resCard.root.gpuHist; tint: resCard.root.barAlert }

    Reading {
        label: "Memory"
        value: resCard.root.systemMemPercent + "%"
        sub: resCard.root.systemMemUsedGiB.toFixed(1) + "/" + resCard.root.systemMemTotalGiB.toFixed(0) + "G"
    }
    Spark { values: resCard.root.memHist }
}

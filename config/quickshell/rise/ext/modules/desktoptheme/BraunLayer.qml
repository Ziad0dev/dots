pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Studio (Braun / Dieter Rams) desktop theme: soft matte vignette and four
// quiet 12 px corner registration ticks. Static once booted.
Item {
    id: root

    property real boot: 1
    property date now: new Date()
    property real pxScale: 1

    ShaderEffect {
        anchors.fill: parent
        opacity: root.boot

        property real itemWidth: width * root.pxScale
        property real itemHeight: height * root.pxScale
        property real gridSize: 24
        property real dotAlpha: 0
        property real scanAlpha: 0
        property real tintAlpha: 0.05
        property real vignette: 0.28
        property color tintColor: Colors.background
        property color dotColor: Colors.primary

        fragmentShader: Qt.resolvedUrl("../../shaders/lock_backdrop.frag.qsb")
    }

    Repeater {
        model: 4

        Item {
            required property int index
            readonly property bool isRight: (index & 1) === 1
            readonly property bool isBottom: index >= 2
            readonly property real pad: 24 * root.pxScale
            readonly property real arm: 12 * root.pxScale
            readonly property real t: Math.max(1, root.pxScale)

            x: isRight ? root.width - pad - arm : pad
            y: isBottom ? root.height - pad - arm : pad
            width: arm
            height: arm
            opacity: root.boot * 0.28

            Rectangle {
                x: 0
                y: parent.isBottom ? parent.height - parent.t : 0
                width: parent.width
                height: parent.t
                color: Colors.on_surface
            }

            Rectangle {
                x: parent.isRight ? parent.width - parent.t : 0
                y: 0
                width: parent.t
                height: parent.height
                color: Colors.on_surface
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Monolith (OLED stealth) desktop theme: pure restraint — only a very soft
// edge vignette, zero decorative chrome. Static once booted.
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
        property real gridSize: 32
        property real dotAlpha: 0
        property real scanAlpha: 0
        property real tintAlpha: 0.08
        property real vignette: 0.18
        property color tintColor: "#000000"
        property color dotColor: Colors.primary

        fragmentShader: Qt.resolvedUrl("../../shaders/lock_backdrop.frag.qsb")
    }
}

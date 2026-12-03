pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Atelier (Warm Nordic editorial) desktop theme: gentle warm stone vignette
// over the wallpaper, nothing else. Static once booted.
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
        property real tintAlpha: 0.07
        property real vignette: 0.28
        property color tintColor: Qt.tint(Colors.background, Qt.rgba(0.18, 0.14, 0.10, 0.3))
        property color dotColor: Colors.primary

        fragmentShader: Qt.resolvedUrl("../../shaders/lock_backdrop.frag.qsb")
    }
}

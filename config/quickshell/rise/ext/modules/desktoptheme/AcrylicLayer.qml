pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Liquid Glass desktop theme: clean subtle vignette and a faint top-edge
// specular sheen over the wallpaper. Static once booted.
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
        property real tintAlpha: 0.04
        property real vignette: 0.24
        property color tintColor: Colors.background
        property color dotColor: Colors.primary

        fragmentShader: Qt.resolvedUrl("../../shaders/lock_backdrop.frag.qsb")
    }

    // Subtle top specular wash
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 120 * root.pxScale
        opacity: root.boot * 0.08
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#ffffff" }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }
}

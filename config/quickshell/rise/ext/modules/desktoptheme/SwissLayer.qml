pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Swiss Grid desktop theme: clean architectural vignette and a hairline bottom
// datum rule with week/day index. Static once booted.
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
        property real vignette: 0.25
        property color tintColor: Colors.background
        property color dotColor: Colors.primary

        fragmentShader: Qt.resolvedUrl("../../shaders/lock_backdrop.frag.qsb")
    }

    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 28 * root.pxScale
        height: 22 * root.pxScale
        opacity: root.boot * 0.35

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.max(1, root.pxScale)
            color: Colors.on_surface
            opacity: 0.5
        }

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            width: 44 * root.pxScale
            height: Math.max(2, 2 * root.pxScale)
            color: Colors.primary
        }

        Text {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            text: "WK " + String(Clocks.isoWeek(root.now)).padStart(2, "0") + " / " + Qt.formatDate(root.now, "yyyy").toUpperCase()
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: Math.max(8, 10 * root.pxScale)
            font.letterSpacing: 2 * root.pxScale
            color: Colors.on_surface
        }

        Text {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            text: Qt.formatDate(root.now, "ddd dd MMM").toUpperCase()
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: Math.max(8, 10 * root.pxScale)
            font.letterSpacing: 2 * root.pxScale
            color: Colors.on_surface
        }
    }
}

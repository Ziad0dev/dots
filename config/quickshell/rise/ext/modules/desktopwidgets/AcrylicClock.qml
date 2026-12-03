pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.ext.colors

// Liquid Glass clock: smoked glass pill with a subtle top specular rim,
// light Inter numerals, and a quiet date line.
Item {
    id: root

    property date now: new Date()

    implicitWidth: Math.max(240, col.implicitWidth + 48)
    implicitHeight: col.implicitHeight + 36

    Rectangle {
        anchors.fill: parent
        radius: 24
        color: Colors.withAlpha(Colors.background, 0.56)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)

        // Specular top-edge highlight
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 1
            height: 1
            color: Qt.rgba(1, 1, 1, 0.24)
        }
    }

    Column {
        id: col
        anchors.centerIn: parent
        spacing: 6

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(root.now, "HH:mm")
            font.family: "Inter Variable"
            font.pixelSize: 82
            font.weight: Font.Light
            font.letterSpacing: -2
            color: Colors.on_surface
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 36
            height: 1
            color: Colors.withAlpha(Colors.primary, 0.7)
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: 2
            text: Qt.formatDate(root.now, "dddd · d MMMM")
            font.family: "Inter Variable"
            font.pixelSize: 13
            font.weight: Font.Medium
            font.letterSpacing: 0.4
            color: Colors.withAlpha(Colors.on_surface, 0.72)
        }
    }
}

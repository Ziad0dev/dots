pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Atelier (Warm Nordic editorial) clock: quiet EB Garamond display numerals
// on a warm stone plate paired with tracked Inter metadata.
Item {
    id: root

    property date now: new Date()

    implicitWidth: Math.max(248, col.implicitWidth + 48)
    implicitHeight: col.implicitHeight + 36

    Rectangle {
        anchors.fill: parent
        radius: 16
        color: Colors.withAlpha(Qt.tint(Colors.surface_container_low, Qt.rgba(0.18, 0.14, 0.10, 0.35)), 0.90)
        border.width: 1
        border.color: Qt.rgba(0.93, 0.91, 0.87, 0.14)
    }

    Column {
        id: col
        anchors.centerIn: parent
        spacing: 8

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(root.now, "HH:mm")
            font.family: "EB Garamond"
            font.pixelSize: 88
            font.weight: Font.Normal
            color: Colors.on_surface
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 1
                color: Colors.primary
            }

            Text {
                text: Qt.formatDate(root.now, "ddd, d MMM").toUpperCase()
                font.family: "Inter Variable"
                font.pixelSize: 11
                font.weight: Font.Medium
                font.letterSpacing: 2.2
                color: Colors.withAlpha(Colors.on_surface, 0.72)
            }
        }
    }
}

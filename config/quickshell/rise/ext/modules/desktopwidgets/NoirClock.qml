pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Monolith (OLED stealth) clock: crisp off-white numerals with an accent colon
// and muted silver date directly over pure black.
Item {
    id: root

    property date now: new Date()

    implicitWidth: col.implicitWidth + 16
    implicitHeight: col.implicitHeight + 12

    Column {
        id: col
        anchors.centerIn: parent
        spacing: 6

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 2

            Text {
                text: Qt.formatTime(root.now, "HH")
                font.family: "Inter Variable"
                font.pixelSize: 108
                font.weight: Font.ExtraLight
                font.letterSpacing: -3
                color: Colors.on_surface
            }

            Text {
                text: ":"
                font.family: "Inter Variable"
                font.pixelSize: 96
                font.weight: Font.ExtraLight
                color: Colors.primary
            }

            Text {
                text: Qt.formatTime(root.now, "mm")
                font.family: "Inter Variable"
                font.pixelSize: 108
                font.weight: Font.ExtraLight
                font.letterSpacing: -3
                color: Colors.on_surface
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(root.now, "dddd, d MMMM").toLowerCase()
            font.family: "Inter Variable"
            font.pixelSize: 14
            font.weight: Font.Normal
            font.letterSpacing: 1.2
            color: Colors.withAlpha(Colors.on_surface, 0.52)
        }
    }
}

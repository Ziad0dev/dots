pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors

// Studio (Braun / Dieter Rams) clock: matte dark graphite bezel, tabular mono
// numerals, a tiny signal-accent LED dot, and uppercase instrument date.
Item {
    id: root

    property date now: new Date()

    implicitWidth: Math.max(248, timeText.implicitWidth + 40)
    implicitHeight: col.implicitHeight + 34

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: Colors.withAlpha(Qt.darker(Colors.surface_container, 1.3), 0.92)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.11)

        // Recessed accent LED dot
        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 12
            width: 6
            height: 6
            radius: 3
            color: Colors.primary
        }
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.leftMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Text {
            text: "TIME"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 10
            font.weight: Font.Medium
            font.letterSpacing: 2.2
            color: Colors.withAlpha(Colors.on_surface, 0.48)
        }

        Text {
            id: timeText
            text: Qt.formatTime(root.now, "HH:mm")
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 68
            font.weight: Font.Light
            font.letterSpacing: -1
            color: Colors.on_surface
        }

        Rectangle {
            width: root.width - 40
            height: 1
            color: Qt.rgba(1, 1, 1, 0.1)
        }

        Text {
            text: Qt.formatDate(root.now, "ddd dd MMM yyyy").toUpperCase()
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 11
            font.letterSpacing: 1.8
            color: Colors.withAlpha(Colors.on_surface, 0.68)
        }
    }
}

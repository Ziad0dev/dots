pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.colors
import qs.ext.modules.desktoptheme

// Swiss Grid clock: stark grotesque numerals over a crisp 1 px architectural
// rule and tracked uppercase metadata.
Item {
    id: root

    property date now: new Date()

    implicitWidth: Math.max(256, timeText.implicitWidth + 40)
    implicitHeight: col.implicitHeight + 36

    Rectangle {
        anchors.fill: parent
        radius: 2
        color: Colors.withAlpha(Colors.background, 0.90)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 2
            color: Colors.primary
        }
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 20
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        Text {
            id: timeText
            text: Qt.formatTime(root.now, "HH:mm")
            font.family: "Inter Variable"
            font.pixelSize: 78
            font.weight: Font.DemiBold
            font.letterSpacing: -3
            color: Colors.on_surface
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Qt.rgba(1, 1, 1, 0.18)
        }

        Item {
            width: parent.width
            height: dateText.implicitHeight

            Text {
                id: dateText
                anchors.left: parent.left
                text: Qt.formatDate(root.now, "ddd dd MMM").toUpperCase()
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 11
                font.letterSpacing: 1.8
                color: Colors.withAlpha(Colors.on_surface, 0.78)
            }

            Text {
                anchors.right: parent.right
                text: "W" + String(Clocks.isoWeek(root.now)).padStart(2, "0")
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.letterSpacing: 1.5
                color: Colors.primary
            }
        }
    }
}

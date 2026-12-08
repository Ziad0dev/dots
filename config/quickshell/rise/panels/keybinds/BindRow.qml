pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "../../modules"
import "../dash"

Rectangle {
    id: row
    required property Theme root
    required property M3Palette m3
    required property string keys
    required property string title
    required property string category
    required property string glyph
    required property string submap

    height: 44
    radius: 10
    color: ma.containsMouse ? m3.surfaceContainerHigh : m3.surfaceContainer
    Behavior on color { CAnim { ms: 120 } }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
    }

    Row {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        IconText {
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            horizontalAlignment: Text.AlignHCenter
            text: row.glyph !== "" ? row.glyph : "keyboard"
            color: row.m3.onSurfaceVariant
            font.pointSize: 15
        }

        Rectangle {
            id: keyPill
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(250, Math.max(120, keyLabel.implicitWidth + 16))
            height: 26
            radius: 6
            color: row.root.fillIdle
            border.width: 1
            border.color: row.m3.outlineVariant

            UiText {
                id: keyLabel
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 12)
                text: row.keys
                color: row.root.seal
                font.family: row.root.mono
                font.pixelSize: 11
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }

        UiText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width - keyPill.width - catBadge.width - submapBadge.width - 50)
            text: row.title
            color: row.m3.onSurface
            font.family: row.root.mono
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        Rectangle {
            id: submapBadge
            visible: row.submap !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: visible ? submapLabel.implicitWidth + 12 : 0
            height: 22
            radius: 6
            color: row.m3.tertiaryContainer

            UiText {
                id: submapLabel
                anchors.centerIn: parent
                text: row.submap
                color: row.m3.inkOnTertiaryContainer
                font.family: row.root.mono
                font.pixelSize: 10
            }
        }

        Rectangle {
            id: catBadge
            anchors.verticalCenter: parent.verticalCenter
            width: catLabel.implicitWidth + 14
            height: 22
            radius: 6
            color: row.m3.secondaryContainer

            UiText {
                id: catLabel
                anchors.centerIn: parent
                text: row.category !== "" ? row.category : "other"
                color: row.m3.inkOnSecondaryContainer
                font.family: row.root.mono
                font.pixelSize: 10
            }
        }
    }
}

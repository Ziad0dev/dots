pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import "../.."
import "../../modules"

Item {
    id: results
    required property Theme root
    required property ListModel entriesModel
    required property int sel
    required property int rowH
    required property bool showResults

    signal hovered(int idx)
    signal activated(int idx)

    ListView {
        id: list
        anchors.fill: parent
        visible: results.showResults && results.entriesModel.count > 0
        clip: true
        model: results.entriesModel
        currentIndex: results.sel
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Rectangle {
            id: row
            required property int index
            required property string kind
            required property string name
            required property string comment
            required property string icon
            required property string glyph

            width: list.width
            height: results.rowH
            radius: 11
            color: index === results.sel ? results.root.fillActive : (rowMa.containsMouse ? results.root.fillHover : "transparent")
            Behavior on color { CAnim { ms: 110 } }

            Rectangle {
                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                width: 3
                height: parent.height - 20
                radius: 1.5
                color: results.root.seal
                visible: row.index === results.sel
            }

            IconImage {
                anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                implicitSize: 28
                source: row.kind === "app" && row.icon
                    ? (row.icon.startsWith("/") ? ("file://" + row.icon) : Quickshell.iconPath(row.icon, true))
                    : ""
                visible: source !== ""
            }

            IconText {
                anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                visible: row.kind !== "app"
                text: row.glyph
                fill: row.index === results.sel ? 1 : 0
                color: row.kind === "calc" || row.index === results.sel ? results.root.seal : results.root.ink
                font.pixelSize: 22
            }

            Column {
                anchors {
                    left: parent.left; leftMargin: 56
                    right: parent.right; rightMargin: row.kind === "menu" ? 38 : 16
                    verticalCenter: parent.verticalCenter
                }
                spacing: 2

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: row.name
                    color: row.kind === "calc" ? results.root.seal : results.root.ink
                    font.family: results.root.mono
                    font.pixelSize: row.kind === "calc" ? 16 : 13
                    font.weight: row.kind === "calc" || row.index === results.sel ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: row.comment
                    color: results.root.sumiHi
                    font.family: results.root.mono
                    font.pixelSize: 10
                    elide: Text.ElideRight
                    visible: text !== ""
                }
            }

            IconText {
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                visible: row.kind === "menu"
                text: "chevron_right"
                color: row.index === results.sel ? results.root.seal : results.root.sumiHi
                font.pixelSize: 18
            }

            MouseArea {
                id: rowMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: results.hovered(row.index)
                onClicked: results.activated(row.index)
            }
        }
    }

    Text {
        anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 10 }
        visible: results.showResults && results.entriesModel.count === 0
        textFormat: Text.PlainText
        text: "No matches"
        color: results.root.sumiHi
        font.family: results.root.mono
        font.pixelSize: 12
    }
}

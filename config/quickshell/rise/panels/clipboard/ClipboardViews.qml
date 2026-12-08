pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Item {
    id: views
    required property Theme root
    required property color island
    required property int tab
    required property int sel
    required property int thumbTick
    required property string thumbDir
    required property bool loading
    required property int historyCount
    required property int emojiCount
    required property int kaomojiCount
    required property ListModel shownModel

    readonly property int gridColumns: tab === 1
        ? Math.max(1, Math.floor(grid.width / 48))
        : Math.max(1, Math.floor(grid.width / 170))

    signal hovered(int idx)
    signal copyHistory(int idx)
    signal removeHistory(int idx)
    signal copyText(int idx)

    function emptyMessage(): string {
        if (tab === 1)
            return emojiCount === 0 ? "loading emoji…" : "no matches"
        if (tab === 2)
            return kaomojiCount === 0 ? "loading kaomoji…" : "no matches"
        return historyCount === 0 ? "clipboard history is empty" : "no matches"
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        visible: views.tab === 0
        model: views.tab === 0 ? views.shownModel : null
        currentIndex: views.sel
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: row
            required property int index
            required property string itemId
            required property string text
            required property bool image
            required property string ext

            width: list.width
            height: image ? 76 : 40
            radius: 6
            color: index === views.sel ? views.island : "transparent"
            Behavior on color { CAnim { ms: 120 } }

            Rectangle {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: 3
                height: parent.height - 16
                radius: 2
                color: views.root.seal
                visible: row.index === views.sel
            }

            Rectangle {
                id: thumbBox
                visible: row.image
                anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                width: 96
                height: 60
                radius: 4
                color: views.root.fillIdle
                clip: true

                Image {
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    sourceSize.width: 192
                    source: row.image
                        ? views.root.fileUrl(views.thumbDir + "/" + row.itemId + "." + row.ext) + "?" + views.thumbTick
                        : ""
                }
            }

            Text {
                anchors {
                    left: row.image ? thumbBox.right : parent.left
                    leftMargin: 14
                    right: parent.right
                    rightMargin: 14
                    verticalCenter: parent.verticalCenter
                }
                text: row.text
                textFormat: Text.PlainText
                color: row.image ? views.root.sumiHi : views.root.ink
                font.family: views.root.mono
                font.pixelSize: 12
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                onEntered: views.hovered(row.index)
                onClicked: (mouse) => {
                    if (mouse.button === Qt.MiddleButton)
                        views.removeHistory(row.index)
                    else
                        views.copyHistory(row.index)
                }
            }
        }
    }

    GridView {
        id: grid
        anchors.fill: parent
        visible: views.tab !== 0
        clip: true
        model: views.tab !== 0 ? views.shownModel : null
        cellWidth: width / views.gridColumns
        cellHeight: views.tab === 1 ? 48 : 40
        currentIndex: views.sel
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, GridView.Contain)
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            id: cell
            required property int index
            required property string text

            width: grid.cellWidth - 4
            height: grid.cellHeight - 4
            radius: 6
            color: index === views.sel ? views.island : "transparent"
            border.color: index === views.sel ? views.root.seal : "transparent"
            border.width: 1

            Text {
                anchors.fill: parent
                anchors.margins: 4
                text: cell.text
                textFormat: Text.PlainText
                color: views.root.ink
                font.pixelSize: views.tab === 1 ? 24 : 13
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: views.hovered(cell.index)
                onClicked: views.copyText(cell.index)
            }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: (views.tab !== 0 || !views.loading) && views.shownModel.count === 0
        textFormat: Text.PlainText
        text: views.emptyMessage()
        color: views.root.sumiHi
        font.family: views.root.mono
        font.pixelSize: 12
    }
}

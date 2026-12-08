pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../ext/services" as Services

Item {
    id: gridWrap
    required property Theme root
    required property WallpaperSource source
    required property string mode

    readonly property int columns: Math.max(2, Math.floor(width / 220))
    readonly property int tileW: Math.floor(width / columns)
    readonly property int tileH: Math.round(tileW * 0.70)

    GridView {
        id: view
        anchors.fill: parent
        clip: true
        cellWidth: gridWrap.tileW
        cellHeight: gridWrap.tileH
        model: gridWrap.source.visibleItems
        visible: gridWrap.source.visibleItems.count > 0

        delegate: Item {
            id: tile
            required property string itemId
            required property string title
            required property string path
            required property string thumb
            required property string meta
            required property string fullUrl

            readonly property bool isCurrent: (gridWrap.mode === "wallpaper" && path === Services.WallpaperEngine.current)
                || (gridWrap.mode === "theme" && title === gridWrap.root.currentThemeName)
            readonly property bool isDownloading: gridWrap.source.busyId === itemId

            width: view.cellWidth
            height: view.cellHeight

            Rectangle {
                anchors.fill: parent
                anchors.margins: 5
                radius: gridWrap.root.tileRadius
                color: gridWrap.root.frameWeak
                border.color: tile.isCurrent ? gridWrap.root.seal
                    : (tileArea.containsMouse ? gridWrap.root.ink : gridWrap.root.panelBorder)
                border.width: tile.isCurrent ? 2 : 1
                clip: true

                Image {
                    anchors.fill: parent
                    source: tile.thumb
                    visible: tile.thumb !== ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 360
                    sourceSize.height: 240
                }

                Text {
                    anchors.centerIn: parent
                    visible: tile.thumb === ""
                    text: gridWrap.mode === "videos" ? "▶" : "◈"
                    textFormat: Text.PlainText
                    color: gridWrap.root.muted
                    font.family: gridWrap.root.mono
                    font.pixelSize: 28
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 36
                    color: Qt.rgba(gridWrap.root.paper.r, gridWrap.root.paper.g, gridWrap.root.paper.b, 0.82)

                    Column {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.topMargin: 4
                        spacing: 1

                        Text {
                            width: parent.width
                            text: tile.isDownloading ? "Downloading…" : tile.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: tile.isCurrent ? gridWrap.root.seal : gridWrap.root.ink
                            font.family: gridWrap.root.mono
                            font.pixelSize: 11
                            font.weight: tile.isCurrent ? Font.DemiBold : Font.Normal
                        }

                        Text {
                            width: parent.width
                            text: tile.meta
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: gridWrap.root.muted
                            font.family: gridWrap.root.mono
                            font.pixelSize: 10
                        }
                    }
                }

                MouseArea {
                    id: tileArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: gridWrap.source.activateItem(tile.itemId, tile.title, tile.path, tile.fullUrl)
                }

                Rectangle {
                    visible: tileArea.containsMouse && tile.path !== "" && (gridWrap.mode === "screenshots" || gridWrap.mode === "videos")
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 6
                    width: copyLabel.implicitWidth + 12
                    height: 22
                    radius: 4
                    color: Qt.rgba(gridWrap.root.paper.r, gridWrap.root.paper.g, gridWrap.root.paper.b, 0.88)
                    border.color: gridWrap.root.panelBorder
                    border.width: 1

                    Text {
                        id: copyLabel
                        anchors.centerIn: parent
                        text: "copy"
                        textFormat: Text.PlainText
                        color: gridWrap.root.ink
                        font.family: gridWrap.root.mono
                        font.pixelSize: 10
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: gridWrap.source.copyPath(tile.path)
                    }
                }
            }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 6
        visible: gridWrap.source.visibleItems.count === 0

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: gridWrap.source.phase === "loading" ? "Loading…"
                : (gridWrap.source.phase === "error" ? "Unavailable" : "No items found")
            textFormat: Text.PlainText
            color: gridWrap.source.phase === "error" ? gridWrap.root.warn : gridWrap.root.ink
            font.family: gridWrap.root.mono
            font.pixelSize: 14
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: gridWrap.source.statusText
            textFormat: Text.PlainText
            color: gridWrap.root.muted
            font.family: gridWrap.root.mono
            font.pixelSize: 11
        }
    }
}

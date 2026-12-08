pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../.."

Item {
    id: content
    required property Theme root
    required property string mode
    signal modeSelected(string nextMode)
    signal closeRequested()

    Component.onCompleted: source.reload(content.mode, "")

    onModeChanged: {
        header.clearSearch()
        source.reload(content.mode, "")
    }

    Timer {
        id: searchDebounce
        interval: 380
        repeat: false
        onTriggered: {
            if (content.mode === "wallhaven")
                source.reload("wallhaven", header.queryText)
            else
                source.applyFilter(header.queryText)
        }
    }

    WallpaperSource {
        id: source
        themeRoot: content.root
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        WallpaperHeader {
            id: header
            Layout.fillWidth: true
            root: content.root
            mode: content.mode
            busy: source.phase === "loading"
            onModeSelected: function(nextMode) { content.modeSelected(nextMode) }
            onQueryEdited: function(text) {
                if (content.mode === "wallhaven")
                    searchDebounce.restart()
                else
                    source.applyFilter(text)
            }
            onQuerySubmitted: function(text) {
                searchDebounce.stop()
                if (content.mode === "wallhaven")
                    source.reload("wallhaven", text)
                else
                    source.applyFilter(text)
            }
            onRefreshRequested: source.reload(content.mode, header.queryText)
            onCloseRequested: content.closeRequested()
        }

        WallpaperGrid {
            Layout.fillWidth: true
            Layout.fillHeight: true
            root: content.root
            source: source
            mode: content.mode
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: source.statusText !== "" ? source.statusText : (source.visibleItems.count + " items")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: source.phase === "error" ? content.root.warn : content.root.muted
                font.family: content.root.mono
                font.pixelSize: 11
            }

            Text {
                text: "Esc to close"
                textFormat: Text.PlainText
                color: content.root.muted
                font.family: content.root.mono
                font.pixelSize: 11
            }
        }
    }
}

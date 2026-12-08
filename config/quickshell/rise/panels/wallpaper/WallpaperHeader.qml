pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../.."

ColumnLayout {
    id: header
    required property Theme root
    required property string mode
    property bool busy: false
    readonly property string queryText: searchInput.text

    signal modeSelected(string nextMode)
    signal queryEdited(string text)
    signal querySubmitted(string text)
    signal refreshRequested()
    signal closeRequested()

    spacing: 10

    function clearSearch(): void {
        searchInput.text = ""
    }

    ListModel {
        id: tabModel
        ListElement { key: "wallpaper"; label: "Wallpaper" }
        ListElement { key: "theme"; label: "Theme" }
        ListElement { key: "screenshots"; label: "Screenshots" }
        ListElement { key: "videos"; label: "Videos" }
        ListElement { key: "wallhaven"; label: "Wallhaven" }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Row {
            spacing: 6

            Repeater {
                model: tabModel

                delegate: Rectangle {
                    id: tabBtn
                    required property string key
                    required property string label
                    readonly property bool selected: header.mode === key

                    height: 32
                    width: tabLabel.implicitWidth + 24
                    radius: header.root.panelButtonRadius
                    color: selected ? header.root.fillActive : (tabArea.containsMouse ? header.root.fillHover : header.root.fillIdle)
                    border.color: selected ? header.root.seal : header.root.panelBorder
                    border.width: 1

                    Text {
                        id: tabLabel
                        anchors.centerIn: parent
                        text: tabBtn.label
                        textFormat: Text.PlainText
                        color: tabBtn.selected ? header.root.seal : header.root.ink
                        font.family: header.root.mono
                        font.pixelSize: 12
                        font.weight: tabBtn.selected ? Font.DemiBold : Font.Normal
                    }

                    MouseArea {
                        id: tabArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: header.modeSelected(tabBtn.key)
                    }
                }
            }
        }

        Item { Layout.fillWidth: true }

        Rectangle {
            width: 32
            height: 32
            radius: header.root.panelButtonRadius
            color: refreshArea.containsMouse ? header.root.fillHover : header.root.fillIdle
            border.color: header.root.panelBorder
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: header.busy ? "…" : "↻"
                textFormat: Text.PlainText
                color: header.root.ink
                font.family: header.root.mono
                font.pixelSize: 14
            }

            MouseArea {
                id: refreshArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: header.refreshRequested()
            }
        }

        Rectangle {
            width: 32
            height: 32
            radius: header.root.panelButtonRadius
            color: closeArea.containsMouse ? header.root.fillHover : header.root.fillIdle
            border.color: header.root.panelBorder
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: "×"
                textFormat: Text.PlainText
                color: header.root.ink
                font.family: header.root.mono
                font.pixelSize: 16
            }

            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: header.closeRequested()
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        height: 36
        radius: header.root.panelButtonRadius
        color: header.root.bg
        border.color: searchInput.activeFocus ? header.root.seal : header.root.panelBorder
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 8

            TextInput {
                id: searchInput
                Layout.fillWidth: true
                verticalAlignment: TextInput.AlignVCenter
                color: header.root.ink
                selectionColor: header.root.fillActive
                font.family: header.root.mono
                font.pixelSize: 13
                clip: true
                onTextEdited: header.queryEdited(text)
                onAccepted: header.querySubmitted(text)

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text.length === 0
                    text: header.mode === "wallhaven" ? "Search Wallhaven (press Enter)…" : "Filter " + header.mode + "…"
                    textFormat: Text.PlainText
                    color: header.root.muted
                    font.family: header.root.mono
                    font.pixelSize: 13
                }
            }

            Text {
                visible: searchInput.text.length > 0
                text: "clear"
                textFormat: Text.PlainText
                color: header.root.muted
                font.family: header.root.mono
                font.pixelSize: 11

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        searchInput.text = ""
                        header.queryEdited("")
                    }
                }
            }
        }
    }
}

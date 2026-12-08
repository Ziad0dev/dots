pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "../../modules"
import "../dash"

Item {
    id: tab
    required property Theme root
    required property M3Palette m3

    property bool syncing: true
    property string statusText: "Saved"
    readonly property string scratchPath: Quickshell.env("HOME") + "/.local/state/dots/shell/ext/scratchpad.txt"

    function flushSave() {
        saveTimer.stop()
        scratchFile.setText(editor.text)
        tab.statusText = "Saved"
    }

    function clearPad() {
        tab.syncing = true
        editor.text = ""
        tab.syncing = false
        flushSave()
    }

    function copyAll() {
        if (editor.text === "") return
        Quickshell.execDetached(["wl-copy", "--", editor.text])
        tab.statusText = "Copied"
    }

    FileView {
        id: scratchFile
        path: tab.scratchPath
        watchChanges: false
        printErrors: false
        onLoaded: {
            tab.syncing = true
            editor.text = scratchFile.text()
            tab.syncing = false
            tab.statusText = "Saved"
        }
        onLoadFailed: {
            tab.syncing = false
            tab.statusText = "Ready"
        }
    }

    Timer {
        id: saveTimer
        interval: 350
        onTriggered: tab.flushSave()
    }

    Column {
        anchors.fill: parent
        spacing: 10

        Item {
            id: toolbar
            width: parent.width
            height: 32

            DText {
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: tab.statusText + " · " + editor.text.length + " chars"
                color: tab.m3.onSurfaceVariant
                font.pointSize: 10
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                DButton {
                    dash: tab.m3
                    height: 30
                    icon: "content_copy"
                    label: "Copy"
                    onClicked: tab.copyAll()
                }
                DButton {
                    dash: tab.m3
                    height: 30
                    icon: "delete_sweep"
                    label: "Clear"
                    onClicked: tab.clearPad()
                }
            }
        }

        Rectangle {
            width: parent.width
            height: Math.max(0, parent.height - toolbar.height - 10)
            radius: 14
            color: tab.m3.surfaceContainer
            border.width: 1
            border.color: editor.activeFocus ? tab.m3.primary : tab.m3.outlineVariant
            clip: true

            Flickable {
                id: scroller
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: width
                contentHeight: Math.max(height, editor.paintedHeight + 24)
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: editor
                    width: scroller.width
                    height: Math.max(scroller.height, paintedHeight + 16)
                    color: tab.m3.onSurface
                    selectionColor: tab.root.seal
                    selectedTextColor: tab.root.paper
                    font.family: tab.root.mono
                    font.pixelSize: 12
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    selectByMouse: true
                    onTextChanged: {
                        if (tab.syncing) return
                        tab.statusText = "Saving…"
                        saveTimer.restart()
                    }
                }

                UiText {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    visible: editor.text === ""
                    text: "Write quick notes here… saved automatically."
                    color: tab.m3.onSurfaceVariant
                    font.family: tab.root.mono
                    font.pixelSize: 12
                }
            }
        }
    }
}

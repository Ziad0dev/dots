pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "wallpaper"

PanelWindow {
    id: picker
    required property Theme root
    property string mode: "wallpaper"
    property bool open: false

    visible: picker.open
    screen: picker.root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-wallpaper-picker"
    WlrLayershell.keyboardFocus: picker.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    function close(): void {
        if (!picker.open)
            return
        picker.open = false
        picker.closed()
    }

    function selectMode(nextMode: string): void {
        if (nextMode === "" || nextMode === picker.mode)
            return
        picker.mode = nextMode
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: picker.open
        Keys.onEscapePressed: picker.close()

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.52)

            MouseArea {
                anchors.fill: parent
                onClicked: picker.close()
            }
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - 64, 1080)
            height: Math.min(parent.height - 80, 740)
            radius: picker.root.panelRadius
            color: picker.root.cardFill
            border.color: picker.root.panelBorder
            border.width: picker.root.panelBorderW
            clip: true

            MouseArea {
                anchors.fill: parent
            }

            Loader {
                id: contentLoader
                anchors.fill: parent
                active: picker.open
                sourceComponent: WallpaperContent {
                    root: picker.root
                    mode: picker.mode
                    onModeSelected: function(nextMode) { picker.selectMode(nextMode) }
                    onCloseRequested: picker.close()
                }
            }
        }
    }
}

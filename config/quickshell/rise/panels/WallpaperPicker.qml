pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "wallpaper"

// Unified floating skewed-slice Carousel for Wallpaper, Theme, Screenshots,
// Videos, and Wallhaven. No dark scrim — floats directly over the desktop.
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

    ListModel {
        id: modeModel
        ListElement { key: "wallpaper"; label: "Wallpaper" }
        ListElement { key: "theme"; label: "Theme" }
        ListElement { key: "screenshots"; label: "Screenshots" }
        ListElement { key: "videos"; label: "Videos" }
        ListElement { key: "wallhaven"; label: "Wallhaven" }
    }

    function close(): void {
        if (!picker.open) return
        picker.open = false
        picker.closed()
    }

    function selectMode(nextMode: string): void {
        if (nextMode === "" || nextMode === picker.mode) return
        picker.mode = nextMode
    }

    function cycleMode(): void {
        for (let i = 0; i < modeModel.count; i++) {
            if (modeModel.get(i).key === picker.mode) {
                picker.mode = modeModel.get((i + 1) % modeModel.count).key
                return
            }
        }
        picker.mode = "wallpaper"
    }

    function handleNavKey(key: int, modifiers: int): bool {
        const ctrl = (modifiers & Qt.ControlModifier) !== 0
        if (key === Qt.Key_Left || (ctrl && key === Qt.Key_H)) { carousel.stepSelection(-1); return true }
        if (key === Qt.Key_Right || (ctrl && key === Qt.Key_L)) { carousel.stepSelection(1); return true }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) { carousel.activateSelected(); return true }
        if (key === Qt.Key_Tab) { picker.cycleMode(); return true }
        return false
    }

    function handleKey(event): void {
        if (event.key === Qt.Key_Escape) {
            if (carousel.filterText !== "") carousel.filterText = ""
            else picker.close()
            event.accepted = true
            return
        }
        if (handleNavKey(event.key, event.modifiers)) { event.accepted = true; return }
        if (event.key === Qt.Key_Backspace) {
            if (carousel.filterText.length > 0) carousel.filterText = carousel.filterText.slice(0, -1)
            event.accepted = true
        } else if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
                   && event.text && event.text.length === 1 && event.text >= " ") {
            carousel.filterText += event.text
            event.accepted = true
        }
    }

    WallpaperSource {
        id: source
        themeRoot: picker.root
    }

    function ensureLoaded(): void {
        if (!picker.open) return
        if (source.mode !== picker.mode || source.allItems.count === 0)
            source.reload(picker.mode, "")
    }

    Component.onCompleted: ensureLoaded()
    onOpenChanged: ensureLoaded()
    onModeChanged: ensureLoaded()

    Item {
        id: keyScope
        anchors.fill: parent
        focus: picker.open
        Keys.onPressed: function(event) { picker.handleKey(event) }

        WallpaperCarousel {
            id: carousel
            anchors.fill: parent
            root: picker.root
            source: source
            mode: picker.mode
            onCloseRequested: picker.close()
        }

        Rectangle {
            z: 600
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(48, (parent.height - carousel.expandedH) / 2 - height - 20)
            width: modeRow.implicitWidth + 16
            height: 34
            radius: picker.root.pillRadius
            color: Qt.rgba(picker.root.paper.r, picker.root.paper.g, picker.root.paper.b, 0.88)
            border.color: picker.root.pillBorder
            border.width: 1

            Row {
                id: modeRow
                anchors.centerIn: parent
                spacing: 4

                Repeater {
                    model: modeModel
                    delegate: Rectangle {
                        id: mBtn
                        required property string key
                        required property string label
                        readonly property bool on: picker.mode === mBtn.key
                        width: mTxt.implicitWidth + 18
                        height: 26
                        radius: picker.root.tileRadius
                        color: mBtn.on ? picker.root.fillActive : (mMa.containsMouse ? picker.root.fillHover : "transparent")
                        border.color: mBtn.on ? picker.root.seal : "transparent"
                        border.width: 1

                        Text {
                            id: mTxt
                            anchors.centerIn: parent
                            text: mBtn.label
                            textFormat: Text.PlainText
                            color: mBtn.on ? picker.root.seal : picker.root.ink
                            font.family: picker.root.mono
                            font.pixelSize: 11
                            font.weight: mBtn.on ? Font.DemiBold : Font.Normal
                        }

                        MouseArea {
                            id: mMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: picker.selectMode(mBtn.key)
                        }
                    }
                }
            }
        }
    }
}

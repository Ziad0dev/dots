pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/modules/switcher/WindowSwitcher.qml), GPL-3.0-or-later.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.ext.services as Svc
import "."
import qs.ext.colors
import qs.ext.components

PanelWindow {
    id: root

    property bool liveCapture: false
    property bool moveCursorToActiveWindow: false

    property bool isActive: false
    property bool specialActive: false

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    visible: isActive
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: isActive ? 1 : 0
    WlrLayershell.namespace: "dots-ext-switcher"

    Rectangle {
        anchors.fill: parent
        color: Colors.surface_dim
        opacity: 0.85

        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blurMultiplier: 1.0
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.3) }
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.2) }
        }
    }

    Rectangle {
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 3
        color: Colors.primary
        opacity: 0.7
    }

    IpcHandler {
        target: "switcher"
        function toggle() { root.toggleExpose() }
        function open()   { if (!root.isActive) root.toggleExpose() }
        function close()  { if (root.isActive)  root.toggleExpose() }
    }

    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (!root.isActive && ev.name !== "activespecial") return
            switch (ev.name) {
                case "openwindow":
                case "closewindow":
                case "changefloatingmode":
                case "movewindow":
                    Hyprland.refreshToplevels()
                    exposeArea.rebuildLayout()
                    exposeArea.refreshThumbs()
                    return
                case "activespecial":
                    const dataStr = String(ev.data)
                    root.specialActive = (dataStr.split(",")[0].length > 0)
                    return
            }
        }
    }

    Timer {
        id: screencopyTimer
        interval: 125
        repeat: true
        running: !root.liveCapture && root.isActive
        onTriggered: exposeArea.refreshThumbs()
    }

    function moveWindowToWorkspace(winAddress, targetWorkspaceId) {
        Svc.Hyprland.dispatch("movetoworkspacesilent " + String(targetWorkspaceId) + ",address:0x" + winAddress)
    }

    function toggleExpose() {
        root.isActive = !root.isActive
        if (root.isActive) {
            exposeArea.currentIndex = -1
            searchBox.reset()
            Hyprland.refreshToplevels()
            exposeArea.rebuildLayout()
            exposeArea.refreshThumbs()
        }
    }

    function refreshThumbs() {
        exposeArea.refreshThumbs()
    }

    FocusScope {
        id: mainScope
        anchors.fill: parent
        focus: true

        Keys.onPressed: (event) => {
            if (!root.isActive) return

            if (event.key === Qt.Key_Escape) {
                root.toggleExpose()
                event.accepted = true
                return
            }

            if (exposeArea.windowCount <= 0) return

            if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                exposeArea.moveSelectionHorizontal(1)
                event.accepted = true
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                exposeArea.moveSelectionHorizontal(-1)
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                exposeArea.moveSelectionVertical(1)
                event.accepted = true
            } else if (event.key === Qt.Key_Up) {
                exposeArea.moveSelectionVertical(-1)
                event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (exposeArea.activateCurrent()) event.accepted = true
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: false
            z: -1
            onClicked: root.toggleExpose()
        }

        Item {
            id: layoutContainer
            anchors.fill: parent
            anchors.margins: 40

            Column {
                id: layoutRoot
                anchors.fill: parent
                anchors.margins: 32
                spacing: 24

                Item {
                    width: parent.width
                    height: 40

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: Colors.primary
                            opacity: 0.9
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                const wc = exposeArea.windowCount
                                const gc = exposeArea.cardCount
                                if (wc === 0) return "No windows"
                                return wc + (wc === 1 ? " window" : " windows") +
                                    (gc > 1 ? "  ·  " + gc + " workspaces" : "")
                            }
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            font.letterSpacing: 0.2
                            color: Colors.on_surface_variant
                            opacity: 0.75
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 16

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "↵ focus  ·  esc close"
                            font.pixelSize: 11
                            color: Colors.on_surface_variant
                            opacity: 0.4
                        }
                    }
                }

                SwitcherExposeArea {
                    id: exposeArea
                    switcher: root
                    width: layoutRoot.width
                    height: layoutRoot.height - searchBox.implicitHeight - layoutRoot.spacing - 40
                }

                Item {
                    width: parent.width
                    height: 60

                    SearchBox {
                        id: searchBox
                        anchors.centerIn: parent
                        width: Math.min(parent.width * 0.55, 520)

                        onTextChanged: function(text) {
                            exposeArea.searchText = text
                        }
                    }
                }
            }
        }
    }

    OpacityAnimator {
        // rise: the window's content (a window isn't an Item)
        target: root.contentItem
        from: 0; to: 1
        duration: 200
        running: root.isActive
    }
}

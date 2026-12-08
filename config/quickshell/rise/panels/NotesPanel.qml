pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "dash"
import "notes"

PanelWindow {
    id: panel
    required property Theme root
    property string initialTab: "notes"
    property bool open: false

    property string currentTab: "notes"

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-notes"
    WlrLayershell.keyboardFocus: panel.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    M3Palette { id: m3; root: panel.root }

    function normalizeTab(name) {
        return name === "scratchpad" ? "scratchpad" : "notes"
    }

    function closePanel() {
        if (!panel.open) return
        panel.open = false
        panel.closed()
    }

    onInitialTabChanged: currentTab = normalizeTab(initialTab)
    onOpenChanged: {
        if (open) currentTab = normalizeTab(initialTab)
    }

    property real reveal: open ? 1 : 0
    Behavior on reveal {
        Anim { kind: panel.open ? "spatial" : "exit" }
    }
    visible: reveal > 0.001

    MouseArea {
        anchors.fill: parent
        onClicked: panel.closePanel()
    }

    FrameCard { root: panel.root; card: card; reveal: panel.reveal; edge: "bar" }

    Rectangle {
        id: card
        width: Math.min(760, parent.width - 48)
        height: Math.min(560, parent.height - 110)
        x: Math.round((parent.width - width) / 2)
        y: panel.root.barPosition === "bottom" ? parent.height - height - 35 : 35
        radius: panel.reveal > 0.001 ? panel.root.panelRadius : 0
        color: m3.sheet
        border.color: panel.root.pillBorder
        border.width: panel.root.frameCardBorderW
        clip: true
        opacity: panel.reveal
        transform: Translate { y: (panel.root.barPosition === "bottom" ? 1 : -1) * (1 - panel.reveal) * 28 }
        focus: panel.open

        PillShadow { theme: panel.root; visible: panel.root.styleShadow && !panel.root.frameOn }

        Keys.onPressed: function(ev) {
            if (ev.key === Qt.Key_Escape) {
                panel.closePanel()
                ev.accepted = true
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            Item {
                id: topBar
                width: parent.width
                height: 36

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    DButton {
                        dash: m3
                        height: 34
                        icon: "sticky_note_2"
                        label: "Notes"
                        checked: panel.currentTab === "notes"
                        onClicked: panel.currentTab = "notes"
                    }
                    DButton {
                        dash: m3
                        height: 34
                        icon: "edit_note"
                        label: "Scratchpad"
                        checked: panel.currentTab === "scratchpad"
                        onClicked: panel.currentTab = "scratchpad"
                    }
                }

                DButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    dash: m3
                    height: 32
                    icon: "close"
                    onClicked: panel.closePanel()
                }
            }

            Rectangle { width: parent.width; height: 1; color: m3.outlineVariant }

            Item {
                width: parent.width
                height: Math.max(0, parent.height - topBar.height - 25)

                NotesTab {
                    visible: panel.currentTab === "notes"
                    anchors.fill: parent
                    root: panel.root
                    m3: m3
                }

                ScratchpadTab {
                    visible: panel.currentTab === "scratchpad"
                    anchors.fill: parent
                    root: panel.root
                    m3: m3
                }
            }
        }
    }
}

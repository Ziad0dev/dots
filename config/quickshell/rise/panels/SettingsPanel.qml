pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "dash"
import "settings"

PanelWindow {
    id: panel
    required property Theme root
    property string initialTab: "general"
    property bool open: false

    property string currentTab: "general"

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-settings"
    WlrLayershell.keyboardFocus: panel.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    M3Palette { id: m3; root: panel.root }

    ListModel {
        id: tabsModel
        ListElement { tabId: "general"; label: "General"; icon: "tune" }
        ListElement { tabId: "appearance"; label: "Appearance"; icon: "palette" }
        ListElement { tabId: "bar"; label: "Bar"; icon: "toolbar" }
    }

    function normalizeTab(name) {
        if (name === "appearance" || name === "bar") return name
        return "general"
    }

    function closePanel() {
        if (!panel.open) return
        panel.open = false
        panel.root.closePanel("settings")
        panel.closed()
    }

    function cycleTab(step) {
        var idx = 0
        for (var i = 0; i < tabsModel.count; i++) {
            if (tabsModel.get(i).tabId === panel.currentTab) idx = i
        }
        var next = (idx + step + tabsModel.count) % tabsModel.count
        panel.currentTab = tabsModel.get(next).tabId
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
        width: Math.min(920, parent.width - 48)
        height: Math.min(640, parent.height - 110)
        x: Math.round((parent.width - width) / 2)
        y: panel.root.barPosition === "bottom" ? parent.height - height - 35 : 35
        radius: panel.reveal > 0.001 ? panel.root.panelRadius : 0
        color: m3.sheet
        border.color: panel.root.pillBorder
        border.width: panel.root.frameCardBorderW
        clip: true
        opacity: panel.reveal
        transform: Translate { y: (panel.root.barPosition === "bottom" ? 1 : -1) * (1 - panel.reveal) * 32 }
        focus: panel.open

        PillShadow { theme: panel.root; visible: panel.root.styleShadow && !panel.root.frameOn }

        Keys.onPressed: function(ev) {
            if (ev.key === Qt.Key_Escape) {
                panel.closePanel()
                ev.accepted = true
            } else if (ev.key === Qt.Key_Tab) {
                panel.cycleTab(1)
                ev.accepted = true
            } else if (ev.key === Qt.Key_Backtab) {
                panel.cycleTab(-1)
                ev.accepted = true
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            id: rail
            x: 16
            y: 18
            width: 184
            spacing: 6

            Row {
                width: parent.width
                leftPadding: 12
                bottomPadding: 10
                spacing: 8

                DText {
                    text: "Settings"
                    color: m3.onSurface
                    font.pointSize: 20
                    font.weight: Font.Medium
                }
            }

            Repeater {
                model: tabsModel
                delegate: Rectangle {
                    id: navBtn
                    required property string tabId
                    required property string label
                    required property string icon
                    readonly property bool selected: panel.currentTab === tabId

                    width: rail.width
                    height: 46
                    radius: height / 2
                    color: selected ? m3.secondaryContainer : navMa.containsMouse ? m3.surfaceContainerHigh : "transparent"
                    Behavior on color { CAnim {} }

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        IconText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: navBtn.icon
                            fill: navBtn.selected ? 1 : 0
                            color: navBtn.selected ? m3.inkOnSecondaryContainer : m3.onSurfaceVariant
                            font.pointSize: 16
                        }
                        DText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: navBtn.label
                            color: navBtn.selected ? m3.inkOnSecondaryContainer : m3.onSurfaceVariant
                            font.pointSize: 12
                            font.weight: Font.Medium
                        }
                    }

                    MouseArea {
                        id: navMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.currentTab = navBtn.tabId
                    }
                }
            }
        }

        Item {
            id: contentHost
            x: rail.x + rail.width + 16
            y: 16
            width: card.width - x - 16
            height: card.height - 32

            Item {
                id: headerBar
                width: parent.width
                height: 36

                DText {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: panel.currentTab === "appearance" ? "Appearance"
                        : panel.currentTab === "bar" ? "Bar" : "General"
                    color: m3.onSurface
                    font.pointSize: 20
                    font.weight: Font.Medium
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

            GeneralTab {
                visible: panel.currentTab === "general"
                anchors.top: headerBar.bottom
                anchors.topMargin: 10
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                root: panel.root
                m3: m3
            }

            AppearanceTab {
                visible: panel.currentTab === "appearance"
                anchors.top: headerBar.bottom
                anchors.topMargin: 10
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                root: panel.root
                m3: m3
            }

            BarTab {
                visible: panel.currentTab === "bar"
                anchors.top: headerBar.bottom
                anchors.topMargin: 10
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                root: panel.root
                m3: m3
            }
        }
    }
}

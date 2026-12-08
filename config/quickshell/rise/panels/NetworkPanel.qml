pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import ".."
import "network"

PanelWindow {
    id: panel
    required property Theme root
    property string initialTab: "wifi"
    property bool open: false

    property string currentTab: "wifi"

    visible: panel.open
    screen: panel.root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-network"
    WlrLayershell.keyboardFocus: panel.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    onOpenChanged: {
        if (panel.open)
            panel.currentTab = normalizeTab(panel.initialTab)
    }

    onInitialTabChanged: {
        if (panel.open)
            panel.currentTab = normalizeTab(panel.initialTab)
    }

    function normalizeTab(tab: string): string {
        if (tab === "bluetooth" || tab === "dns")
            return tab
        return "wifi"
    }

    function close(): void {
        if (!panel.open)
            return
        panel.open = false
        panel.closed()
    }

    ListModel {
        id: tabModel
        ListElement { key: "wifi"; label: "Wi-Fi" }
        ListElement { key: "bluetooth"; label: "Bluetooth" }
        ListElement { key: "dns"; label: "DNS" }
    }

    Item {
        anchors.fill: parent
        focus: panel.open
        Keys.onEscapePressed: panel.close()

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.36)

            MouseArea {
                anchors.fill: parent
                onClicked: panel.close()
            }
        }

        Rectangle {
            id: card
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 44
            anchors.rightMargin: 16
            width: Math.min(parent.width - 32, 420)
            height: Math.min(parent.height - 64, 560)
            radius: panel.root.panelRadius
            color: panel.root.cardFill
            border.color: panel.root.panelBorder
            border.width: panel.root.panelBorderW
            clip: true

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: tabModel

                        delegate: Rectangle {
                            id: tabBtn
                            required property string key
                            required property string label
                            readonly property bool selected: panel.currentTab === key

                            Layout.fillWidth: true
                            height: 32
                            radius: panel.root.panelButtonRadius
                            color: selected ? panel.root.fillActive
                                : (tabMouse.containsMouse ? panel.root.fillHover : panel.root.fillIdle)
                            border.color: selected ? panel.root.seal : panel.root.panelBorder
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: tabBtn.label
                                textFormat: Text.PlainText
                                color: tabBtn.selected ? panel.root.seal : panel.root.ink
                                font.family: panel.root.mono
                                font.pixelSize: 12
                                font.weight: tabBtn.selected ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                id: tabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: panel.currentTab = tabBtn.key
                            }
                        }
                    }

                    Rectangle {
                        width: 32
                        height: 32
                        radius: panel.root.panelButtonRadius
                        color: closeMouse.containsMouse ? panel.root.fillHover : panel.root.fillIdle
                        border.color: panel.root.panelBorder
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "×"
                            textFormat: Text.PlainText
                            color: panel.root.ink
                            font.family: panel.root.mono
                            font.pixelSize: 16
                        }

                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.close()
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        anchors.fill: parent
                        active: panel.open && panel.currentTab === "wifi"
                        sourceComponent: WifiTab { root: panel.root }
                    }

                    Loader {
                        anchors.fill: parent
                        active: panel.open && panel.currentTab === "bluetooth"
                        sourceComponent: BluetoothTab { root: panel.root }
                    }

                    Loader {
                        anchors.fill: parent
                        active: panel.open && panel.currentTab === "dns"
                        sourceComponent: DnsTab { root: panel.root }
                    }
                }
            }
        }
    }
}

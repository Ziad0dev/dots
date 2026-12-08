pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "volume"

PanelWindow {
    id: volPanel
    required property Theme root

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-volume"

    readonly property int barBottom: 35
    readonly property int gap: 8

    VolumeBackend {
        id: backend
        panelOpen: volPanel.root.isPanelOpen("volume")
        panelVisible: volPanel.visible
    }

    property real reveal: root.isPanelOpen("volume") ? 1 : 0
    Behavior on reveal { Anim { kind: "effects" } }
    visible: reveal > 0.001 || (root.popout.last === "volume" && root.popout.shown)
    WlrLayershell.keyboardFocus: root.isPanelOpen("volume") && !root.popout.hoverMode
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    mask: Region {
        readonly property bool hover: volPanel.root.popout.hoverMode
        readonly property int gap: volPanel.root.popout.gap
        x: hover ? popClip.x : 0
        y: hover ? popClip.y - (volPanel.root.popout.barOnTop ? gap : 0) : 0
        width: hover ? popClip.width : volPanel.width
        height: hover ? popClip.height + gap : volPanel.height
    }

    MouseArea {
        anchors.fill: parent
        onClicked: volPanel.root.closePanel("volume")
    }

    PopoutClip {
        id: popClip
        root: volPanel.root
        flag: "volume"
        card: card

        Rectangle {
            id: card
            width: 280
            height: col.implicitHeight + 24
            radius: volPanel.reveal > 0.001 ? volPanel.root.pillRadius : 0
            color: "transparent"
            border.color: volPanel.root.pillBorder
            border.width: 0

            x: popClip.cardX
            y: popClip.cardY
            opacity: volPanel.reveal
            focus: volPanel.root.isPanelOpen("volume")

            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Escape) {
                    volPanel.root.closePanel("volume")
                    event.accepted = true
                }
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            Column {
                id: col
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Item {
                    width: parent.width
                    height: 24

                    UiText {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Volume"
                        color: volPanel.root.ink
                        font.family: volPanel.root.gothic
                        font.pixelSize: 20
                        font.letterSpacing: 0.5
                        font.weight: Font.Medium
                    }

                    UiText {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "✕"
                        color: closeMa.containsMouse ? volPanel.root.seal : volPanel.root.sumi
                        font.pixelSize: 12
                        Behavior on color { CAnim { ms: 120 } }

                        MouseArea {
                            id: closeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: volPanel.root.closePanel("volume")
                        }
                    }
                }

                GrimRule { root: volPanel.root; width: parent.width }

                VolumeOutputSection {
                    width: parent.width
                    root: volPanel.root
                    backend: backend
                }

                VolumeAppsAndMic {
                    width: parent.width
                    root: volPanel.root
                    backend: backend
                    onCloseRequested: volPanel.root.closePanel("volume")
                }
            }
        }
    }

    onVisibleChanged: {
        if (visible)
            backend.refreshAll()
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "control"

PanelWindow {
    id: ctrlPanel
    required property Theme root
    property string colorGid: ""

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-control"

    readonly property int barBottom: 35
    readonly property int gap: 8

    property bool powerOpen: false

    property real reveal: root.isPanelOpen("control") ? 1 : 0
    Behavior on reveal { Anim { kind: ctrlPanel.root.isPanelOpen("control") ? "spatial" : "exit" } }
    visible: reveal > 0.001
    onRevealChanged: {
        if (reveal < 0.01) {
            powerOpen = false
            widgetsSec.compactOpen = false
            styleSec.wsOpen = false
            root.splitsSubVisible = false
            root.wwSubVisible = false
        }
    }
    WlrLayershell.keyboardFocus: root.isPanelOpen("control") ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    ListModel {
        id: pickerOptsModel
        ListElement { label: "Tanzaku"; mode: "tanzaku" }
        ListElement { label: "Hearthstone"; mode: "hearthstone" }
        ListElement { label: "Carousel"; mode: "carousel" }
    }

    MouseArea { anchors.fill: parent; onClicked: ctrlPanel.root.closePanel("control") }

    FrameCard { root: ctrlPanel.root; card: card; reveal: ctrlPanel.reveal }

    Rectangle {
        id: card
        width: 240
        height: col.implicitHeight + 24
        radius: ctrlPanel.reveal > 0.001 ? ctrlPanel.root.pillRadius : 0
        color: ctrlPanel.root.frameCardBg
        border.color: ctrlPanel.root.pillBorder
        border.width: ctrlPanel.root.frameCardBorderW
        PillShadow { theme: ctrlPanel.root; visible: ctrlPanel.root.styleShadow && !ctrlPanel.root.frameOn }

        x: Math.round(Math.max(6, Math.min(ctrlPanel.root.launcherBarX - width / 2, parent.width - width - 6)))
        y: ctrlPanel.root.barPosition === "bottom"
            ? (parent.height - ctrlPanel.barBottom - ctrlPanel.gap - height)
            : (ctrlPanel.barBottom + ctrlPanel.gap)
        opacity: ctrlPanel.reveal
        transformOrigin: ctrlPanel.root.barPosition === "bottom" ? Item.Bottom : Item.Top
        scale: ctrlPanel.root.motionHover ? (0.92 + 0.08 * ctrlPanel.reveal) : 1
        focus: ctrlPanel.root.isPanelOpen("control")

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Escape) {
                ctrlPanel.root.closePanel("control")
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
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    text: "Control"
                    color: ctrlPanel.root.ink
                    font.family: ctrlPanel.root.mono
                    font.pixelSize: 13
                    font.letterSpacing: 2
                    font.weight: Font.Medium
                }

                UiText {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: "✕"
                    color: closeMa.containsMouse ? ctrlPanel.root.seal : ctrlPanel.root.sumi
                    font.pixelSize: 12
                    Behavior on color { CAnim { ms: 120 } }
                    MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ctrlPanel.root.closePanel("control") }
                }
            }

            Rectangle { width: parent.width; height: 1; color: ctrlPanel.root.sep }

            UiText { text: "ACTIONS"; color: ctrlPanel.root.sumiHi; font.family: ctrlPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }
            ControlTile { root: ctrlPanel.root; width: parent.width; label: "Reload"; onActivated: { ctrlPanel.root.closePanel("control"); Quickshell.reload(false) } }
            ControlTile { root: ctrlPanel.root; width: parent.width; label: ctrlPanel.powerOpen ? "Power  ▾" : "Power  ▸"; accent: ctrlPanel.root.seal; onActivated: ctrlPanel.powerOpen = !ctrlPanel.powerOpen }

            Grid {
                width: parent.width
                columns: 2
                columnSpacing: 8
                rowSpacing: 8
                visible: ctrlPanel.powerOpen

                ControlTile { root: ctrlPanel.root; width: ctrlPanel.root.evenW((col.width - 8) / 2); label: "Lock"; onActivated: { ctrlPanel.root.closePanel("control"); Quickshell.execDetached(["dots-lock"]) } }
                ControlTile { root: ctrlPanel.root; width: ctrlPanel.root.evenW((col.width - 8) / 2); label: "Suspend"; onActivated: { ctrlPanel.root.closePanel("control"); Quickshell.execDetached(["systemctl", "suspend"]) } }
                ControlTile { root: ctrlPanel.root; width: ctrlPanel.root.evenW((col.width - 8) / 2); label: "Reboot"; accent: ctrlPanel.root.indigo; onActivated: { ctrlPanel.root.closePanel("control"); Quickshell.execDetached(["systemctl", "reboot"]) } }
                ControlTile { root: ctrlPanel.root; width: ctrlPanel.root.evenW((col.width - 8) / 2); label: "Shutdown"; accent: ctrlPanel.root.seal; onActivated: { ctrlPanel.root.closePanel("control"); Quickshell.execDetached(["systemctl", "poweroff"]) } }
            }

            Rectangle { width: parent.width; height: 1; color: ctrlPanel.root.sep }

            UiText { text: "BAR COLOR"; color: ctrlPanel.root.sumiHi; font.family: ctrlPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }

            Grid {
                width: parent.width
                columns: 3
                columnSpacing: 6
                rowSpacing: 6

                Repeater {
                    model: ctrlPanel.root.barColorOptions
                    delegate: Rectangle {
                        id: barColTile
                        required property string modelData
                        readonly property bool on: ctrlPanel.root.barColor === modelData
                        readonly property bool hovered: cma.containsMouse
                        width: ctrlPanel.root.evenW((col.width - 12) / 3)
                        height: 24
                        radius: ctrlPanel.root.tileRadius
                        color: ctrlPanel.root.paletteColor(modelData)
                        border.color: ctrlPanel.root.sep
                        border.width: 1
                        scale: hovered ? 1.04 : 1.0
                        z: hovered ? 1 : 0
                        Behavior on color { CAnim { ms: 120 } }
                        Behavior on scale { Anim { kind: "spatialFast" } }

                        UiText {
                            anchors.centerIn: parent
                            text: barColTile.modelData === "foreground" ? "FG" : (barColTile.modelData === "border" ? "WB" : barColTile.modelData.slice(-2))
                            color: ctrlPanel.root.paletteContrastColor(barColTile.modelData)
                            font.family: ctrlPanel.root.mono
                            font.pixelSize: 9
                            font.weight: Font.Medium
                        }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 3
                            width: 18
                            height: 2
                            radius: 1
                            visible: barColTile.on
                            color: ctrlPanel.root.paletteContrastColor(barColTile.modelData)
                        }

                        MouseArea {
                            id: cma
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ctrlPanel.root.barColor = barColTile.modelData
                        }
                    }
                }
            }

            Rectangle { width: parent.width; height: 1; color: ctrlPanel.root.sep }

            UiText { text: "SPLITS"; color: ctrlPanel.root.sumiHi; font.family: ctrlPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }
            ControlTile { root: ctrlPanel.root; width: parent.width; label: ctrlPanel.root.splitsSubVisible ? "Splits  ◂" : "Splits  ▸"; active: ctrlPanel.root.splitsSubVisible; accent: ctrlPanel.root.seal; onActivated: ctrlPanel.root.splitsSubVisible = !ctrlPanel.root.splitsSubVisible }

            Rectangle { width: parent.width; height: 1; color: ctrlPanel.root.sep }

            UiText { text: "BAR FUNCTIONS"; color: ctrlPanel.root.sumiHi; font.family: ctrlPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }
            ControlTile { root: ctrlPanel.root; width: parent.width; label: ctrlPanel.root.wwSubVisible ? "Bar Functions  ◂" : "Bar Functions  ▸"; active: ctrlPanel.root.wwSubVisible; onActivated: ctrlPanel.root.wwSubVisible = !ctrlPanel.root.wwSubVisible }

            Rectangle { width: parent.width; height: 1; color: ctrlPanel.root.sep }

            UiText { text: "PICKER-STIL"; color: ctrlPanel.root.sumiHi; font.family: ctrlPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }

            Row {
                id: pickerRow
                width: parent.width
                spacing: 4

                TextMetrics { id: pickMetrics; font.family: ctrlPanel.root.mono; font.pixelSize: 10; text: "0" }
                readonly property real charW: pickMetrics.advanceWidth
                readonly property real sumTextW: 26 * charW
                readonly property real padEach: Math.max(0, (width - spacing * 2 - sumTextW) / 6)

                Repeater {
                    model: pickerOptsModel
                    delegate: Rectangle {
                        id: pickTile
                        required property string label
                        required property string mode
                        readonly property bool on: ctrlPanel.root.pickerStyle === mode
                        readonly property bool hovered: pickMa.containsMouse

                        width: ctrlPanel.root.evenW(label.length * pickerRow.charW + pickerRow.padEach * 2)
                        height: 25
                        radius: ctrlPanel.root.tileRadius
                        color: on ? ctrlPanel.root.fillActive : (hovered ? ctrlPanel.root.fillHover : ctrlPanel.root.fillIdle)
                        border.color: (on || hovered) ? ctrlPanel.root.seal : ctrlPanel.root.sep
                        border.width: 1
                        Behavior on color { CAnim { ms: 120 } }

                        UiText {
                            anchors.centerIn: parent
                            text: pickTile.label
                            color: (pickTile.on || pickTile.hovered) ? ctrlPanel.root.seal : ctrlPanel.root.ink
                            font.family: ctrlPanel.root.mono
                            font.pixelSize: 10
                            font.weight: pickTile.on ? Font.Medium : Font.Normal
                        }

                        MouseArea {
                            id: pickMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ctrlPanel.root.pickerStyle = pickTile.mode
                        }
                    }
                }
            }
        }
    }

    ControlSplitsCard {
        id: splitCard
        root: ctrlPanel.root
        anchorCard: card
        gap: ctrlPanel.gap
        reveal: ctrlPanel.reveal
    }

    Rectangle {
        id: wwCard
        visible: ctrlPanel.root.isPanelOpen("control") && ctrlPanel.root.wwSubVisible
        width: 248
        height: wwCol.implicitHeight + 24
        radius: visible ? ctrlPanel.root.pillRadius : 0
        color: ctrlPanel.root.cardBg
        border.color: ctrlPanel.root.pillBorder
        border.width: ctrlPanel.root.pillBorderW
        PillShadow { theme: ctrlPanel.root }

        x: (card.x + card.width + ctrlPanel.gap + width <= parent.width - 6)
            ? card.x + card.width + ctrlPanel.gap
            : card.x - ctrlPanel.gap - width
        y: (ctrlPanel.root.isPanelOpen("control") && ctrlPanel.root.splitsSubVisible)
            ? (ctrlPanel.root.barPosition === "bottom" ? splitCard.y - ctrlPanel.gap - height : splitCard.y + splitCard.height + ctrlPanel.gap)
            : (ctrlPanel.root.barPosition === "bottom" ? card.y + card.height - height : card.y)
        opacity: ctrlPanel.reveal

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            id: wwCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            ControlWidgetsSection {
                id: widgetsSec
                width: parent.width
                root: ctrlPanel.root
                colorGid: ctrlPanel.colorGid
                onColorGidChanged: ctrlPanel.colorGid = colorGid
            }

            ControlStyleSection {
                id: styleSec
                width: parent.width
                root: ctrlPanel.root
            }
        }
    }
}

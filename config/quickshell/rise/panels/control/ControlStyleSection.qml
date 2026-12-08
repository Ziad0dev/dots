pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Column {
    id: sec
    required property Theme root
    property bool wsOpen: false

    spacing: 8

    ListModel {
        id: wsModeModel
        ListElement { label: "Persist 10"; mode: "10" }
        ListElement { label: "Persist 5"; mode: "5" }
        ListElement { label: "Active"; mode: "active" }
    }

    ListModel {
        id: wsStyleModel
        ListElement { label: "Default"; mode: "default" }
        ListElement { label: "Numbers"; mode: "numbers" }
        ListElement { label: "Magic"; mode: "magic" }
        ListElement { label: "Comet"; mode: "comet" }
        ListElement { label: "Segments"; mode: "segments" }
        ListElement { label: "Occupancy"; mode: "occupancy" }
        ListElement { label: "Icons"; mode: "icons" }
        ListElement { label: "Kanji"; mode: "kanji" }
        ListElement { label: "Runes"; mode: "runes" }
        ListElement { label: "Planets"; mode: "planets" }
        ListElement { label: "Roman"; mode: "roman" }
        ListElement { label: "Lunar"; mode: "lunar" }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    ControlTile {
        root: sec.root
        width: parent.width
        label: sec.wsOpen ? "Workspaces  ▾" : "Workspaces  ▸"
        onActivated: sec.wsOpen = !sec.wsOpen
    }

    Column {
        width: parent.width
        spacing: 8
        visible: sec.wsOpen

        Row {
            id: wsModeRow
            width: parent.width
            spacing: 4

            Repeater {
                model: wsModeModel
                delegate: Rectangle {
                    id: wsmTile
                    required property string label
                    required property string mode
                    readonly property bool on: sec.root.workspaceMode === mode
                    readonly property bool hovered: wsmMa.containsMouse

                    width: sec.root.evenW((wsModeRow.width - wsModeRow.spacing * 2) / 3)
                    height: 25
                    radius: sec.root.tileRadius
                    color: on ? sec.root.fillActive : (hovered ? sec.root.fillHover : sec.root.fillIdle)
                    border.color: (on || hovered) ? sec.root.seal : sec.root.sep
                    border.width: 1
                    Behavior on color { CAnim { ms: 120 } }

                    UiText {
                        anchors.centerIn: parent
                        text: wsmTile.label
                        color: (wsmTile.on || wsmTile.hovered) ? sec.root.seal : sec.root.ink
                        font.family: sec.root.mono
                        font.pixelSize: 10
                        font.weight: wsmTile.on ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: wsmMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sec.root.workspaceMode = wsmTile.mode
                    }
                }
            }
        }

        Grid {
            id: wsStyleRow
            width: parent.width
            columns: 3
            spacing: 4

            Repeater {
                model: wsStyleModel
                delegate: Rectangle {
                    id: wssTile
                    required property string label
                    required property string mode
                    readonly property bool on: sec.root.workspaceStyle === mode
                    readonly property bool hovered: wssMa.containsMouse

                    width: sec.root.evenW((wsStyleRow.width - wsStyleRow.spacing * 2) / 3)
                    height: 25
                    radius: sec.root.tileRadius
                    color: on ? sec.root.fillActive : (hovered ? sec.root.fillHover : sec.root.fillIdle)
                    border.color: (on || hovered) ? sec.root.seal : sec.root.sep
                    border.width: 1
                    Behavior on color { CAnim { ms: 120 } }

                    UiText {
                        anchors.centerIn: parent
                        width: Math.max(0, parent.width - 6)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: wssTile.label
                        color: (wssTile.on || wssTile.hovered) ? sec.root.seal : sec.root.ink
                        font.family: sec.root.mono
                        font.pixelSize: 10
                        font.weight: wssTile.on ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: wssMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sec.root.workspaceStyle = wssTile.mode
                    }
                }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    UiText { text: "STYLE"; color: sec.root.sumiHi; font.family: sec.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }

    Row {
        width: parent.width
        spacing: 4
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 12) / 4); label: "Border"; active: sec.root.styleBorder; onActivated: sec.root.styleBorder = !sec.root.styleBorder }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 12) / 4); label: "Frost"; active: sec.root.styleFrost; onActivated: sec.root.styleFrost = !sec.root.styleFrost }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 12) / 4); label: "Shadow"; active: sec.root.styleShadow; onActivated: sec.root.styleShadow = !sec.root.styleShadow }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 12) / 4); label: "Depth"; active: sec.root.styleDepth; onActivated: sec.root.styleDepth = !sec.root.styleDepth }
    }

    Row {
        width: parent.width
        spacing: 4
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Radius 12"; active: !sec.root.styleRadiusSmall; onActivated: sec.root.styleRadiusSmall = false }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Radius 6"; active: sec.root.styleRadiusSmall; onActivated: sec.root.styleRadiusSmall = true }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Icons"; active: sec.root.styleIconLabels; onActivated: sec.root.styleIconLabels = !sec.root.styleIconLabels }
    }

    Row {
        width: parent.width
        spacing: 4
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Frame"; active: sec.root.styleFrame; onActivated: sec.root.styleFrame = !sec.root.styleFrame }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Edge"; active: sec.root.styleFrameEdge; onActivated: sec.root.styleFrameEdge = !sec.root.styleFrameEdge }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Auto-hide"; active: sec.root.styleAutoHide; onActivated: sec.root.styleAutoHide = !sec.root.styleAutoHide }
    }

    ControlTile { root: sec.root; width: parent.width; label: "Desk clock"; active: sec.root.styleDeskClock; onActivated: sec.root.styleDeskClock = !sec.root.styleDeskClock }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    UiText { text: "MOTION"; color: sec.root.sumiHi; font.family: sec.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }

    Row {
        width: parent.width
        spacing: 4
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Hover"; active: sec.root.motionHover; onActivated: sec.root.motionHover = !sec.root.motionHover }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Sweep"; active: sec.root.motionSweep; onActivated: sec.root.motionSweep = !sec.root.motionSweep }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 8) / 3); label: "Digits"; active: sec.root.motionDigits; onActivated: sec.root.motionDigits = !sec.root.motionDigits }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    UiText { text: "POSITION"; color: sec.root.sumiHi; font.family: sec.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }

    Row {
        width: parent.width
        spacing: 4
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 4) / 2); label: "Top"; active: sec.root.barPosition === "top"; onActivated: sec.root.barPosition = "top" }
        ControlTile { root: sec.root; width: sec.root.evenW((sec.width - 4) / 2); label: "Bottom"; active: sec.root.barPosition === "bottom"; onActivated: sec.root.barPosition = "bottom" }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    UiText { text: "LOGO"; color: sec.root.sumiHi; font.family: sec.root.mono; font.pixelSize: 10; font.letterSpacing: 1 }

    Row {
        width: parent.width
        spacing: 4

        ControlTile {
            root: sec.root
            width: sec.root.evenW((sec.width - 4) / 2)
            label: sec.root.launcherLogoLabel(sec.root.launcherLogoText)
            active: sec.root.launcherLogoMode === "text"
            onActivated: {
                if (sec.root.launcherLogoMode === "text")
                    sec.root.nextLauncherLogoText()
                else
                    sec.root.launcherLogoMode = "text"
            }
        }

        ControlTile {
            root: sec.root
            width: sec.root.evenW((sec.width - 4) / 2)
            label: sec.root.launcherLogoLabel(sec.root.launcherLogoIcon)
            active: sec.root.launcherLogoMode === "icon"
            onActivated: {
                if (sec.root.launcherLogoMode === "icon")
                    sec.root.nextLauncherLogoIcon()
                else
                    sec.root.launcherLogoMode = "icon"
            }
        }
    }
}

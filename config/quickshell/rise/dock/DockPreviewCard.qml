pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import Quickshell.Widgets
import "../modules"

// Live window preview card beside a hovered running dock icon.
Rectangle {
    id: previewCard
    required property QtObject dock
    required property QtObject ctrl
    required property Item shelf

    signal hoverEntered()
    signal hoverExited()

    readonly property variant wins: dock.previewApp ? ctrl.windowsOf(dock.previewApp).slice(0, 4) : []
    readonly property bool open: dock.shown && !dock.menuOpen && dock.previewApp !== null && wins.length > 0
    visible: opacity > 0.01
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.94
    Behavior on opacity { Anim { kind: "effects" } }
    Behavior on scale { Anim { kind: "spatialFast" } }

    // Anchor outside the maximum swelled shelf width so leaving the shelf to
    // click a preview tile never shifts the card away from the pointer.
    x: dock.edge + dock.baseWidth + (dock.maxIcon - dock.iconSize) + 10
    y: Math.max(dock.topReserve, Math.min(dock.height - height - 16, dock.previewAnchorY - height / 2))
    width: 244
    height: previewCol.implicitHeight + 18
    radius: 14
    color: Qt.rgba(dock.root.paper.r, dock.root.paper.g, dock.root.paper.b, dock.root.glassMode ? 0.72 : 0.94)
    border.width: 1
    border.color: Qt.rgba(dock.root.seal.r, dock.root.seal.g, dock.root.seal.b, 0.32)

    // AMOLED liquid-glass top specular sheen (theme-aware)
    Rectangle {
        anchors.fill: parent; anchors.margins: 1
        radius: Math.max(0, parent.radius - 1)
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Qt.rgba(
                    previewCard.dock.root.ink.r, previewCard.dock.root.ink.g, previewCard.dock.root.ink.b,
                    previewCard.dock.root.paperIsDark ? 0.11 : 0.06
                )
            }
            GradientStop { position: 0.30; color: "transparent" }
        }
    }

    HoverHandler {
        onHoveredChanged: {
            previewCard.dock.previewHovered = hovered
            if (hovered) previewCard.hoverEntered()
            else previewCard.hoverExited()
        }
    }

    Column {
        id: previewCol
        x: 10; y: 9
        width: parent.width - 20
        spacing: 8

        Row {
            width: parent.width; spacing: 6
            UiText {
                width: parent.width - winCountBadge.width - 6
                elide: Text.ElideRight; textFormat: Text.PlainText
                text: previewCard.dock.previewApp
                    ? (previewCard.dock.previewApp.entry
                        ? previewCard.dock.previewApp.entry.name
                        : (previewCard.dock.previewApp.appId || ""))
                    : ""
                color: previewCard.dock.root.ink
                font.family: previewCard.dock.root.mono; font.pixelSize: 11; font.weight: Font.DemiBold
            }
            UiText {
                id: winCountBadge
                textFormat: Text.PlainText
                text: previewCard.wins.length > 1 ? String(previewCard.wins.length) : ""
                color: previewCard.dock.root.sumi
                font.family: previewCard.dock.root.mono; font.pixelSize: 10
            }
        }

        Repeater {
            model: previewCard.wins
            delegate: Rectangle {
                id: tile
                required property QtObject modelData
                readonly property bool minimized: previewCard.ctrl.isMinimized(modelData)
                width: previewCol.width; height: 138; radius: 10
                color: tileMa.containsMouse
                    ? Qt.rgba(previewCard.dock.root.seal.r, previewCard.dock.root.seal.g, previewCard.dock.root.seal.b, 0.14)
                    : Qt.rgba(previewCard.dock.root.ink.r, previewCard.dock.root.ink.g, previewCard.dock.root.ink.b, 0.05)
                border.width: modelData.activated || tileMa.containsMouse ? 1.5 : 1
                border.color: modelData.activated
                    ? previewCard.dock.root.seal
                    : tileMa.containsMouse
                        ? Qt.rgba(previewCard.dock.root.seal.r, previewCard.dock.root.seal.g, previewCard.dock.root.seal.b, 0.6)
                        : Qt.rgba(previewCard.dock.root.ink.r, previewCard.dock.root.ink.g, previewCard.dock.root.ink.b, 0.1)
                Behavior on border.color { CAnim { ms: 120 } }

                MouseArea {
                    id: tileMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        previewCard.ctrl.focusWindow(tile.modelData)
                        previewCard.dock.previewApp = null
                        previewCard.dock.previewHovered = false
                    }
                }

                Row {
                    id: tileHdr
                    x: 8; y: 5; width: parent.width - 16; height: 18; spacing: 4

                    UiText {
                        width: parent.width - (tile.minimized ? minTag.width + 6 : 0) - closeBtn.width - 4
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight; textFormat: Text.PlainText
                        text: String(tile.modelData.title || tile.modelData.appId || "Window")
                        color: tile.minimized ? previewCard.dock.root.sumi : previewCard.dock.root.ink
                        font.family: previewCard.dock.root.mono; font.pixelSize: 10
                    }
                    UiText {
                        id: minTag
                        visible: tile.minimized
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText; text: "min"
                        color: previewCard.dock.root.seal
                        font.family: previewCard.dock.root.mono; font.pixelSize: 9
                    }
                    Rectangle {
                        id: closeBtn
                        width: 16; height: 16; radius: 8
                        anchors.verticalCenter: parent.verticalCenter
                        color: closeMa.containsMouse
                            ? Qt.rgba(previewCard.dock.root.barAlert.r, previewCard.dock.root.barAlert.g, previewCard.dock.root.barAlert.b, 0.28)
                            : "transparent"
                        UiText {
                            anchors.centerIn: parent; textFormat: Text.PlainText; text: "×"
                            color: closeMa.containsMouse ? previewCard.dock.root.barAlert : previewCard.dock.root.sumi
                            font.family: previewCard.dock.root.mono; font.pixelSize: 12
                        }
                        MouseArea {
                            id: closeMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: tile.modelData.close()
                        }
                    }
                }

                ClippingRectangle {
                    x: 6; y: 25
                    width: parent.width - 12; height: parent.height - 31; radius: 7
                    color: Qt.rgba(0, 0, 0, 0.35)
                    opacity: tile.minimized ? 0.55 : 1.0

                    ScreencopyView {
                        anchors.fill: parent
                        captureSource: previewCard.open ? tile.modelData : null
                        live: previewCard.open
                    }
                }
            }
        }
    }
}

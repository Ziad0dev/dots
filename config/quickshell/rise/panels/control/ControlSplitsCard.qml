pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Rectangle {
    id: splitCard
    required property Theme root
    required property Item anchorCard
    required property int gap
    required property real reveal

    visible: root.isPanelOpen("control") && root.splitsSubVisible
    width: 248
    height: splitCol.implicitHeight + 24
    radius: visible ? root.pillRadius : 0
    color: root.cardBg
    border.color: root.pillBorder
    border.width: root.pillBorderW
    PillShadow { theme: splitCard.root }

    x: (anchorCard.x + anchorCard.width + gap + width <= parent.width - 6)
        ? anchorCard.x + anchorCard.width + gap
        : anchorCard.x - gap - width
    y: root.barPosition === "bottom" ? (anchorCard.y + anchorCard.height - height) : anchorCard.y
    opacity: reveal

    MouseArea { anchors.fill: parent; onClicked: {} }

    ListModel {
        id: animCycleModel
        ListElement { label: "Stream"; mode: 1; alt: 5 }
        ListElement { label: "Surge"; mode: 2; alt: 6 }
        ListElement { label: "Bolt"; mode: 3; alt: 4 }
    }

    Column {
        id: splitCol
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        UiText {
            text: "SPLITS"
            color: splitCard.root.sumiHi
            font.family: splitCard.root.mono
            font.pixelSize: 10
            font.letterSpacing: 1
        }

        ControlTile { root: splitCard.root; width: parent.width; label: "Split all"; accent: splitCard.root.seal; onActivated: splitCard.root.splitAllBars() }
        ControlTile { root: splitCard.root; width: parent.width; label: "Merge all"; onActivated: splitCard.root.mergeAllBars() }
        ControlTile { root: splitCard.root; width: parent.width; label: "Default layout"; accent: splitCard.root.seal; onActivated: splitCard.root.resetAllBarLayouts() }

        Rectangle { width: parent.width; height: 1; color: splitCard.root.sep }

        UiText {
            text: "GAP ANIM"
            color: splitCard.root.sumiHi
            font.family: splitCard.root.mono
            font.pixelSize: 10
            font.letterSpacing: 1
        }

        Row {
            id: animRow
            width: parent.width
            spacing: 4

            Repeater {
                model: animCycleModel
                delegate: Rectangle {
                    id: animTile
                    required property string label
                    required property int mode
                    required property int alt
                    readonly property bool on: splitCard.root.barAnim === mode || splitCard.root.barAnim === alt
                    readonly property bool hovered: animMa.containsMouse

                    width: splitCard.root.evenW((animRow.width - animRow.spacing * 2) / 3)
                    height: 25
                    radius: splitCard.root.tileRadius
                    color: on ? splitCard.root.fillActive : (hovered ? splitCard.root.fillHover : splitCard.root.fillIdle)
                    border.color: (on || hovered) ? splitCard.root.seal : splitCard.root.sep
                    border.width: 1
                    Behavior on color { CAnim { ms: 120 } }

                    UiText {
                        anchors.centerIn: parent
                        text: splitCard.root.barAnim === animTile.alt ? animTile.label + " 2" : animTile.label
                        color: (animTile.on || animTile.hovered) ? splitCard.root.seal : splitCard.root.ink
                        font.family: splitCard.root.mono
                        font.pixelSize: 11
                        font.weight: animTile.on ? Font.Medium : Font.Normal
                    }

                    MouseArea {
                        id: animMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const n = splitCard.root.barAnim
                            splitCard.root.barAnim = n === animTile.mode ? animTile.alt
                                : (n === animTile.alt ? 0 : animTile.mode)
                        }
                    }
                }
            }
        }

        Row {
            id: animRow2
            width: parent.width
            spacing: 4
            ControlTile { root: splitCard.root; width: splitCard.root.evenW((animRow2.width - 4) / 2); label: "Weave"; active: splitCard.root.barAnim === 9; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 9 ? 0 : 9 }
            ControlTile { root: splitCard.root; width: splitCard.root.evenW((animRow2.width - 4) / 2); label: "Pluck"; active: splitCard.root.barAnim === 10; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 10 ? 0 : 10 }
        }

        Row {
            id: animRow3
            width: parent.width
            spacing: 4
            ControlTile { root: splitCard.root; width: splitCard.root.evenW((animRow3.width - 4) / 2); label: "Embers"; active: splitCard.root.barAnim === 11; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 11 ? 0 : 11 }
            ControlTile { root: splitCard.root; width: splitCard.root.evenW((animRow3.width - 4) / 2); label: "Mercury"; active: splitCard.root.barAnim === 12; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 12 ? 0 : 12 }
        }

        ControlTile { root: splitCard.root; width: parent.width; label: "Scope"; active: splitCard.root.barAnim === 14; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 14 ? 0 : 14 }
        ControlTile { root: splitCard.root; width: parent.width; label: "Harmonic"; active: splitCard.root.barAnim === 13; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 13 ? 0 : 13 }
        ControlTile { root: splitCard.root; width: parent.width; label: "Reactor"; active: splitCard.root.barAnim === 7; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 7 ? 0 : 7 }
        ControlTile { root: splitCard.root; width: parent.width; label: "Quotes"; active: splitCard.root.barAnim === 8; onActivated: splitCard.root.barAnim = splitCard.root.barAnim === 8 ? 0 : 8 }
    }
}

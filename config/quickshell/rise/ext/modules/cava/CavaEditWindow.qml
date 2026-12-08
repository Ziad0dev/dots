pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.ext.services as Services

PanelWindow {
    id: editWin

    required property color resolvedAccent
    signal exitRequested

    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell-deskcava"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    Item {
        id: editRoot
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: editWin.exitRequested()

        // Dim backdrop; clicking empty space exits edit mode.
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.35)
            MouseArea {
                anchors.fill: parent
                onClicked: editWin.exitRequested()
            }
        }

        // The draggable / resizable / skewable box.
        Item {
            id: editBox
            x: Services.CavaWidget.posX
            y: Services.CavaWidget.posY
            width: Services.CavaWidget.boxWidth
            height: Services.CavaWidget.boxHeight
            rotation: Services.CavaWidget.rotation   // around center (default origin)
            // Same 3D tilt as the display, so edit mode is WYSIWYG.
            transform: [
                Rotation {
                    origin.x: Services.CavaWidget.boxWidth / 2
                    origin.y: Services.CavaWidget.boxHeight / 2
                    axis.x: 1; axis.y: 0; axis.z: 0
                    angle: Services.CavaWidget.tiltX
                },
                Rotation {
                    origin.x: Services.CavaWidget.boxWidth / 2
                    origin.y: Services.CavaWidget.boxHeight / 2
                    axis.x: 0; axis.y: 1; axis.z: 0
                    angle: Services.CavaWidget.tiltY
                }
            ]

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(1, 1, 1, 0.04)
                border.color: editWin.resolvedAccent
                border.width: 1
                radius: 4
            }

            CavaVisual {
                anchors.fill: parent
                accentColor: editWin.resolvedAccent
            }

            // Move
            MouseArea {
                id: moveArea
                anchors.fill: parent
                cursorShape: Qt.SizeAllCursor
                property real grabX: 0
                property real grabY: 0
                property real startX: 0
                property real startY: 0
                onPressed: mouse => {
                    var p = moveArea.mapToItem(editRoot, mouse.x, mouse.y);
                    moveArea.grabX = p.x;
                    moveArea.grabY = p.y;
                    moveArea.startX = Services.CavaWidget.posX;
                    moveArea.startY = Services.CavaWidget.posY;
                }
                onPositionChanged: mouse => {
                    var p = moveArea.mapToItem(editRoot, mouse.x, mouse.y);
                    Services.CavaWidget.posX = Math.round(moveArea.startX + (p.x - moveArea.grabX));
                    Services.CavaWidget.posY = Math.round(moveArea.startY + (p.y - moveArea.grabY));
                }
                onReleased: Services.CavaWidget.save()
            }

            CavaEditHandles {
                editRoot: editRoot
                editBox: editBox
                resolvedAccent: editWin.resolvedAccent
            }
        }

        // Toolbar (top center)
        CavaEditToolbar {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 16
            resolvedAccent: editWin.resolvedAccent
            onDoneClicked: editWin.exitRequested()
        }
    }
}

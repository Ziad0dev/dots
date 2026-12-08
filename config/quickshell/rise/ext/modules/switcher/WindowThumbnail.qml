pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/modules/switcher/WindowThumbnail.qml), GPL-3.0-or-later.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import Qt5Compat.GraphicalEffects
import qs.ext.services as Svc
import qs.ext.colors
import qs.ext.components

Item {
    id: thumbContainer

    property QtObject hWin: null
    // rise: the switcher and its grid, passed in (they were read off its
    // ids, `root` and `exposeArea`, through the creation context)
    property WindowSwitcher switcher: null
    property SwitcherExposeArea area: null
    property int itemIndex: -1
    // rise: these were read off a `root` this file can't see (upstream bug)
    property bool animateWindows: true

    readonly property QtObject wHandle: hWin ? hWin.wayland : null
    readonly property string winKey: hWin ? String(hWin.address) : ""

    property real lastX: NaN
    property real lastY: NaN

    property real thumbW: -1
    property real thumbH: -1

    property bool hovered: false

    property real targetX: -1000
    property real targetY: -1000
    property real targetZ: 0
    property real targetRotation: 0

    property bool moveCursorToActiveWindow: false

    width: thumbW
    height: thumbH

    x: 0
    y: 0
    z: targetZ
    rotation: 0

    visible: !!wHandle

    NumberAnimation {
        id: animX
        target: thumbContainer
        property: "x"
        duration: thumbContainer.animateWindows ? 100 : 0
        easing.type: Easing.OutQuad
    }
    NumberAnimation {
        id: animY
        target: thumbContainer
        property: "y"
        duration: thumbContainer.animateWindows ? 100 : 0
        easing.type: Easing.OutQuad
    }
    NumberAnimation {
        id: animRotation
        target: thumbContainer
        property: "rotation"
        duration: 400
        easing.type: Easing.OutBack
        easing.overshoot: 1.2
    }

    function updateLastPos() {
        thumbContainer.lastX = x
        thumbContainer.lastY = y
    }

    onTargetXChanged: {
        if (!thumbContainer.animateWindows) {
            x = targetX
            updateLastPos()
            return
        }

        const startX = isNaN(thumbContainer.lastX) ? targetX : thumbContainer.lastX
        if (startX === targetX) {
            x = targetX
            updateLastPos()
            return
        }

        animX.stop()
        animX.from = startX
        animX.to = targetX
        animX.start()
    }

    onTargetYChanged: {
        if (!thumbContainer.animateWindows) {
            y = targetY
            updateLastPos()
            return
        }

        const startY = isNaN(thumbContainer.lastY) ? targetY : thumbContainer.lastY
        if (startY === targetY) {
            y = targetY
            updateLastPos()
            return
        }

        animY.stop()
        animY.from = startY
        animY.to = targetY
        animY.start()
    }

    onTargetRotationChanged: {
        rotation = targetRotation
        animRotation.stop()
        animRotation.from = 0
        animRotation.to = targetRotation
        animRotation.start()
    }

    onXChanged: updateLastPos()
    onYChanged: updateLastPos()

    Component.onCompleted: {
        rotation = targetRotation
        if (!thumbContainer.animateWindows) {
            x = targetX
            y = targetY
            updateLastPos()
        }
    }

    function isSpecialWorkspace(win) {
        const ws = win.workspace
        if (!ws) return false
        if (ws < 0) return true
        return String(ws.name || "").startsWith("special")
    }

    function moveCursorToClient(win) {
        const ci = win.lastIpcObject
        if (!ci || !ci.at || !ci.size) return
        const cx = ci.at[0] + (ci.size[0] / 2)
        const cy = ci.at[1] + (ci.size[1] / 2)
        Svc.Hyprland.dispatch("movecursor " + cx + " " + cy)
    }

    function activateWindow() {
        if (!hWin) return

        if (thumbContainer.switcher.specialActive && !isSpecialWorkspace(hWin)) {
            Svc.Hyprland.dispatch("togglespecialworkspace")
        }

        if (hWin.workspace) {
            hWin.workspace.activate()
        }

        thumbContainer.switcher.toggleExpose()
        Svc.Hyprland.dispatch("focuswindow address:0x" + hWin.address)
        Svc.Hyprland.dispatch("alterzorder top")
        if (thumbContainer.moveCursorToActiveWindow) {
            moveCursorToClient(hWin)
        }
    }

    function closeWindow() {
        if (!hWin) return
        Svc.Hyprland.dispatch("closewindow address:0x" + hWin.address)
    }

    function refreshThumb() {
        if (thumbLoader.item) {
            thumbLoader.item.captureFrame()
        }
    }

    Item {
        id: card
        anchors.fill: parent

        scale: thumbContainer.hovered ? 1.05 : 0.95
        transformOrigin: Item.Center

        Behavior on scale {
            NumberAnimation { duration: 100; easing.type: Easing.OutQuad }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton

            onEntered: {
                thumbContainer.area.currentIndex = thumbContainer.itemIndex
            }
            onClicked: event => {
                thumbContainer.area.currentIndex = thumbContainer.itemIndex

                if (event.button === Qt.LeftButton) {
                    thumbContainer.activateWindow()
                }
                if (event.button === Qt.MiddleButton) {
                    thumbContainer.closeWindow()
                }
            }
            onExited: {
                if (thumbContainer.area.currentIndex === thumbContainer.itemIndex) {
                    thumbContainer.area.currentIndex = -1
                }
            }
        }

        RectangularShadow {
            anchors.fill: parent
            radius: 16
            blur: 24
            spread: 10
            color: "#55000000"
            cached: true
        }

        Loader {
            id: thumbLoader
            anchors.fill: parent
            active: thumbContainer.switcher && thumbContainer.switcher.isActive && !!thumbContainer.wHandle
            sourceComponent: ScreencopyView {
                id: thumb
                anchors.fill: parent
                captureSource: thumbContainer.wHandle
                live: thumbContainer.switcher.liveCapture && thumbContainer.switcher.isActive
                paintCursor: false
                visible: thumbContainer.switcher.isActive && thumbContainer.wHandle && hasContent

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: thumb.width
                        height: thumb.height
                        radius: 16
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: thumbContainer.hovered
                        ? Qt.rgba(
                            Qt.color(Colors.primary).r,
                            Qt.color(Colors.primary).g,
                            Qt.color(Colors.primary).b, 0.08)
                        : "transparent"
                    border.width: thumbContainer.hovered ? 2 : 1
                    border.color: thumbContainer.hovered
                        ? Colors.primary
                        : Qt.rgba(1, 1, 1, 0.12)
                    radius: 16
                    Behavior on border.width { NumberAnimation { duration: 120 } }
                    Behavior on color        { ColorAnimation  { duration: 150 } }
                    Behavior on border.color { ColorAnimation  { duration: 150 } }
                }
            }
        }

        Rectangle {
            id: badge
            z: 100
            width: Math.min(titleText.implicitWidth + 24, thumbContainer.thumbW * 0.8)
            height: 26

            x: (card.width - width) / 2
            y: card.height - height - 10

            radius: 13
            color: Qt.rgba(0, 0, 0, thumbContainer.hovered ? 0.72 : 0.55)
            border.width: 1
            border.color: thumbContainer.hovered
                ? Qt.rgba(
                    Qt.color(Colors.primary).r,
                    Qt.color(Colors.primary).g,
                    Qt.color(Colors.primary).b, 0.6)
                : Qt.rgba(1, 1, 1, 0.10)

            Behavior on color        { ColorAnimation  { duration: 150 } }
            Behavior on border.color { ColorAnimation  { duration: 150 } }

            StyledText {
                id: titleText
                anchors.centerIn: parent
                width: parent.width - 16
                text: thumbContainer.hWin ? thumbContainer.hWin.title : ""
                color: thumbContainer.hovered ? "white" : Qt.rgba(1, 1, 1, 0.75)
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                Behavior on color { ColorAnimation { duration: 150 } }
            }
        }
    }
}

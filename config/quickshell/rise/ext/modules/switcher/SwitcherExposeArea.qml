pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Hyprland
import qs.ext.colors
import qs.ext.components

Item {
    id: exposeArea

    required property WindowSwitcher switcher
    property int currentIndex: 0
    property string searchText: ""

    readonly property int windowCount: layout.windowModel.count
    readonly property int cardCount: layout.cardModel.count

    SwitcherLayout {
        id: layout
    }

    function rebuildLayout() {
        layout.rebuild(exposeArea.switcher.isActive, exposeArea.searchText, exposeArea.width, exposeArea.height)
    }

    onSearchTextChanged: {
        rebuildLayout()
        currentIndex = (layout.windowModel.count > 0) ? 0 : -1
    }
    onWidthChanged: rebuildLayout()
    onHeightChanged: rebuildLayout()

    Connections {
        target: exposeArea.switcher
        function onIsActiveChanged() { exposeArea.rebuildLayout() }
    }

    Connections {
        target: Hyprland.toplevels
        enabled: exposeArea.switcher.isActive
        function onValuesChanged() { exposeArea.rebuildLayout() }
    }

    QtObject {
        id: dragState
        property bool active: false
        property int winIndex: -1
        property string winAddress: ""
        property int sourceWorkspace: -1
        property int hoverCardIndex: -1
        property real ghostX: 0
        property real ghostY: 0
        property real ghostW: 0
        property real ghostH: 0
        property string ghostLabel: ""
    }

    function refreshThumbs() {
        if (!exposeArea.switcher.isActive) return
        for (let i = 0; i < winRepeater.count; ++i) {
            const it = winRepeater.itemAt(i)
            if (it && it.visible && it.refreshThumb) it.refreshThumb()
        }
    }

    function activateCurrent() {
        const item = winRepeater.itemAt(exposeArea.currentIndex)
        if (item && item.activateWindow) {
            item.activateWindow()
            return true
        }
        return false
    }

    function moveSelectionHorizontal(delta) {
        const total = winRepeater.count
        if (total <= 0) return
        const start = exposeArea.currentIndex
        for (let step = 1; step <= total; ++step) {
            const candidate = (start + delta * step + total) % total
            const it = winRepeater.itemAt(candidate)
            if (it && it.visible) {
                exposeArea.currentIndex = candidate
                return
            }
        }
    }

    function _verticalMetrics(it, curCx, curCy, dir) {
        const cx = it.x + it.width / 2
        const cy = it.y + it.height / 2
        const dy = cy - curCy
        if ((dir > 0 && dy <= 0) || (dir < 0 && dy >= 0)) return null
        return { absDy: Math.abs(dy), absDx: Math.abs(cx - curCx) }
    }

    function moveSelectionVertical(dir) {
        const total = winRepeater.count
        const startIndex = exposeArea.currentIndex
        const currentItem = winRepeater.itemAt(startIndex)
        if (!currentItem || !currentItem.visible) {
            moveSelectionHorizontal(dir > 0 ? 1 : -1)
            return
        }
        const curCx = currentItem.x + currentItem.width / 2
        const curCy = currentItem.y + currentItem.height / 2
        let bestIndex = -1, bestDy = 99999999, bestDx = 99999999
        for (let i = 0; i < total; ++i) {
            const it = winRepeater.itemAt(i)
            if (!it || !it.visible || i === startIndex) continue
            const m = _verticalMetrics(it, curCx, curCy, dir)
            if (m && (m.absDy < bestDy || (m.absDy === bestDy && m.absDx < bestDx))) {
                bestDy = m.absDy; bestDx = m.absDx; bestIndex = i
            }
        }
        if (bestIndex >= 0) exposeArea.currentIndex = bestIndex
    }

    function _finishDrop() {
        const hci = dragState.hoverCardIndex
        if (hci >= 0 && hci < layout.cardModel.count) {
            const targetWs = layout.cardModel.get(hci).workspaceId
            if (targetWs !== dragState.sourceWorkspace) {
                exposeArea.switcher.moveWindowToWorkspace(dragState.winAddress, targetWs)
                Qt.callLater(function() {
                    Hyprland.refreshToplevels()
                    exposeArea.rebuildLayout()
                    exposeArea.refreshThumbs()
                })
            }
        }
        dragState.active = false
        dragState.winIndex = -1
        dragState.hoverCardIndex = -1
    }

    Repeater {
        model: layout.windowModel

        delegate: Item {
            required property int index
            required property real posX
            required property real posY
            required property real winWidth
            required property real winHeight

            x: posX - 6
            y: posY - 6
            width:  winWidth  + 12
            height: winHeight + 12
            visible: exposeArea.currentIndex === index

            Rectangle {
                anchors.fill: parent
                radius: 10
                color: "transparent"
                border.width: 2
                border.color: Colors.primary
                opacity: 0.9

                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: Colors.primary
                    opacity: 0.1
                }
            }
        }
    }

    Repeater {
        id: winRepeater
        model: layout.windowModel

        delegate: Item {
            id: thumbWrapper

            required property int index
            required property string winAddress
            required property string winTitle
            required property int workspaceId
            required property real posX
            required property real posY
            required property real winWidth
            required property real winHeight
            required property int winZ
            required property real winRotation

            x: posX
            y: posY
            width:  winWidth
            height: winHeight
            visible: true
            opacity: (dragState.active && dragState.winIndex === index) ? 0.25 : 1.0
            z: (exposeArea.currentIndex === index) ? 1000 : winZ

            function activateWindow() { thumb.activateWindow() }
            function refreshThumb() { thumb.refreshThumb() }

            WindowThumbnail {
                id: thumb
                switcher: exposeArea.switcher
                area: exposeArea
                itemIndex: thumbWrapper.index
                hWin: layout.toplevelFor(thumbWrapper.winAddress)
                thumbW: thumbWrapper.winWidth
                thumbH: thumbWrapper.winHeight
                targetX: 0
                targetY: 0
                targetZ: 0
                targetRotation: thumbWrapper.winRotation
                hovered: thumbWrapper.activeFocus || (exposeArea.currentIndex === thumbWrapper.index && !dragState.active)
                moveCursorToActiveWindow: exposeArea.switcher.moveCursorToActiveWindow

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Colors.shadow
                    shadowOpacity: 0.35
                    shadowBlur: 0.5
                    shadowHorizontalOffset: 2
                    shadowVerticalOffset: 2
                }
            }

            Rectangle {
                z: 200
                anchors { top: parent.top; right: parent.right; topMargin: 6; rightMargin: 6 }
                width: wsNumText.implicitWidth + 12
                height: 20
                radius: 10
                color: Qt.rgba(0, 0, 0, 0.55)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.15)

                StyledText {
                    id: wsNumText
                    anchors.centerIn: parent
                    text: String(thumbWrapper.workspaceId)
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    color: Qt.rgba(1, 1, 1, 0.85)
                }
            }

            MouseArea {
                id: dragCapture
                anchors.fill: parent
                drag.threshold: 8
                preventStealing: dragState.active

                property real pressX: 0
                property real pressY: 0
                property bool dragStarted: false

                onPressed: (mouse) => {
                    pressX = mouse.x
                    pressY = mouse.y
                    dragStarted = false
                    exposeArea.currentIndex = thumbWrapper.index
                }

                onPositionChanged: (mouse) => {
                    const dx = mouse.x - pressX
                    const dy = mouse.y - pressY
                    if (!dragStarted && (Math.abs(dx) > 8 || Math.abs(dy) > 8)) {
                        dragStarted = true
                        dragState.winIndex        = thumbWrapper.index
                        dragState.winAddress      = thumbWrapper.winAddress
                        dragState.sourceWorkspace = thumbWrapper.workspaceId
                        dragState.ghostW          = thumbWrapper.winWidth
                        dragState.ghostH          = thumbWrapper.winHeight
                        dragState.ghostLabel      = thumbWrapper.winTitle
                        dragState.active          = true
                    }
                    if (dragState.active) {
                        const pt = mapToItem(exposeArea,
                            mouse.x - dragState.ghostW / 2,
                            mouse.y - dragState.ghostH / 2)
                        dragState.ghostX = pt.x
                        dragState.ghostY = pt.y
                        dragState.hoverCardIndex = layout.cardIndexAt(
                            pt.x + dragState.ghostW / 2,
                            pt.y + dragState.ghostH / 2)
                    }
                }

                onReleased: {
                    if (dragState.active) {
                        exposeArea._finishDrop()
                    } else if (!dragStarted) {
                        thumb.activateWindow()
                    }
                }
            }
        }
    }

    Rectangle {
        id: dragGhost
        visible: dragState.active
        x: dragState.ghostX
        y: dragState.ghostY
        width:  dragState.ghostW
        height: dragState.ghostH
        radius: 10
        color:  Colors.withAlpha(Colors.primary, 0.18)
        border.width: 2
        border.color: Colors.primary
        z: 9999

        StyledText {
            anchors.centerIn: parent
            width: parent.width - 16
            text: dragState.ghostLabel
            font.pixelSize: 13
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }

        layer.enabled: dragState.active
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor:   Colors.primary
            shadowOpacity: 0.55
            shadowBlur:    0.8
        }

        Behavior on x { SmoothedAnimation { velocity: 800 } }
        Behavior on y { SmoothedAnimation { velocity: 800 } }
    }
}

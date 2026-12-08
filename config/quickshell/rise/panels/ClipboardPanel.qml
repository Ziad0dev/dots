pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "clipboard"

// cliphist browser with emoji and kaomoji pickers.
PanelWindow {
    id: win
    required property Theme root

    visible: root.isPanelOpen("clipboard")
    screen: root.activePopupScreen
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-clipboard"
    WlrLayershell.keyboardFocus: root.isPanelOpen("clipboard") ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }

    property int sel: 0

    readonly property color island: Qt.rgba(
        root.paper.r + (root.ink.r - root.paper.r) * 0.07,
        root.paper.g + (root.ink.g - root.paper.g) * 0.07,
        root.paper.b + (root.ink.b - root.paper.b) * 0.07, 1.0)

    function setTab(t: int): void {
        dataStore.tab = (t + 3) % 3
        sel = 0
    }

    function close(): void {
        root.closePanel("clipboard")
        dataStore.confirmWipe = false
    }

    function move(d: int): void {
        const n = dataStore.shownModel.count
        if (n === 0)
            return
        sel = (sel + d + n) % n
    }

    function clampSel(): void {
        sel = Math.min(sel, Math.max(0, dataStore.shownModel.count - 1))
    }

    ClipboardData {
        id: dataStore
        root: win.root
        query: header.query
        onCloseRequested: win.close()
        onListReloaded: win.sel = 0
        Connections {
            target: dataStore.shownModel
            function onCountChanged() { win.clampSel() }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: win.close()
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(720, win.width - 80)
        height: Math.min(560, win.height - 120)
        radius: 12
        color: win.root.cardFill
        border.width: 1
        border.color: win.root.sep

        MouseArea { anchors.fill: parent }

        ClipboardHeader {
            id: header
            anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
            root: win.root
            island: win.island
            tab: dataStore.tab
            loading: dataStore.loading
            confirmWipe: dataStore.confirmWipe
            historyCount: dataStore.totalHistoryCount
            emojiCount: dataStore.totalEmojiCount
            kaomojiCount: dataStore.totalKaomojiCount
            gridColumns: views.gridColumns
            onTabSelected: (nextTab) => win.setTab(nextTab)
            onWipeClicked: dataStore.wipe()
            onCloseRequested: win.close()
            onMoveRequested: (delta) => win.move(delta)
            onActivateRequested: {
                if (dataStore.tab === 0)
                    dataStore.copyHistoryAt(win.sel)
                else
                    dataStore.copyTextAt(win.sel)
            }
            onDeleteRequested: dataStore.removeHistoryAt(win.sel)
        }

        ClipboardViews {
            id: views
            anchors {
                top: header.bottom; topMargin: 8
                left: parent.left; right: parent.right; bottom: hint.top
                leftMargin: 8; rightMargin: 8; bottomMargin: 6
            }
            root: win.root
            island: win.island
            tab: dataStore.tab
            sel: win.sel
            thumbTick: dataStore.thumbTick
            thumbDir: dataStore.thumbDir
            loading: dataStore.loading
            historyCount: dataStore.totalHistoryCount
            emojiCount: dataStore.totalEmojiCount
            kaomojiCount: dataStore.totalKaomojiCount
            shownModel: dataStore.shownModel
            onHovered: (idx) => { win.sel = idx }
            onCopyHistory: (idx) => dataStore.copyHistoryAt(idx)
            onRemoveHistory: (idx) => dataStore.removeHistoryAt(idx)
            onCopyText: (idx) => dataStore.copyTextAt(idx)
        }

        UiText {
            id: hint
            anchors { bottom: parent.bottom; bottomMargin: 10; horizontalCenter: parent.horizontalCenter }
            text: dataStore.tab === 0
                ? "enter copy · del / middle-click remove · tab emoji · esc close"
                : "enter / click copy · arrows move · tab " + (dataStore.tab === 1 ? "kaomoji" : "clipboard") + " · esc close"
            color: Qt.rgba(win.root.ink.r, win.root.ink.g, win.root.ink.b, 0.35)
            font.family: win.root.mono
            font.pixelSize: 10
        }
    }

    onVisibleChanged: {
        if (visible) {
            header.resetFocus()
            sel = 0
            dataStore.tab = 0
            dataStore.reload()
        }
    }
}

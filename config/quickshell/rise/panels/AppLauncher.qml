pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "launcher"

// Spotlight-style glass launcher: apps, live calculations, URLs, `>` shell
// actions, or the `dots-menu` tree when opened in menu mode.
PanelWindow {
    id: win
    required property Theme root

    visible: root.isPanelOpen("launcher")
    screen: root.activePopupScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-launcher"
    WlrLayershell.keyboardFocus: root.isPanelOpen("launcher")
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }

    property int sel: 0

    readonly property bool showResults: dataModel.menuMode || searchBar.query.trim() !== ""
    readonly property color glassFill: Qt.rgba(
        root.paper.r, root.paper.g, root.paper.b,
        root.liquidGlass ? 0.32 : root.glassMode ? 0.38 : 0.46)
    readonly property color glassBorder: Qt.rgba(
        root.ink.r, root.ink.g, root.ink.b,
        root.paperIsDark ? 0.18 : 0.16)

    readonly property int barH: 58
    readonly property int rowH: 50
    readonly property int maxListH: Math.min(350, Math.max(150, win.height - 260))
    readonly property int resultsH: !showResults ? 0
        : (dataModel.entriesModel.count === 0 ? 52 : Math.min(dataModel.entriesModel.count * rowH, maxListH) + 16)
    readonly property int targetH: barH + (showResults ? 1 + resultsH : 0)

    function close(): void {
        root.closePanel("launcher")
        sel = 0
        dataModel.resetForOpen(false)
    }

    function move(d: int): void {
        const n = dataModel.entriesModel.count
        if (n === 0)
            return
        sel = (sel + d + n) % n
    }

    LauncherModel {
        id: dataModel
        root: win.root
        query: searchBar.query
        onCloseRequested: win.close()
        onClearInputRequested: {
            searchBar.clearText()
            win.sel = 0
        }
        onEntriesRebuilt: win.sel = 0
    }

    MouseArea {
        anchors.fill: parent
        onClicked: win.close()
    }

    Rectangle {
        id: card
        x: Math.round((win.width - width) / 2)
        y: Math.round(Math.max(84, win.height * 0.24))
        width: Math.min(620, win.width - 80)
        height: win.targetH
        radius: win.showResults ? 20 : 22
        color: win.glassFill
        border.width: 1
        border.color: win.glassBorder
        clip: true

        Behavior on height { SpringAnimation { spring: 5.8; damping: 0.44; epsilon: 0.25 } }
        Behavior on radius { Anim { kind: "spatialFast" } }

        Rectangle {
            z: 10
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 22; rightMargin: 22; topMargin: 1 }
            height: 1
            color: Qt.rgba(1, 1, 1, win.root.paperIsDark ? 0.14 : 0.35)
        }

        MouseArea { anchors.fill: parent }

        LauncherSearchBar {
            id: searchBar
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: win.barH
            root: win.root
            showResults: win.showResults
            actionMode: dataModel.actionMode
            menuMode: dataModel.menuMode
            menuDepth: dataModel.menuPath.length
            menuTitle: dataModel.menuTitle
            calcResult: dataModel.calcResult
            onCloseRequested: win.close()
            onBackRequested: if (dataModel.menuBack()) win.sel = 0
            onMoveRequested: (delta) => win.move(delta)
            onLaunchRequested: dataModel.launchAt(win.sel)
        }

        Rectangle {
            id: divider
            visible: win.showResults
            anchors { top: searchBar.bottom; left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16 }
            height: 1
            color: win.root.sep
        }

        LauncherList {
            anchors {
                top: divider.bottom; topMargin: 8
                left: parent.left; right: parent.right; bottom: parent.bottom
                leftMargin: 10; rightMargin: 10; bottomMargin: 8
            }
            root: win.root
            entriesModel: dataModel.entriesModel
            sel: win.sel
            rowH: win.rowH
            showResults: win.showResults
            onHovered: (idx) => { win.sel = idx }
            onActivated: (idx) => { win.sel = idx; dataModel.launchAt(idx) }
        }
    }

    function initOpen(): void {
        const wantMenu = root.appLauncherMenu
        root.appLauncherMenu = false
        searchBar.resetFocus()
        dataModel.resetForOpen(wantMenu)
        sel = 0
    }

    Component.onCompleted: if (visible) initOpen()
    onVisibleChanged: if (visible) initOpen()
}

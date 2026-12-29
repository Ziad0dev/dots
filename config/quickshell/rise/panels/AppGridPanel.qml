pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "appgrid"
import "appgrid/AppGridModel.js" as Model

// Sleek floating glass application grid drawer (no fullscreen scrim):
// browse all installed apps by category or live filter, matching `rise`'s
// AppLauncher & ClipboardPanel glass language. Opened via `apps toggle`.
PanelWindow {
    id: win
    required property Theme root

    visible: reveal > 0.001
    screen: root.activePopupScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    color: "transparent"

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-appgrid"
    WlrLayershell.keyboardFocus: root.isPanelOpen("appGrid")
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property real reveal: root.isPanelOpen("appGrid") ? 1 : 0
    Behavior on reveal {
        Anim { kind: win.root.isPanelOpen("appGrid") ? "spatialFast" : "exit" }
    }

    property string query: ""
    property string category: "All"
    property int sel: 0

    readonly property color glassFill: Qt.rgba(
        root.paper.r, root.paper.g, root.paper.b,
        root.liquidGlass ? 0.34 : root.glassMode ? 0.42 : 0.78)
    readonly property color glassBorder: Qt.rgba(
        root.ink.r, root.ink.g, root.ink.b,
        root.paperIsDark ? 0.18 : 0.16)

    readonly property int cardW: Math.min(760, Math.max(460, win.width - 120))
    readonly property int cardH: Math.min(560, Math.max(380, win.height - 140))
    readonly property int gridInnerW: cardW - 24
    readonly property int columns: Math.max(4, Math.floor(gridInnerW / 120))
    readonly property real cellW: Math.floor(gridInnerW / columns)
    readonly property int cellH: 108

    ListModel { id: appsModel }
    ListModel { id: catsModel }

    property list<QtObject> _allEntries: []
    property list<QtObject> _shownEntries: []

    function refreshAll(): void {
        const vals = DesktopEntries.applications ? DesktopEntries.applications.values : []
        _allEntries = Model.sortedEntries(vals)
        catsModel.clear()
        const cats = Model.availableCategories(_allEntries)
        for (let i = 0; i < cats.length; i++)
            catsModel.append(cats[i])
        rebuildGrid()
    }

    function rebuildGrid(): void {
        const filtered = Model.filterEntries(_allEntries, category, query)
        _shownEntries = filtered
        appsModel.clear()
        for (let i = 0; i < filtered.length; i++) {
            const e = filtered[i]
            appsModel.append({
                appId: String(e.id || ""),
                appName: String(e.name || ""),
                appComment: String(e.comment || e.genericName || ""),
                appIcon: String(e.icon || "")
            })
        }
        sel = 0
    }

    function close(): void {
        root.closePanel("appGrid")
    }

    function cycleCategory(delta: int): void {
        const n = catsModel.count
        if (n <= 1) return
        let cur = 0
        for (let i = 0; i < n; i++) {
            if (catsModel.get(i).catId === category) { cur = i; break }
        }
        category = catsModel.get((cur + delta + n) % n).catId
        rebuildGrid()
    }

    function moveSelection(delta: int): void {
        const n = appsModel.count
        if (n === 0) return
        sel = Math.max(0, Math.min(n - 1, sel + delta))
    }

    function launchAt(idx: int): void {
        if (idx < 0 || idx >= _shownEntries.length) return
        const entry = _shownEntries[idx]
        if (!entry) return
        const cmd = entry.command
        if (entry.runInTerminal || !cmd || cmd.length === 0 || /(^|\/)flatpak$/.test(cmd[0])) {
            entry.execute()
        } else {
            const unit = "app-dots-" + String(entry.id).replace(/[^A-Za-z0-9:_.-]/g, "_") + "-" + Date.now().toString(36)
            const dir = entry.workingDirectory
            const full = ["systemd-run", "--user", "--scope", "--quiet", "--collect", "--slice=app.slice", "--unit=" + unit, "--"]
                .concat(dir ? ["env", "-C", dir, "--"] : []).concat(cmd)
            Quickshell.execDetached(full)
        }
        close()
    }

    function handleKey(key: int, mods: int): void {
        if (key === Qt.Key_Escape) {
            if (header.hasQuery()) header.clearSearch()
            else close()
            return
        }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) { launchAt(sel); return }
        if (key === Qt.Key_Tab) { cycleCategory(1); return }
        if (key === Qt.Key_Backtab) { cycleCategory(-1); return }
        handleNavKey(key)
    }

    function handleNavKey(key: int): void {
        const cols = win.columns
        if (key === Qt.Key_Right) moveSelection(1)
        else if (key === Qt.Key_Left) moveSelection(-1)
        else if (key === Qt.Key_Down) moveSelection(cols)
        else if (key === Qt.Key_Up) moveSelection(-cols)
        else if (key === Qt.Key_PageDown) moveSelection(cols * 3)
        else if (key === Qt.Key_PageUp) moveSelection(-cols * 3)
    }

    function initOpen(): void {
        category = "All"
        query = ""
        header.clearSearch()
        refreshAll()
    }

    Component.onCompleted: if (root.isPanelOpen("appGrid")) initOpen()
    Connections {
        target: win.root
        function onActivePanelChanged(): void {
            if (win.root.isPanelOpen("appGrid")) win.initOpen()
        }
    }

    // Transparent click-away catcher (no dark scrim — floats directly over desktop)
    MouseArea {
        anchors.fill: parent
        onClicked: win.close()
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: win.cardW
        height: win.cardH
        radius: 20
        color: win.glassFill
        border.width: 1
        border.color: win.glassBorder
        clip: true
        opacity: win.reveal
        scale: 0.96 + 0.04 * win.reveal

        // Subtle top glass specular highlight (matches AppLauncher.qml)
        Rectangle {
            z: 10
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 22; rightMargin: 22; topMargin: 1 }
            height: 1
            color: Qt.rgba(1, 1, 1, win.root.paperIsDark ? 0.14 : 0.35)
        }

        MouseArea { anchors.fill: parent }

        AppGridHeader {
            id: header
            anchors { top: parent.top; left: parent.left; right: parent.right }
            root: win.root
            catsModel: catsModel
            category: win.category
            appCount: appsModel.count
            panelOpen: win.root.isPanelOpen("appGrid")
            onQueryEdited: (text) => { win.query = text; win.rebuildGrid() }
            onCategoryPicked: (catId) => { win.category = catId; win.rebuildGrid() }
            onKeyPressed: (key, mods) => win.handleKey(key, mods)
        }

        Rectangle {
            id: headerSep
            anchors { top: header.bottom; left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16 }
            height: 1
            color: win.root.sep
        }

        GridView {
            id: grid
            anchors {
                top: headerSep.bottom
                topMargin: 8
                bottom: footerSep.top
                bottomMargin: 8
                left: parent.left
                right: parent.right
                leftMargin: 12
                rightMargin: 12
            }
            cellWidth: win.cellW
            cellHeight: win.cellH
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: appsModel
            currentIndex: win.sel
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, GridView.Contain)

            delegate: AppGridTile {
                width: grid.cellWidth
                height: grid.cellHeight
                root: win.root
                selected: index === win.sel
                onHovered: (idx) => { win.sel = idx }
                onActivated: (idx) => { win.sel = idx; win.launchAt(idx) }
            }
        }

        Column {
            anchors.centerIn: grid
            visible: appsModel.count === 0
            spacing: 6

            IconText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "search_off"
                font.pixelSize: 28
                color: win.root.sumi
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: "No matching applications"
                font.family: win.root.mono
                font.pixelSize: 12
                color: win.root.sumiHi
            }
        }

        Rectangle {
            id: footerSep
            anchors { bottom: footerBar.top; left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16 }
            height: 1
            color: win.root.sep
        }

        Item {
            id: footerBar
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 18; rightMargin: 18 }
            height: 36

            Text {
                anchors { left: parent.left; right: hintText.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
                textFormat: Text.PlainText
                text: appsModel.count > 0 && win.sel >= 0 && win.sel < appsModel.count
                    ? (appsModel.get(win.sel).appComment || appsModel.get(win.sel).appName)
                    : ""
                color: win.root.sumiHi
                font.family: win.root.mono
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            Text {
                id: hintText
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                textFormat: Text.PlainText
                text: "↑↓←→  ·  Tab  ·  ↵  ·  Esc"
                color: win.root.sumi
                font.family: win.root.mono
                font.pixelSize: 10
            }
        }
    }
}

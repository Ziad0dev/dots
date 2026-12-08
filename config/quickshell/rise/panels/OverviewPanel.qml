pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.ext.colors
import "../modules"
import "overview"

// Every workspace as a miniature of its screen, after lucid's workspaces
// overview (github.com/Sn3akyy1/lucid, MIT): a tonal card with the wallpaper,
// each window a live picture of itself where it really sits, its app's icon
// on it. Click a window to go to it, middle-click to close it, click the
// card's empty space for the workspace. Keys: arrows / hjkl move, 1-9 jump,
// Enter goes, Escape leaves.
PanelWindow {
    id: win
    required property QtObject root

    visible: reveal > 0.001
    screen: root.activePopupScreen
    color: "transparent"

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-overview"
    WlrLayershell.keyboardFocus: root.isPanelOpen("overview")
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property real reveal: root.isPanelOpen("overview") ? 1 : 0
    Behavior on reveal {
        Anim { kind: win.root.isPanelOpen("overview") ? "spatial" : "exit" }
    }

    property int sel: 0

    // drag-and-drop state for moving windows across workspace cards
    property QtObject dragWin: null
    property string dragAddr: ""
    property int dragFromWs: -1
    property int dragTargetWs: -1
    property real dragX: 0
    property real dragY: 0
    property real dragW: 120
    property real dragH: 80
    property string dragIcon: ""

    Timer {
        id: refreshAfterDrop
        interval: 120
        onTriggered: {
            Hyprland.refreshMonitors()
            Hyprland.refreshToplevels()
        }
    }

    function workspaceAt(gx: real, gy: real): int {
        for (let i = 0; i < cellRepeater.count; i++) {
            const item = cellRepeater.itemAt(i)
            if (!item) continue
            const p = item.mapToItem(rootLayer, 0, 0)
            if (gx >= p.x && gx <= p.x + win.cardW && gy >= p.y && gy <= p.y + win.cardH)
                return item.wsId
        }
        return -1
    }

    function clearDrag(): void {
        dragWin = null
        dragAddr = ""
        dragFromWs = -1
        dragTargetWs = -1
        dragIcon = ""
    }

    function finishDrop(): void {
        if (dragTargetWs > 0 && dragTargetWs !== dragFromWs && dragAddr !== "") {
            root.moveWindowToWorkspace(dragAddr, dragTargetWs, false)
            refreshAfterDrop.restart()
        }
        clearDrag()
    }

    readonly property list<QtObject> workspaces: {
        const out = []
        const vals = Hyprland.workspaces ? Hyprland.workspaces.values : []
        for (let i = 0; i < vals.length; i++) {
            const w = vals[i]
            if (w && w.id >= 0) out.push(w)
        }
        out.sort(function (a, b) { return a.id - b.id })
        return out
    }

    readonly property real aspect: screen ? screen.height / Math.max(1, screen.width) : 9 / 16
    readonly property int columns: workspaces.length <= 2 ? Math.max(1, workspaces.length) : workspaces.length <= 6 ? 3 : 4
    readonly property int rows: Math.max(1, Math.ceil(workspaces.length / columns))
    readonly property real maxWByWidth: (width - 100) / columns - 22
    readonly property real maxWByHeight: ((height - 120) / rows - 48) / Math.max(0.2, aspect)
    readonly property real cardW: Math.max(280, Math.min(760, maxWByWidth, maxWByHeight))
    readonly property real cardH: cardW * aspect

    onVisibleChanged: {
        if (visible) {
            let idx = 0
            for (let i = 0; i < workspaces.length; i++) {
                if (Hyprland.focusedWorkspace && workspaces[i].id === Hyprland.focusedWorkspace.id) {
                    idx = i
                    break
                }
            }
            sel = idx
            Hyprland.refreshMonitors()
            Hyprland.refreshToplevels()
        } else {
            clearDrag()
        }
    }

    function activate(i: int): void {
        if (i < 0 || i >= workspaces.length) return
        root.gotoWorkspace(workspaces[i].id)
        root.closePanel("overview")
    }

    Item {
        id: rootLayer
        anchors.fill: parent
    }

    Rectangle {
        anchors.fill: parent
        color: Colors.withAlpha(Colors.background, 0.55 * win.reveal)
        MouseArea { anchors.fill: parent; onClicked: win.root.closePanel("overview") }
    }

    Item {
        anchors.centerIn: parent
        width: grid.width
        height: grid.height
        opacity: win.reveal
        scale: 0.94 + 0.06 * win.reveal
        focus: win.root.isPanelOpen("overview")

        Keys.onPressed: function (event) {
            if (event.key === Qt.Key_Escape) {
                win.root.closePanel("overview"); event.accepted = true
            } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                win.sel = Math.min(win.sel + 1, win.workspaces.length - 1); event.accepted = true
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                win.sel = Math.max(win.sel - 1, 0); event.accepted = true
            } else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                win.sel = Math.min(win.sel + win.columns, win.workspaces.length - 1); event.accepted = true
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                win.sel = Math.max(win.sel - win.columns, 0); event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                win.activate(win.sel); event.accepted = true
            } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                const want = event.key - Qt.Key_0
                for (let i = 0; i < win.workspaces.length; i++)
                    if (win.workspaces[i].id === want) { win.activate(i); break }
                event.accepted = true
            }
        }

        Grid {
            id: grid
            columns: win.columns
            spacing: 18

            Repeater {
                id: cellRepeater
                model: win.workspaces

                WorkspaceCard {
                    required property QtObject modelData
                    win: win
                    root: win.root
                    rootLayer: rootLayer
                    workspace: modelData
                }
            }
        }
    }

    DragGhost { win: win }
}

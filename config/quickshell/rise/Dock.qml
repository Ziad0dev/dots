pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "modules"
import "dock"

// The app dock on the left edge, integrated with the frame via FrameCard.
// Settings → Bar → Dock (`dockMode`): "autohide", "floating", "always", "off".
PanelWindow {
    id: dock
    required property QtObject root

    readonly property string mode: root.dockMode
    readonly property bool framed: root.frameOn
    readonly property int edge: framed ? root.frameThickness : 0
    readonly property int pad: 9
    readonly property int gap: 6
    readonly property bool barOnTop: root.barPosition !== "bottom"
    readonly property int topReserve: (barOnTop ? 35 : edge) + 8
    readonly property int bottomReserve: (barOnTop ? edge : 35) + 160 + 8
    readonly property real room: Math.max(0, dock.height - topReserve - bottomReserve)
    readonly property int iconSize: {
        const n = 1 + ctrl.apps.length
        const fixed = 2 * pad + (n - 1) * gap + (ctrl.apps.length > 0 ? 1 + gap : 0)
        const fit = Math.floor((room - fixed - 56) / n)
        return Math.max(24, Math.min(38, fit))
    }
    readonly property int maxIcon: Math.round(iconSize * 1.47)

    // ── when it shows ──
    readonly property QtObject monitor: Hyprland.monitorFor(dock.screen)
    readonly property QtObject workspace: monitor ? monitor.activeWorkspace : null
    readonly property bool fullscreen: !!workspace && workspace.hasFullscreen
    readonly property bool onFloating: !!workspace && root.wsLayoutOf(workspace.id) === "floating"
    property bool edgeHovered: false
    property bool dockHovered: false
    property bool menuOpen: false
    property variant previewApp: null
    property real previewAnchorY: 0
    property bool previewHovered: false
    property bool previewBridgeHovered: false

    readonly property bool active: mode === "autohide" || mode === "always" || (mode === "floating" && onFloating)
    onActiveChanged: if (!active) {
        menuOpen = false; previewApp = null; previewHovered = false; previewBridgeHovered = false; dockHovered = false; edgeHovered = false
    }
    readonly property bool wanted: mode === "always" || (mode === "floating" && onFloating)
        || (mode === "autohide" && (edgeHovered || dockHovered || hideDelay.running || menuOpen || previewHovered || previewBridgeHovered))
    readonly property bool shown: active && !fullscreen && (wanted || dockHovered || menuOpen || previewHovered || previewBridgeHovered)

    Timer { id: hideDelay; interval: 600 }
    Timer {
        id: previewHideTimer
        interval: 650
        onTriggered: if (!dock.previewHovered && !dock.previewBridgeHovered) dock.previewApp = null
    }
    function showPreview(app, item) {
        if (!app || dock.menuOpen || ctrl.windowsOf(app).length === 0) return
        previewHideTimer.stop()
        dock.previewApp = app
        dock.previewAnchorY = item.mapToItem(null, 0, item.height / 2).y
    }
    function scheduleHidePreview() { previewHideTimer.restart() }

    DockApps {
        id: ctrl
        root: dock.root
        workspace: dock.workspace
        onFloating: dock.onFloating
    }

    property real reveal: shown ? 1 : 0
    Behavior on reveal { Anim { kind: "spatial" } }

    visible: mode !== "off" && !fullscreen
    color: "transparent"
    anchors { left: true; top: true; bottom: true }
    implicitWidth: edge + baseWidth + (maxIcon - iconSize) + 290
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-dock"
    mask: Region {
        Region { item: dock.active && !dock.fullscreen && dock.mode === "autohide" ? edgeStrip : null }
        Region { item: dock.shown ? shelf : null }
        Region { item: dock.shown && menu.visible ? menu : null }
        Region { item: dock.shown && previewCard.visible ? previewBridge : null }
        Region { item: dock.shown && previewCard.visible ? previewCard : null }
    }

    Item {
        id: edgeStrip
        x: 0
        width: Math.max(2, dock.edge)
        y: Math.max(dock.topReserve, shelf.y - 40)
        height: Math.min(dock.height - dock.bottomReserve, shelf.y + shelf.height + 40) - y
        HoverHandler {
            onHoveredChanged: {
                dock.edgeHovered = hovered
                if (!hovered) hideDelay.restart()
            }
        }
    }

    // ── geometry: unmagnified slots ──
    readonly property int slotCount: 1 + ctrl.apps.length
    readonly property real dividerSpan: gap + 1 + gap
    readonly property real baseWidth: iconSize + 2 * pad
    readonly property real baseHeight: slotCount * iconSize + Math.max(0, slotCount - 1) * gap
        + (ctrl.apps.length > 0 ? dividerSpan - gap : 0) + 2 * pad
    readonly property real shelfY: topReserve + Math.max(0, Math.round((room - baseHeight) / 2))
    function slotCentre(slot) {
        const top = shelfY + pad
        if (slot === 0) return top + iconSize / 2
        return top + iconSize + dividerSpan + (slot - 1) * (iconSize + gap) + iconSize / 2
    }
    readonly property real my: shelfHover.hovered ? shelfHover.point.scenePosition.y : -1
    function growAt(cy) {
        if (my < 0) return 0
        const g = Math.max(0, 1 - Math.abs(my - cy) / 130)
        return (maxIcon - iconSize) * g * g
    }
    readonly property real swell: {
        if (my < 0) return 0
        let best = 0
        for (let s = 0; s < slotCount; s++) best = Math.max(best, growAt(slotCentre(s)))
        return best
    }

    // ── the shelf ──
    Rectangle {
        id: shelf
        x: dock.edge
        y: dock.shelfY - Math.round((height - dock.baseHeight) / 2)
        width: dock.baseWidth + dock.swell
        height: column.implicitHeight + 2 * dock.pad
        radius: 22
        Behavior on width { Anim { kind: "spatialFast" } }
        color: dock.framed ? "transparent"
            : Qt.rgba(dock.root.paper.r, dock.root.paper.g, dock.root.paper.b, dock.root.glassMode ? 0.22 : 0.34)
        border.width: dock.framed ? 0 : 1
        border.color: Qt.rgba(1, 1, 1, 0.16)
        visible: dock.reveal > 0.01
        transform: Translate { x: dock.framed ? 0 : -(1 - dock.reveal) * (dock.baseWidth + 12) }

        HoverHandler {
            id: shelfHover
            onHoveredChanged: {
                dock.dockHovered = hovered
                if (!hovered) hideDelay.restart()
            }
        }

        Rectangle {
            visible: !dock.framed
            anchors.fill: parent; anchors.margins: 1
            radius: parent.radius - 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.12) }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.02) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
            }
        }

        Column {
            id: column
            x: dock.pad; y: dock.pad
            spacing: dock.gap
            opacity: Math.min(1, dock.reveal * 1.6)
            transform: Translate { x: -(1 - dock.reveal) * 14 }

            DockIcon {
                dock: dock
                slot: 0
                glyph: "apps"
                label: "Apps"
                onPicked: Quickshell.execDetached(["qs", "-c", "rise", "ipc", "call", "launcher", "toggle"])
            }
            Item {
                width: dock.iconSize; height: 1
                visible: ctrl.apps.length > 0
                Rectangle {
                    anchors.centerIn: parent
                    width: dock.iconSize * 0.6; height: 1
                    color: Qt.rgba(dock.root.ink.r, dock.root.ink.g, dock.root.ink.b, 0.16)
                }
            }
            Repeater {
                model: ctrl.apps
                delegate: DockIcon {
                    required property variant modelData
                    required property int index
                    readonly property variant wins: ctrl.windowsOf(modelData)
                    dock: dock
                    slot: index + 1
                    app: modelData
                    iconName: modelData.entry ? modelData.entry.icon : (modelData.appId || "")
                    label: modelData.entry ? modelData.entry.name : (modelData.appId || "")
                    windows: wins.length
                    focused: wins.some(function (t) { return t.activated })
                    faded: modelData.pinned && wins.length === 0
                    bouncing: ctrl.bouncing[modelData.id] !== undefined
                    onPicked: ctrl.activate(modelData)
                    onMiddle: ctrl.launch(modelData)
                    onMenu: function (item) { menu.openFor(modelData, item) }
                }
            }
        }
    }

    PanelWindow {
        screen: dock.screen
        visible: dock.visible && dock.mode === "always"
        anchors { left: true; top: true; bottom: true }
        implicitWidth: 1
        color: "transparent"
        mask: Region {}
        exclusiveZone: Math.round(dock.baseWidth + dock.maxIcon - dock.iconSize)
        WlrLayershell.namespace: "dots-dock-space"
    }

    FrameCard {
        root: dock.root
        card: shelf
        reveal: dock.framed ? dock.reveal : 0
        edge: "left"
        screenName: dock.screen ? dock.screen.name : ""
    }

    DockMenu {
        id: menu
        dock: dock
        ctrl: ctrl
        shelf: shelf
        shelfHovered: shelfHover.hovered
        onClosed: hideDelay.restart()
    }

    // Bridges the gap between the dock shelf and the preview card so moving
    // the pointer from an icon onto the preview never drops hover or collapses
    // the card mid-travel.
    Item {
        id: previewBridge
        visible: dock.shown && previewCard.visible
        x: shelf.x + shelf.width
        y: Math.min(shelf.y, previewCard.y)
        width: Math.max(0, previewCard.x - x)
        height: Math.max(shelf.y + shelf.height, previewCard.y + previewCard.height) - y
        HoverHandler {
            onHoveredChanged: {
                dock.previewBridgeHovered = hovered
                if (hovered) {
                    previewHideTimer.stop()
                    hideDelay.stop()
                } else {
                    dock.scheduleHidePreview()
                    hideDelay.restart()
                }
            }
        }
    }

    DockPreviewCard {
        id: previewCard
        dock: dock
        ctrl: ctrl
        shelf: shelf
        onHoverEntered: previewHideTimer.stop()
        onHoverExited: { dock.scheduleHidePreview(); hideDelay.restart() }
    }
}

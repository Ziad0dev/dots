pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ext.services as Services

// Depth wallpapers (services/Depth.qml): the wallpaper's subject drawn again
// over the desktop clock and visualiser so they sit behind it.
Scope {
    id: layer
    required property QtObject theme

    signal remapAll()
    function remapSoon(): void { remapTimer.restart() }
    Timer { id: remapTimer; interval: 150; onTriggered: layer.remapAll() }
    Connections {
        target: layer.theme
        function onStyleDeskClockChanged(): void { layer.remapSoon() }
        function onStyleDeskVisualiserChanged(): void { layer.remapSoon() }
    }
    Timer { interval: 2500; running: true; onTriggered: layer.remapAll() }

    Variants {
        model: Services.WallpaperEngine.external ? [] : Quickshell.screens

        PanelWindow {
            id: win
            required property ShellScreen modelData

            readonly property HyprlandWorkspace workspace: Hyprland.monitorFor(modelData)?.activeWorkspace ?? null
            readonly property string wall: Services.WallpaperEngine.wallFor(workspace?.name ?? "")
            readonly property string cut: Services.Depth.cutFor(wall)
            readonly property bool covered: !!workspace && workspace.hasFullscreen
            property bool remapping: false
            property bool settled: false

            onWallChanged: { settled = false; settle.restart(); Services.Depth.request(wall) }
            Component.onCompleted: { settle.restart(); Services.Depth.request(wall) }
            Connections {
                target: Services.Depth
                function onEnabledChanged(): void { Services.Depth.request(win.wall) }
            }
            Connections {
                target: layer
                function onRemapAll(): void { win.remap() }
            }
            Timer { id: settle; interval: 1300; onTriggered: win.settled = true }

            function remap(): void {
                if (!visible) return
                remapping = true
                remapBack.restart()
            }
            Timer { id: remapBack; interval: 50; onTriggered: win.remapping = false }

            screen: modelData
            visible: Services.Depth.enabled && cut !== "" && !covered && !remapping
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "quickshell:depth"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            mask: Region {}

            Image {
                anchors.fill: parent
                source: win.cut ? "file://" + win.cut : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(Math.max(1, win.width), Math.max(1, win.height))
                asynchronous: true
                cache: false
                smooth: true
                opacity: win.settled && status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
            }
        }
    }
}

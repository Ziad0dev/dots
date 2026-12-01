pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.ext.services as Services

// Depth wallpapers (services/Depth.qml): the wallpaper's subject drawn again
// over the desktop clock, visualiser and widgets, so they sit behind it.
//
// Those are all on the Bottom layer, and Hyprland stacks a layer's surfaces
// by when they were mapped, newest on top. So this window is on the Bottom
// layer too and maps itself again (remap()) after any of them shows up:
// still under every window, now over the widgets. It takes no input.
Scope {
    id: layer
    required property var theme

    // a widget surface came up: get back on top of it. Through a short delay,
    // so the widgets' own windows have mapped first.
    signal remapAll()
    function remapSoon() { remapTimer.restart(); }
    Timer { id: remapTimer; interval: 150; onTriggered: layer.remapAll() }
    Connections {
        target: layer.theme
        function onStyleDeskClockChanged() { layer.remapSoon(); }
        function onStyleDeskVisualiserChanged() { layer.remapSoon(); }
    }
    Connections {
        target: Services.DesktopWidgets
        function onScreenChanged() { layer.remapSoon(); }
        function onEnabledToggled() { layer.remapSoon(); }
    }
    // the widgets unmap while windows cover the desktop (WidgetWindow) and
    // map again, on top, when it clears
    readonly property bool widgetsCovered: Services.Hyprland.covered(Services.DesktopWidgets.screen)
    onWidgetsCoveredChanged: if (!widgetsCovered) remapSoon()
    // the widgets map in the shell's first second or two
    Timer { interval: 2500; running: true; onTriggered: layer.remapAll() }

    Variants {
        model: Services.WallpaperEngine.external ? [] : Quickshell.screens

        PanelWindow {
            id: win
            required property ShellScreen modelData

            readonly property HyprlandWorkspace workspace: Hyprland.monitorFor(modelData)?.activeWorkspace ?? null
            // what the wallpaper layer draws on this screen
            readonly property string wall: Services.WallpaperEngine.wallFor(workspace?.name ?? "")
            readonly property string cut: Services.Depth.cutFor(wall)
            // nothing to stand in front of with a fullscreen window up
            readonly property bool covered: !!workspace && workspace.hasFullscreen
            property bool remapping: false
            // held back while the wallpaper's own transition runs
            property bool settled: false

            onWallChanged: { settled = false; settle.restart(); Services.Depth.request(wall); }
            Component.onCompleted: { settle.restart(); Services.Depth.request(wall); }
            Connections {
                target: Services.Depth
                function onEnabledChanged() { Services.Depth.request(win.wall); }
            }
            Connections {
                target: layer
                function onRemapAll() { win.remap(); }
            }
            Timer { id: settle; interval: 1300; onTriggered: win.settled = true }

            function remap() {
                if (!visible)
                    return;
                remapping = true;
                remapBack.restart();
            }
            // long enough for the unmap to be committed before mapping again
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
                // cropped exactly as the wallpaper is (WallpaperLayer's still)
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

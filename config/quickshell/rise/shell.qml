//@ pragma UseQApplication
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Wayland
import QtQuick
import "core"
import "panels"
import qs.ext.colors
import qs.ext.services as Services
import qs.ext.Core as ExtCore
import qs.ext.components as ExtComponents
import qs.ext.modules.avatar as ExtModulesAvatar
import qs.ext.modules.cava as ExtModulesCava
import qs.ext.modules.depth as ExtModulesDepth
import qs.ext.modules.expose as ExtModulesExpose
import qs.ext.modules.switcher as ExtModulesSwitcher
import qs.ext.modules.timer as ExtModulesTimer
import qs.ext.modules.wallpaper as ExtModulesWallpaper
import qs.ext.settings as ExtSettings
import qs.ext.utils as ExtUtils

ShellRoot {
    id: root

    property bool visualizerOn: false

    Theme {
        id: theme
        notifService: notifService
        onPaperChanged: Colors.reload()
        onInkChanged: Colors.reload()
        onColor01Changed: Colors.reload()
        onPaletteBorderChanged: Colors.reload()
        onActivePanelChanged: root.syncPanelLoader()
        onPanelArgChanged: root.syncPanelArg()
    }

    NotificationService {
        id: notifService
        theme: theme
    }

    Component.onCompleted: {
        Services.Rise.theme = theme
        ensureActivePopupScreen()
    }

    readonly property list<ShellScreen> outputScreens: {
        const valid = []
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const c = Quickshell.screens[i]
            if (c.name !== "" && c.width > 0 && c.height > 0) valid.push(c)
        }
        return valid
    }

    readonly property list<ShellScreen> barScreens: {
        const valid = outputScreens
        if (theme.barMonitor === "all" || valid.length === 0) return valid
        for (let j = 0; j < valid.length; j++)
            if (valid[j].name === theme.barMonitor) return [valid[j]]
        return [valid[0]]
    }

    function activeScreenStillValid(): bool {
        if (!theme.activePopupScreen || !theme.activePopupScreenName) return false
        for (let i = 0; i < barScreens.length; i++) {
            if (barScreens[i] === theme.activePopupScreen
                && barScreens[i].name === theme.activePopupScreenName) return true
        }
        return false
    }

    function ensureActivePopupScreen(): void {
        if (barScreens.length === 0) {
            theme.closePopups()
            theme.activePopupScreen = null
            theme.activePopupScreenName = ""
            return
        }
        if (activeScreenStillValid()) return
        if (theme.anyPopupVisible) theme.closePopups()
        let target = barScreens[0]
        for (let i = 0; i < barScreens.length; i++) {
            if (barScreens[i].name === theme.activePopupScreenName) {
                target = barScreens[i]
                break
            }
        }
        theme.activatePopupScreen(target)
    }

    onBarScreensChanged: ensureActivePopupScreen()

    function panelUrl(tag: string): string {
        const urls = {
            calendar: "panels/CalendarPopup.qml",
            powerProfile: "panels/PowerProfilePanel.qml",
            memory: "panels/MemoryPanel.qml",
            cpu: "panels/CpuPanel.qml",
            gpu: "panels/GpuPanel.qml",
            thermals: "panels/ThermalsPanel.qml",
            storage: "panels/StoragePanel.qml",
            aiUsage: "panels/AiUsagePanel.qml",
            github: "panels/GithubPanel.qml",
            volume: "panels/VolumePanel.qml",
            language: "panels/LanguagePanel.qml",
            tray: "panels/TrayPanel.qml",
            notifications: "panels/NotificationPanel.qml",
            battery: "panels/BatteryPanel.qml",
            brightness: "panels/BrightnessPanel.qml",
            mpris: "panels/MprisPanel.qml",
            weather: "panels/WeatherPanel.qml",
            tailscale: "panels/TailscalePanel.qml",
            worldClock: "panels/WorldClockPanel.qml",
            layout: "panels/LayoutPanel.qml",
            reminder: "panels/ReminderPanel.qml",
            workspace: "panels/WorkspacePanel.qml",
            trayMenu: "panels/TrayMenu.qml",
            dashboard: "panels/DashboardPanel.qml",
            drawer: "panels/StyleDrawer.qml",
            utilities: "panels/UtilitiesPanel.qml",
            session: "panels/SessionMenu.qml",
            windowInfo: "panels/WindowInfoPanel.qml",
            aiDrawer: "panels/AiDrawerPanel.qml",
            lookPicker: "panels/LookPickerPanel.qml",
            processes: "panels/ProcessPanel.qml",
            gameBar: "panels/GameBar.qml",
            discover: "panels/DiscoverPanel.qml",
            overview: "panels/OverviewPanel.qml",
            control: "panels/ControlPanel.qml",
            launcher: "panels/AppLauncher.qml",
            appGrid: "panels/AppGridPanel.qml",
            clipboard: "panels/ClipboardPanel.qml",
            wallpaperPicker: "panels/WallpaperPicker.qml",
            network: "panels/NetworkPanel.qml",
            bluetooth: "panels/NetworkPanel.qml",
            settings: "panels/SettingsPanel.qml",
            notes: "panels/NotesPanel.qml",
            keybinds: "panels/KeybindsPanel.qml"
        }
        return urls[tag] || ""
    }

    function _buildProps(tag: string): var {
        const arg = theme.panelArg
        if (tag === "wallpaperPicker") return { root: theme, mode: arg || "wallpaper", open: true }
        if (tag === "network" || tag === "bluetooth") return { root: theme, initialTab: tag === "bluetooth" ? "bluetooth" : (arg || "wifi"), open: true }
        if (tag === "settings") return { root: theme, initialTab: arg || "general", open: true }
        if (tag === "notes") return { root: theme, initialTab: arg || "notes", open: true }
        if (tag === "keybinds") return { root: theme, open: true }
        return { root: theme }
    }

    property string loadedTag: ""

    function syncPanelLoader(): void {
        const tag = theme.activePanel
        const url = panelUrl(tag)
        if (url === "") {
            if (panelLoader.item && typeof panelLoader.item.close === "function")
                panelLoader.item.close()
            panelLinger.restart()
            return
        }
        panelLinger.stop()
        loadedTag = tag
        panelLoader.setSource(Qt.resolvedUrl(url), _buildProps(tag))
    }

    function syncPanelArg(): void {
        if (panelLoader.status !== Loader.Ready || !panelLoader.item) return
        if (loadedTag === "wallpaperPicker" && theme.panelArg !== "") panelLoader.item.mode = theme.panelArg
    }

    Timer {
        id: panelLinger
        interval: 700
        onTriggered: {
            if (theme.activePanel === "") {
                panelLoader.source = ""
                root.loadedTag = ""
            }
        }
    }

    // Single Loader for all modal/bar panels (guarantees mutually exclusive panels)
    Loader {
        id: panelLoader
        Connections {
            target: panelLoader.item
            ignoreUnknownSignals: true
            function onClosed(): void { theme.closePopups() }
        }
    }

    // Persistent desktop layers
    LazyLoader { active: true; source: Qt.resolvedUrl("ext/modules/wallpaper/WallpaperLayer.qml") }
    ExtModulesDepth.DepthLayer { theme: theme }
    LazyLoader { id: cavaWidget; active: true; source: Qt.resolvedUrl("ext/modules/cava/CavaWidget.qml") }
    LazyLoader { active: true; source: Qt.resolvedUrl("ext/modules/switcher/WindowSwitcher.qml") }
    LazyLoader { active: true; source: Qt.resolvedUrl("ext/modules/expose/Expose.qml") }
    LazyLoader { active: root.visualizerOn; source: Qt.resolvedUrl("ext/modules/cava/Visualizer.qml") }
    LazyLoader { active: root.visualizerOn; source: Qt.resolvedUrl("ext/modules/cava/VisualizerTop.qml") }

    // Per-screen bar & desktop chrome
    Variants {
        model: root.barScreens
        delegate: Component {
            BarSlot { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }
    Variants {
        model: theme.barStyle === "island" ? root.barScreens : []
        delegate: Component {
            IslandBar { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }
    Variants {
        model: theme.styleDynamicIsland && theme.styleAutoHide && theme.barStyle !== "island" ? root.barScreens : []
        delegate: Component {
            DynamicIsland { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }
    Variants {
        model: root.barScreens
        delegate: Component {
            DeskVisualiser { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }
    Variants {
        model: root.barScreens
        delegate: Component {
            Dock { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }
    Variants {
        model: root.barScreens
        delegate: Component {
            DeskClock { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }
    Variants {
        model: root.barScreens
        delegate: Component {
            FrameExclusions { required property ShellScreen modelData; root: theme; screen: modelData }
        }
    }

    // Ambient / non-modal overlays
    Screensaver { id: screensaver; root: theme; screens: root.outputScreens }
    TooltipOverlay { root: theme }
    OsdPanel { root: theme }
    NotificationPopups { root: theme }
    PolkitPanel { root: theme }
    AreaPicker { root: theme }

    // Ext overlays (timer & avatar picker)
    PanelWindow {
        id: extOverlay
        screen: theme.activePopupScreen
        visible: theme.activePanel === "timer" || theme.activePanel === "avatar"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dots-ext-panels"
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        Loader {
            id: timerLoader
            anchors.fill: parent
            active: theme.activePanel === "timer"
            source: Qt.resolvedUrl("ext/modules/timer/TimerPanel.qml")
            onLoaded: if (item) item.open()
            Connections {
                target: timerLoader.item
                ignoreUnknownSignals: true
                function onVisibleChanged(): void {
                    if (timerLoader.item && !timerLoader.item.visible && theme.activePanel === "timer")
                        theme.closePopups()
                }
            }
        }
        Loader {
            id: avatarLoader
            anchors.fill: parent
            active: theme.activePanel === "avatar"
            source: Qt.resolvedUrl("ext/modules/avatar/AvatarPicker.qml")
            onLoaded: if (item) item.open()
            Connections {
                target: avatarLoader.item
                ignoreUnknownSignals: true
                function onVisibleChanged(): void {
                    if (avatarLoader.item && !avatarLoader.item.visible && theme.activePanel === "avatar")
                        theme.closePopups()
                }
            }
        }
    }

    Connections {
        target: Services.Bluetooth
        function onRequestArrived(): void { theme.openPanel("bluetooth", "bluetooth") }
    }

    IpcRouter {
        shell: root
        theme: theme
        notifService: notifService
        screensaver: screensaver
        cavaWidget: cavaWidget
    }
}

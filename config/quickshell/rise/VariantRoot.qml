// V1 variant adapter: bind one bar to each real Wayland output, skip
// transient nameless/0x0 placeholder screens, and recreate a BarSlot when that
// output disappears and returns. If a screen remains valid but the layer window
// loses resources or closes, recreate only that window instead of reloading the
// complete Quickshell configuration.

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "panels"

Item {
    id: root

    function toggleOverview() { if (!theme.overviewVisible) theme.activateFocusedPopupScreen(); theme.overviewVisible = !theme.overviewVisible }

    function toggleClipboard() { if (!theme.clipboardVisible) theme.activateFocusedPopupScreen(); theme.clipboardVisible = !theme.clipboardVisible }

    function toggleNotifications() { if (!theme.notifVisible) theme.activateFocusedPopupScreen(); theme.notifVisible = !theme.notifVisible }

    function clearNotifications() { notifService.clearAll() }

    function toggleDashboard() { if (!theme.dashboardVisible) theme.activateFocusedPopupScreen(); theme.dashboardVisible = !theme.dashboardVisible }

    function toggleDrawer() { if (!theme.drawerVisible) theme.activateFocusedPopupScreen(); theme.drawerVisible = !theme.drawerVisible }

    function toggleSettings() { if (!theme.settingsVisible) theme.activateFocusedPopupScreen(); theme.settingsVisible = !theme.settingsVisible }
    function toggleWindowInfo() { if (!theme.windowInfoVisible) theme.activateFocusedPopupScreen(); theme.windowInfoVisible = !theme.windowInfoVisible }
    function toggleSession() { if (!theme.sessionVisible) theme.activateFocusedPopupScreen(); theme.sessionVisible = !theme.sessionVisible }

    function toggleUtilities() { if (!theme.utilitiesVisible) theme.activateFocusedPopupScreen(); theme.utilitiesVisible = !theme.utilitiesVisible }

    function toggleDiscover() { if (!theme.discoverVisible) theme.activateFocusedPopupScreen(); theme.discoverVisible = !theme.discoverVisible }

    function toggleAiDrawer() { if (!theme.aiDrawerVisible) theme.activateFocusedPopupScreen(); theme.aiDrawerVisible = !theme.aiDrawerVisible }

    function toggleProcesses() { if (!theme.processVisible) theme.activateFocusedPopupScreen(); theme.processVisible = !theme.processVisible }

    function setBarStyle(name) { return theme.setBarStyle(name) }
    function cycleBarStyle() { return theme.cycleBarStyle() }
    function barStyleName() { return theme.barStyle }

    function toggleGameBar() { if (!theme.gameBarVisible) theme.activateFocusedPopupScreen(); theme.gameBarVisible = !theme.gameBarVisible }

    function toggleDynamicIsland() { theme.styleDynamicIsland = !theme.styleDynamicIsland }

    function openLookPicker(kind) {
        if (theme.lookPickerVisible && theme.lookPickerKind === kind) {
            theme.lookPickerVisible = false
            return
        }
        theme.activateFocusedPopupScreen()
        theme.lookPickerKind = kind
        theme.lookPickerVisible = true
    }

    // the menu: the launcher in its menu mode; again (or Escape) closes it
    function openLauncherMenu() {
        if (theme.appLauncherVisible) { theme.appLauncherVisible = false; return }
        theme.activateFocusedPopupScreen()
        theme.appLauncherMenu = true
        theme.appLauncherVisible = true
    }
    function toggleAppLauncher() { if (!theme.appLauncherVisible) theme.activateFocusedPopupScreen(); theme.appLauncherVisible = !theme.appLauncherVisible }

    required property var variantHost
    readonly property string variantId: "v1"
    readonly property bool ready: lifecycleReady()

    width: 0
    height: 0

    Theme {
        id: theme
        variantHost: root.variantHost
        notifService: notifService
    }

    NotificationService {
        id: notifService
        theme: theme
    }

    function closePopups() { theme.closePopups() }
    function prepareDeactivate() {
        theme.barUnlocked = false
        theme.closePopups()
    }
    function deactivationReady() { return !theme.anyPopupVisible }
    function screensaverStart() { screensaver.start() }
    function screensaverStop() { screensaver.stop() }
    function screensaverPause() { screensaver.pause() }
    function screensaverActive() { return screensaver.active }
    function layoutLock() { theme.barUnlocked = false }
    function layoutUnlock() { theme.barUnlocked = true }
    function systemUpdateRefresh() { theme.dotsUpdateCheckTick++ }
    function runReactor(kind, arg) { theme.reactorTest(kind, arg) }
    function popoutCommand(action, name) { theme.popout.command(action, name) }
    function applyTheme(payload) { theme.ipcApplyTheme(payload) }
    function applyLauncher(payload) { theme.ipcApplyLauncher(payload) }
    function reloadTheme() { theme.ipcReloadTheme() }
    function openPicker(mode) { theme.ipcOpenPicker(mode) }

    // QtWayland creates a nameless 0x0 placeholder screen while no real output
    // exists; exclude it so no unusable layer surface is created. A new real
    // ShellScreen identity makes Variants destroy the old BarSlot and
    // instantiate a fresh one.
    // every real output, whatever the bar is set to (the screensaver covers all)
    readonly property var outputScreens: {
        var valid = []

        for (var i = 0; i < Quickshell.screens.length; i++) {
            var candidate = Quickshell.screens[i]
            if (candidate.name !== "" && candidate.width > 0 && candidate.height > 0) {
                valid.push(candidate)
            }
        }
        return valid
    }

    readonly property var barScreens: {
        var valid = outputScreens

        if (theme.barMonitor === "all" || valid.length === 0) return valid
        for (var j = 0; j < valid.length; j++)
            if (valid[j].name === theme.barMonitor) return [valid[j]]
        return [valid[0]]
    }

    function lifecycleReady() {
        if (!theme._widgetsLoaded || !theme._splitsLoaded || barScreens.length === 0)
            return false

        var controllers = theme.barLayoutControllerKeys()
        if (controllers.length !== barScreens.length) return false

        for (var i = 0; i < barScreens.length; i++) {
            var controller = theme.barLayoutControllers[barScreens[i].name]
            if (!controller || !controller.ready || !controller.ready()) return false
        }
        return true
    }

    function activeScreenStillValid() {
        if (!theme.activePopupScreen || !theme.activePopupScreenName) return false

        for (var i = 0; i < barScreens.length; i++) {
            if (barScreens[i] === theme.activePopupScreen
                && barScreens[i].name === theme.activePopupScreenName) return true
        }

        return false
    }

    function ensureActivePopupScreen() {
        if (barScreens.length === 0) {
            theme.closePopups()
            theme.activePopupScreen = null
            theme.activePopupScreenName = ""
        } else if (!activeScreenStillValid()) {
            if (theme.anyPopupVisible) theme.closePopups()
            var target = barScreens[0]
            if (theme.activePopupScreenName) {
                for (var i = 0; i < barScreens.length; i++) {
                    if (barScreens[i].name === theme.activePopupScreenName) {
                        target = barScreens[i]
                        break
                    }
                }
            }
            theme.activatePopupScreen(target)
        }
    }

    onBarScreensChanged: ensureActivePopupScreen()
    Component.onCompleted: ensureActivePopupScreen()

    // Secondary guard for failures that do not replace the ShellScreen object.
    // resourcesLost is followed by closed, so one pending flag handles the pair
    // once. A closed PanelWindow drops its backing layer-shell window; setting
    // visible=true creates a fresh one without resetting the rest of the shell.
    component BarWindowRecovery: Scope {
        id: recovery

        required property var targetWindow
        required property var targetScreen

        property bool pending: false
        property int attempt: 0
        property string reason: ""

        function screenReady() {
            return targetScreen !== null
                && targetScreen.name !== ""
                && targetScreen.width > 0
                && targetScreen.height > 0
        }

        function schedule(reason_) {
            if (pending) return
            // hidden on purpose under another bar style: nothing to recover
            if (targetWindow.root && targetWindow.root.barStyle !== "rise") return

            pending = true
            attempt = 0
            reason = reason_
            console.warn("[BarWindowRecovery] window lost: " + reason)
            retryTimer.restart()
        }

        Connections {
            target: recovery.targetWindow

            function onResourcesLost() { recovery.schedule("resourcesLost") }
            function onClosed() { recovery.schedule("closed") }
        }

        Timer {
            id: retryTimer
            interval: 750
            repeat: false
            onTriggered: {
                // Screen replacement is owned by Variants. The delegate and this
                // timer will normally be destroyed before reaching this branch.
                if (!recovery.screenReady()) {
                    console.warn("[BarWindowRecovery] invalid screen; waiting for Variants")
                    recovery.pending = false
                    return
                }

                recovery.attempt++
                console.warn("[BarWindowRecovery] recreating bar window (attempt "
                             + recovery.attempt + "/3)")
                // re-show through the binding, not a plain true: that would
                // replace BarSlot's `visible: barStyle === "rise"` for good,
                // and a later switch to the island or rail left it on screen
                const w = recovery.targetWindow
                w.visible = Qt.binding(() => !w.root || w.root.barStyle === "rise")
                verifyTimer.restart()
            }
        }

        Timer {
            id: verifyTimer
            interval: 1200
            repeat: false
            onTriggered: {
                if (recovery.targetWindow.backingWindowVisible) {
                    console.log("[BarWindowRecovery] bar window recovered")
                    recovery.pending = false
                    recovery.attempt = 0
                } else if (recovery.attempt < 3 && recovery.screenReady()) {
                    retryTimer.restart()
                } else {
                    console.warn("[BarWindowRecovery] targeted recovery failed")
                    recovery.pending = false
                }
            }
        }
    }

    component PopupDismissLayer: PanelWindow {
        id: dismissLayer

        required property var root
        required property var targetScreen

        screen: targetScreen
        color: Qt.rgba(0, 0, 0, 0.001)
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.focusable: dismissLayer.visible
        WlrLayershell.keyboardFocus: dismissLayer.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell-popup-dismiss"
        mask: Region { item: hitArea }

        Rectangle {
            id: hitArea
            x: 0
            y: 0
            width: dismissLayer.width
            height: dismissLayer.height
            color: Qt.rgba(0, 0, 0, 0.001)

            MouseArea {
                anchors.fill: parent
                enabled: dismissLayer.visible
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: dismissLayer.root.closePopups()
            }
        }
        visible: root.anyPopupVisible
            && !root.keyboardPopupVisible
            && targetScreen
            && targetScreen.name !== ""
            && !root.isActivePopupScreenName(targetScreen.name)
    }

    Variants {
        model: root.barScreens

        delegate: Component {
            BarSlot {
                id: barWindow
                required property var modelData

                root: theme
                screen: modelData

                BarWindowRecovery {
                    targetWindow: barWindow
                    targetScreen: barWindow.modelData
                }
            }
        }
    }

    Variants {
        model: root.barScreens

        delegate: Component {
            DeskVisualiser {
                required property var modelData

                root: theme
                screen: modelData
            }
        }
    }

    // the other bar styles (Theme.barStyle); nothing of them exists otherwise
    Variants {
        model: theme.barStyle === "island" ? root.barScreens : []
        delegate: Component {
            IslandBar {
                required property var modelData
                root: theme
                screen: modelData
            }
        }
    }
    Variants {
        model: theme.barStyle === "rail" ? root.barScreens : []
        delegate: Component {
            RailBar {
                required property var modelData
                root: theme
                screen: modelData
            }
        }
    }

    // the app dock (Omarchy 4.5's), on the left edge of each bar screen
    Variants {
        model: root.barScreens

        delegate: Component {
            Dock {
                required property var modelData

                root: theme
                screen: modelData
            }
        }
    }

    Variants {
        model: root.barScreens

        delegate: Component {
            DeskClock {
                required property var modelData

                root: theme
                screen: modelData
            }
        }
    }

    Variants {
        model: root.barScreens

        delegate: Component {
            FrameExclusions {
                required property var modelData

                root: theme
                screen: modelData
            }
        }
    }

    Variants {
        model: root.barScreens

        delegate: Component {
            PopupDismissLayer {
                required property var modelData

                root: theme
                targetScreen: modelData
            }
        }
    }

    Variants {
        model: root.barScreens

        delegate: Component {
            DynamicIsland {
                required property var modelData

                root: theme
                screen: modelData
            }
        }
    }

    Screensaver { id: screensaver; root: theme; screens: root.outputScreens }
    TooltipOverlay { root: theme }
    OsdPanel { root: theme }
    NotificationPopups { root: theme }
    PolkitPanel { root: theme }
    CalendarPopup { root: theme }
    PowerProfilePanel { root: theme }
    MemoryPanel { root: theme }
    CpuPanel { root: theme }
    GpuPanel { root: theme }
    ThermalsPanel { root: theme }
    StoragePanel { root: theme }
    AiUsagePanel { root: theme }
    GithubPanel { root: theme }
    VolumePanel { root: theme }
    LanguagePanel { root: theme }
    TrayPanel { root: theme }
    NotificationPanel { root: theme }
    // Panels holding images (wallpaper, covers, thumbnails) exist only while
    // open and for their exit animation, so closing them frees that memory.
    // `alive` is set the moment a panel opens and cleared only when the linger
    // timer fires after it closes. (A binding on visible || timer.running let the
    // loader see "closed" before the timer restarted, destroying the panel — and
    // any command it had just started — mid-click.)
    component PanelLife: QtObject {
        id: life
        required property bool open
        property bool alive: false
        onOpenChanged: if (open) { linger.stop(); alive = true } else linger.restart()
        property Timer linger: Timer { interval: 700; onTriggered: life.alive = false }
    }
    PanelLife { id: dashLife; open: theme.dashboardVisible }
    PanelLife { id: drawerLife; open: theme.drawerVisible }
    PanelLife { id: utilLife; open: theme.utilitiesVisible }
    PanelLife { id: sessionLife; open: theme.sessionVisible }
    PanelLife { id: windowInfoLife; open: theme.windowInfoVisible }
    PanelLife { id: settingsLife; open: theme.settingsVisible }
    PanelLife { id: aiDrawerLife; open: theme.aiDrawerVisible }
    PanelLife { id: lookPickerLife; open: theme.lookPickerVisible }
    PanelLife { id: processLife; open: theme.processVisible }
    PanelLife { id: gameBarLife; open: theme.gameBarVisible }
    PanelLife { id: keybindsLife; open: theme.keybindsVisible }
    PanelLife { id: discoverLife; open: theme.discoverVisible }
    PanelLife { id: overviewLife; open: theme.overviewVisible }
    PanelLife { id: controlLife; open: theme.controlVisible }
    PanelLife { id: imagePickerLife; open: theme.imagePickerVisible }
    LazyLoader { active: dashLife.alive; DashboardPanel { root: theme } }
    LazyLoader { active: drawerLife.alive; StyleDrawer { root: theme } }
    LazyLoader { active: utilLife.alive; UtilitiesPanel { root: theme } }
    LazyLoader { active: sessionLife.alive; SessionMenu { root: theme } }
    LazyLoader { active: windowInfoLife.alive; WindowInfoPanel { root: theme } }
    LazyLoader { active: settingsLife.alive; SettingsPanel { root: theme } }
    LazyLoader { active: aiDrawerLife.alive; AiDrawerPanel { root: theme } }
    LazyLoader { active: lookPickerLife.alive; LookPickerPanel { root: theme } }
    LazyLoader { active: processLife.alive; ProcessPanel { root: theme } }
    LazyLoader { active: gameBarLife.alive; GameBar { root: theme } }
    NetworkPanel { root: theme }
    BluetoothPanel { root: theme }
    BatteryPanel { root: theme }
    BrightnessPanel { root: theme }
    MprisPanel { root: theme }
    WeatherPanel { root: theme }
    TailscalePanel { root: theme }
    WorldClockPanel { root: theme }
    LayoutPanel { root: theme }
    // Print / dots-shot region: frozen screens, window snapping (Caelestia's area picker)
    AreaPicker { root: theme }
    // settings app (Caelestia's Nexus): SUPER + CTRL + I
    Nexus { root: theme }
    ReminderPanel { root: theme }
    LazyLoader { active: keybindsLife.alive; KeybindsPanel { root: theme } }
    LazyLoader { active: discoverLife.alive; DiscoverPanel { root: theme } }
    WorkspacePanel { root: theme }
    LazyLoader { active: overviewLife.alive; OverviewPanel { root: theme } }
    LazyLoader { active: controlLife.alive; ControlPanel { root: theme } }
    TrayMenu { root: theme }

    // Picker variants: only the selected pickerStyle is instantiated, and only while open.
    LazyLoader { active: imagePickerLife.alive && (theme.pickerStyle === "tanzaku" || theme.pickerStyle === ""); ImageCarouselPanel       { root: theme } }
    LazyLoader { active: imagePickerLife.alive && theme.pickerStyle === "hearthstone";                           ImageCarouselHearthstone { root: theme } }
    LazyLoader { active: imagePickerLife.alive && theme.pickerStyle === "carousel";                              ImageCarouselCarousel    { root: theme } }
    LazyLoader { active: true; AppLauncher { root: theme } }
    LazyLoader { active: theme.clipboardVisible; ClipboardPanel { root: theme } }
    LazyLoader { active: theme.mediaBrowserVisible && (theme.pickerStyle === "tanzaku" || theme.pickerStyle === "");  MediaBrowserPanel        { root: theme } }
    LazyLoader { active: theme.mediaBrowserVisible && theme.pickerStyle === "hearthstone";                             MediaBrowserHearthstone  { root: theme } }
    LazyLoader { active: theme.mediaBrowserVisible && theme.pickerStyle === "carousel";                                MediaBrowserCarousel     { root: theme } }

    // Features ported from dhrruvsharma/shell (ext/ExtRoot.qml: the swatch-deck
    // wallpaper picker, keybinds editor, notes, desktop/lock themes, …). Loaded
    // by URL so a broken port fails alone instead of taking the bar with it.
    Loader {
        id: extLoader
        Component.onCompleted: setSource(Qt.resolvedUrl("ExtRoot.qml"), { theme: theme })
    }
}

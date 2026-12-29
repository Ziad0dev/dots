pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import "modules"

// Part of Theme: single discriminated activePanel state, multi-monitor popup routing,
// bar layout controllers, calendar state, and shared PopoutMorph instance.
ShellAnchors {
    id: theme

    // Single discriminated panel state (replaces 40+ *Visible booleans)
    property string activePanel: ""
    property string panelArg: ""
    readonly property bool anyPopupVisible: activePanel !== ""
    readonly property bool keyboardPopupVisible: [
        "launcher", "appGrid", "clipboard", "aiDrawer", "wallpaperPicker", "keybinds",
        "notes", "settings", "network", "bluetooth", "reminder", "worldClock", "discover"
    ].indexOf(activePanel) >= 0

    readonly property list<string> _anchoredPanels: [
        "calendar", "cpu", "gpu", "thermals", "github", "aiUsage", "language", "keybinds",
        "memory", "volume", "control", "network", "bluetooth", "battery", "brightness",
        "mpris", "weather", "workspace", "notifications", "powerProfile", "storage",
        "tray", "trayMenu", "tailscale", "worldClock", "reminder", "layout"
    ]
    readonly property bool anchoredPanelVisible: _anchoredPanels.indexOf(activePanel) >= 0

    readonly property real activePanelCaretX: {
        const map = {
            calendar: calendarBarX, cpu: cpuBarX, gpu: gpuBarX, thermals: thermalBarX,
            aiUsage: aiBarX, memory: memoryBarX, volume: volumeBarX, language: languageBarX,
            keybinds: quickActionsBarX, control: launcherBarX, network: networkBarX,
            bluetooth: bluetoothBarX, battery: batteryBarX, brightness: brightnessBarX,
            mpris: mprisBarX, weather: weatherBarX, workspace: workspaceBarX,
            notifications: notifBarX, powerProfile: powerBarX, storage: storageBarX,
            trayMenu: trayBarX, tray: trayBarX, github: githubBarX
        }
        return map[activePanel] || 0
    }

    function isPanelOpen(tag: string): bool { return activePanel === tag }

    function openPanel(tag: string, arg: string): void {
        activateFocusedPopupScreen()
        panelArg = arg || ""
        activePanel = tag
        _onPanelOpened(tag)
    }

    function togglePanel(tag: string, arg: string): void {
        if (activePanel === tag && (!arg || panelArg === arg)) {
            closePopups()
            return
        }
        openPanel(tag, arg || "")
    }

    function closePanel(tag: string): void {
        if (activePanel === tag) closePopups()
    }

    function closePopups(): void {
        activePanel = ""
        panelArg = ""
        notifHoverOpened = false
        utilitiesHoverOpened = false
        dashboardHoverOpened = false
        drawerHoverOpened = false
        splitsSubVisible = false
        wwSubVisible = false
        hideTooltip(null)
    }

    function _onPanelOpened(tag: string): void {
        if (tag === "aiUsage") refreshAiUsage()
        else if (tag === "github") refreshGithub(false)
        else if (tag === "tailscale") refreshTailscale()
        else if (tag === "worldClock") refreshZoneOffsets()
        else if (tag === "reminder") refreshReminders()
    }

    // Multi-monitor popup routing & bar layout controllers
    property ShellScreen activePopupScreen: null
    property string activePopupScreenName: ""
    property bool _barLayoutSyncing: false
    ListModel { id: controllerModel }

    function _findCtrl(screenName: string): int {
        for (let i = 0; i < controllerModel.count; i++)
            if (controllerModel.get(i).name === screenName) return i
        return -1
    }

    function registerBarLayoutController(screenName: string, controller: QtObject): void {
        if (!screenName || !controller) return
        const idx = _findCtrl(screenName)
        if (idx >= 0) controllerModel.set(idx, { name: screenName, ctrl: controller })
        else controllerModel.append({ name: screenName, ctrl: controller })
    }

    function unregisterBarLayoutController(screenName: string, controller: QtObject): void {
        const idx = _findCtrl(screenName)
        if (idx < 0) return
        if (controller && controllerModel.get(idx).ctrl !== controller) return
        controllerModel.remove(idx)
    }

    function barLayoutControllerScreenValid(screenName: string): bool {
        if (!screenName) return false
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const s = Quickshell.screens[i]
            if (s.name === screenName && s.width > 0 && s.height > 0) return true
        }
        return false
    }

    function barLayoutControllerKeys(): list<string> {
        const keys = []
        for (let i = 0; i < controllerModel.count; i++) {
            const name = controllerModel.get(i).name
            if (barLayoutControllerScreenValid(name)) keys.push(name)
        }
        keys.sort()
        return keys
    }

    function applyToBarLayoutControllers(actionName: string): void {
        _barLayoutSyncing = true
        try {
            for (let i = 0; i < controllerModel.count; i++) {
                const c = controllerModel.get(i).ctrl
                if (c && c[actionName]) c[actionName]()
            }
        } finally { _barLayoutSyncing = false }
    }

    function _syncBarProp(sourceScreenName: string, method: string, serialized: string): void {
        if (_barLayoutSyncing || !serialized) return
        _barLayoutSyncing = true
        try {
            for (let i = 0; i < controllerModel.count; i++) {
                const row = controllerModel.get(i)
                if (row.name !== sourceScreenName && row.ctrl && row.ctrl[method])
                    row.ctrl[method](serialized)
            }
        } finally { _barLayoutSyncing = false }
    }

    function syncBarSplits(sourceScreenName: string, serialized: string): void { _syncBarProp(sourceScreenName, "applySplits", serialized) }
    function syncBarOrder(sourceScreenName: string, serialized: string): void { _syncBarProp(sourceScreenName, "applyOrder", serialized) }
    function splitAllBars(): void { applyToBarLayoutControllers("splitAll") }
    function mergeAllBars(): void { applyToBarLayoutControllers("mergeAll") }
    function resetAllBarLayouts(): void { applyToBarLayoutControllers("defaultLayout"); resetCompactDisplayModes() }

    function _findScreenByName(name: string): ShellScreen {
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const s = Quickshell.screens[i]
            if (s.name === name && s.width > 0 && s.height > 0) return s
        }
        return null
    }

    function activatePopupScreen(screen: ShellScreen): void {
        if (!screen || screen.name === "") return
        let target = screen
        if (_findCtrl(target.name) < 0) {
            const keys = barLayoutControllerKeys()
            const fallback = keys.length > 0 ? _findScreenByName(keys[0]) : null
            if (fallback) target = fallback
        }
        activePopupScreen = target
        activePopupScreenName = target.name
        applyActiveBarAnchors()
    }

    function activateFocusedPopupScreen(): bool {
        const mon = Hyprland.focusedMonitor
        const focused = mon ? _findScreenByName(mon.name) : null
        if (focused) { activatePopupScreen(focused); return true }
        if (activePopupScreenName !== "") return true
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const s = Quickshell.screens[i]
            if (s.name !== "" && s.width > 0 && s.height > 0) { activatePopupScreen(s); return true }
        }
        return false
    }

    function activatePopupScreenByName(screenName: string): bool {
        const s = screenName ? _findScreenByName(screenName) : null
        if (s) { activatePopupScreen(s); return true }
        return activateFocusedPopupScreen()
    }

    Connections {
        target: Hyprland
        function onFocusedMonitorChanged(): void {
            if (!theme.keyboardPopupVisible || theme.activePopupScreenName === "") return
            const mon = Hyprland.focusedMonitor
            const focusedName = mon ? mon.name : ""
            if (focusedName !== "" && focusedName !== theme.activePopupScreenName) theme.closePopups()
        }
    }

    function isActivePopupScreenName(screenName: string): bool {
        return activePopupScreenName !== "" && screenName === activePopupScreenName
    }

    // Calendar & misc panel state
    property int calendarMonthOffset: 0
    property int calendarTick: 0
    property int selectedDay: 0
    readonly property string calendarMonthName: {
        const months = ["JANUARY","FEBRUARY","MARCH","APRIL","MAY","JUNE",
                        "JULY","AUGUST","SEPTEMBER","OCTOBER","NOVEMBER","DECEMBER"]
        return months[((new Date()).getMonth() + calendarMonthOffset + 12000) % 12]
    }
    readonly property string calendarYear: {
        const now = new Date()
        return String((new Date(now.getFullYear(), now.getMonth() + calendarMonthOffset, 1)).getFullYear())
    }
    function openCalendar(): void {
        calendarMonthOffset = 0; calendarTick++; selectedDay = (new Date()).getDate()
        openPanel("calendar", "")
    }

    property bool appLauncherMenu: false
    property string lookPickerKind: "anim"
    property bool idleInhibited: false
    property int notifCount: 0
    property QtObject notifService: null
    property bool barUnlocked: false

    readonly property alias popout: popoutMorph
    PopoutMorph { id: popoutMorph; root: theme }
}

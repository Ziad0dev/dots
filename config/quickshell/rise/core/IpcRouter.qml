import QtQuick
import Quickshell.Io

Item {
    id: router

    required property var variantHost

    property var pendingThemePayload: undefined
    property var pendingLauncherPayload: undefined
    property bool pendingThemeReload: false
    property string pendingPickerMode: ""
    property bool pendingSystemRefresh: false

    width: 0
    height: 0

    function canDispatch() {
        return variantHost.ready && variantHost.activeItem !== null
    }

    function invoke(method, first, second) {
        if (!canDispatch()) return false
        var fn = variantHost.activeItem[method]
        if (!fn) return false

        if (second !== undefined) fn(first, second)
        else if (first !== undefined) fn(first)
        else fn()
        return true
    }

    function applyTheme(payload) {
        if (!invoke("applyTheme", payload)) pendingThemePayload = payload
    }

    function applyLauncher(payload) {
        if (!invoke("applyLauncher", payload)) pendingLauncherPayload = payload
    }

    function reloadTheme() {
        if (!invoke("reloadTheme")) pendingThemeReload = true
    }

    function openPicker(mode) {
        if (!invoke("openPicker", mode)) pendingPickerMode = mode
    }

    function systemRefresh() {
        if (!invoke("systemUpdateRefresh")) pendingSystemRefresh = true
    }

    function flush() {
        if (!canDispatch()) return

        if (pendingThemePayload !== undefined) {
            invoke("applyTheme", pendingThemePayload)
            pendingThemePayload = undefined
        }
        if (pendingLauncherPayload !== undefined) {
            invoke("applyLauncher", pendingLauncherPayload)
            pendingLauncherPayload = undefined
        }
        if (pendingThemeReload) {
            invoke("reloadTheme")
            pendingThemeReload = false
        }
        if (pendingSystemRefresh) {
            invoke("systemUpdateRefresh")
            pendingSystemRefresh = false
        }
        if (pendingPickerMode !== "") {
            invoke("openPicker", pendingPickerMode)
            pendingPickerMode = ""
        }
    }

    IpcHandler {
        target: "lifecycle"
        function version(): string {
            return router.variantHost.runningVariant === "v2" ? "V2" : "V1"
        }
        function ready(): bool { return router.variantHost.ready }
    }

    IpcHandler {
        target: "variant"
        function current(): string { return router.variantHost.runningVariant }
        function state(): string { return router.variantHost.phase }
        function error(): string { return router.variantHost.lastError }
        function activate(version: string): void { router.variantHost.requestSwitch(version) }
    }

    // dots-screensaver (hypridle's 5-minute step, the launcher, dots-menu)
    IpcHandler {
        target: "screensaver"
        function start(): bool { return router.invoke("screensaverStart") }
        function stop(): bool { return router.invoke("screensaverStop") }
        // black and still but still mapped (the lock step: closing it would reset the idle timers)
        function pause(): bool { return router.invoke("screensaverPause") }
        function active(): bool { return router.canDispatch() && router.variantHost.activeItem.screensaverActive() }
    }

    IpcHandler {
        target: "layout"
        function lock(): void { router.invoke("layoutLock") }
        function unlock(): void { router.invoke("layoutUnlock") }
    }

    IpcHandler {
        target: "dots.system-update"
        function refresh(): void { router.systemRefresh() }
    }

    IpcHandler {
        target: "reactor"
        function test(kind: string, arg: string): void { router.invoke("runReactor", kind, arg) }
        function monsweep(): void { router.invoke("runReactor", "monsweep", "") }
        function clear(): void { router.invoke("runReactor", "clear", "") }
    }

    // the morphing bar popouts by name ("volume", "network", …; PopoutMorph):
    // open = pinned, hover = as if the pointer were on the widget
    IpcHandler {
        target: "popout"
        function open(name: string): void { router.invoke("popoutCommand", "open", name) }
        function hover(name: string): void { router.invoke("popoutCommand", "hover", name) }
        function close(): void { router.invoke("popoutCommand", "close", "") }
    }

    IpcHandler {
        target: "theme"
        function apply(payload: string): void { router.applyTheme(payload) }
        function applyLauncher(payload: string): void { router.applyLauncher(payload) }
        function reload(): void { router.reloadTheme() }
    }

    IpcHandler {
        target: "picker"
        function theme(): void { router.openPicker("theme") }
        function wallpaper(): void { router.openPicker("wallpaper") }
        function screenshots(): void { router.openPicker("screenshots") }
        function videos(): void { router.openPicker("videos") }
    }

    Connections {
        target: router.variantHost
        function onPhaseChanged() {
            if (router.variantHost.ready) router.flush()
        }
    }
    IpcHandler {
        target: "overview"
        function toggle(): void { router.invoke("toggleOverview") }
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { router.invoke("toggleClipboard") }
    }

    IpcHandler {
        target: "notifications"
        function toggle(): void { router.invoke("toggleNotifications") }
        function clear(): void { router.invoke("clearNotifications") }
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { router.invoke("toggleAppLauncher") }
        // the menu (dots-menu): the launcher in its menu mode
        // true once handled; false while the bar is starting (dots-menu
        // then falls back to fuzzel)
        function menu(): bool { return router.invoke("openLauncherMenu") }
    }

    IpcHandler {
        target: "utilities"
        function toggle(): void { router.invoke("toggleUtilities") }
    }

    IpcHandler {
        target: "discover"
        function toggle(): void { router.invoke("toggleDiscover") }
    }

    IpcHandler {
        target: "session"
        function toggle(): void { router.invoke("toggleSession") }
    }

    IpcHandler {
        target: "settings"
        function toggle(): void { router.invoke("toggleSettings") }
    }

    IpcHandler {
        target: "windowinfo"
        function toggle(): void { router.invoke("toggleWindowInfo") }
    }

    IpcHandler {
        target: "dashboard"
        function toggle(): void { router.invoke("toggleDashboard") }
    }

    IpcHandler {
        target: "drawer"
        function toggle(): void { router.invoke("toggleDrawer") }
    }

    IpcHandler {
        target: "ai"
        function toggle(): void { router.invoke("toggleAiDrawer") }
    }

    IpcHandler {
        target: "look"
        function anim(): bool { return router.invoke("openLookPicker", "anim") }
        function shader(): bool { return router.invoke("openLookPicker", "shader") }
    }

    IpcHandler {
        target: "processes"
        function toggle(): void { router.invoke("toggleProcesses") }
    }

    IpcHandler {
        target: "bar"
        function style(name: string): bool { return router.canDispatch() && router.variantHost.activeItem.setBarStyle(name) }
        function cycle(): string { return router.canDispatch() ? router.variantHost.activeItem.cycleBarStyle() : "" }
        function current(): string { return router.canDispatch() ? router.variantHost.activeItem.barStyleName() : "" }
    }

    IpcHandler {
        target: "gamebar"
        function toggle(): void { router.invoke("toggleGameBar") }
    }

    IpcHandler {
        target: "island"
        function toggle(): void { router.invoke("toggleDynamicIsland") }
    }

}

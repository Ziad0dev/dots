pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.ext.services as Services

Item {
    id: router

    required property QtObject shell
    required property QtObject theme
    required property QtObject notifService
    required property QtObject screensaver
    required property QtObject cavaWidget

    width: 0
    height: 0

    IpcHandler {
        target: "screensaver"
        function start(): bool { router.screensaver.start(); return true }
        function stop(): bool { router.screensaver.stop(); return true }
        function pause(): bool { router.screensaver.pause(); return true }
        function active(): bool { return router.screensaver.active }
    }

    IpcHandler {
        target: "layout"
        function lock(): void { router.theme.barUnlocked = false }
        function unlock(): void { router.theme.barUnlocked = true }
    }

    IpcHandler {
        target: "dots.system-update"
        function refresh(): void { router.theme.dotsUpdateCheckTick++ }
    }

    IpcHandler {
        target: "popout"
        function open(name: string): void { router.theme.popout.command("open", name) }
        function hover(name: string): void { router.theme.popout.command("hover", name) }
        function close(): void { router.theme.popout.command("close", "") }
    }

    IpcHandler {
        target: "theme"
        function apply(payload: string): void { router.theme.ipcApplyTheme(payload) }
        function applyLauncher(payload: string): void { router.theme.ipcApplyLauncher(payload) }
        function reload(): void { router.theme.ipcReloadTheme() }
    }

    IpcHandler {
        target: "picker"
        function theme(): void { router.theme.togglePanel("wallpaperPicker", "theme") }
        function wallpaper(): void { router.theme.togglePanel("wallpaperPicker", "wallpaper") }
        function screenshots(): void { router.theme.togglePanel("wallpaperPicker", "screenshots") }
        function videos(): void { router.theme.togglePanel("wallpaperPicker", "videos") }
    }

    IpcHandler {
        target: "wallpaper"
        function toggle(): void { router.theme.togglePanel("wallpaperPicker", "wallpaper") }
        function wallhaven(): void { router.theme.togglePanel("wallpaperPicker", "wallhaven") }
        function set(path: string): void { Services.WallpaperEngine.set(path) }
        function display(path: string): bool { return Services.WallpaperEngine.show(path) }
        function intro(video: string, still: string): bool { return Services.WallpaperEngine.intro(video, still) }
        function current(): string { return Services.WallpaperEngine.current }
        function assign(workspace: string, path: string): bool { return Services.WallpaperEngine.assign(workspace, path) }
        function unassign(workspace: string): bool { return Services.WallpaperEngine.unassign(workspace) }
        function assignments(): string { return JSON.stringify(Services.WallpaperEngine.workspaceWalls) }
    }

    IpcHandler {
        target: "depth"
        function toggle(): bool { Services.Depth.setEnabled(!Services.Depth.enabled); return Services.Depth.enabled }
        function on(): void { Services.Depth.setEnabled(true) }
        function off(): void { Services.Depth.setEnabled(false) }
        function status(): bool { return Services.Depth.enabled }
    }

    IpcHandler { target: "overview"; function toggle(): void { router.theme.togglePanel("overview", "") } }
    IpcHandler { target: "apps"; function toggle(): void { router.theme.togglePanel("appGrid", "") } }
    IpcHandler { target: "clipboard"; function toggle(): void { router.theme.togglePanel("clipboard", "") } }
    IpcHandler {
        target: "notifications"
        function toggle(): void { router.theme.togglePanel("notifications", "") }
        function clear(): void { router.notifService.clearAll() }
    }
    IpcHandler {
        target: "launcher"
        function toggle(): void { router.theme.togglePanel("launcher", "") }
        function menu(): bool {
            if (router.theme.isPanelOpen("launcher")) {
                router.theme.closePopups()
                return true
            }
            router.theme.appLauncherMenu = true
            router.theme.openPanel("launcher", "")
            return true
        }
    }

    IpcHandler { target: "utilities"; function toggle(): void { router.theme.togglePanel("utilities", "") } }
    IpcHandler { target: "discover"; function toggle(): void { router.theme.togglePanel("discover", "") } }
    IpcHandler { target: "session"; function toggle(): void { router.theme.togglePanel("session", "") } }
    IpcHandler { target: "windowinfo"; function toggle(): void { router.theme.togglePanel("windowInfo", "") } }
    IpcHandler { target: "dashboard"; function toggle(): void { router.theme.togglePanel("dashboard", "") } }
    IpcHandler { target: "drawer"; function toggle(): void { router.theme.togglePanel("drawer", "") } }
    IpcHandler { target: "ai"; function toggle(): void { router.theme.togglePanel("aiDrawer", "") } }
    IpcHandler { target: "processes"; function toggle(): void { router.theme.togglePanel("processes", "") } }
    IpcHandler { target: "gamebar"; function toggle(): void { router.theme.togglePanel("gameBar", "") } }

    IpcHandler {
        target: "settings"
        function toggle(): void { router.theme.togglePanel("settings", "general") }
    }
    IpcHandler {
        target: "nexus"
        function toggle(): void { router.theme.togglePanel("settings", "general") }
        function open(tab: string): void { router.theme.openPanel("settings", tab === "appearance" ? "appearance" : "general") }
        function close(): void { router.theme.closePanel("settings") }
    }
    IpcHandler {
        target: "themes"
        function look(): void { router.theme.togglePanel("settings", "appearance") }
        function toggle(): void { router.theme.togglePanel("settings", "appearance") }
    }

    IpcHandler { target: "notes"; function toggle(): void { router.theme.togglePanel("notes", "notes") } }
    IpcHandler { target: "notepad"; function toggle(): void { router.theme.togglePanel("notes", "scratchpad") } }
    IpcHandler {
        target: "keybinds"
        function toggle(): void { router.theme.togglePanel("keybinds", "") }
        function open(): void { router.theme.openPanel("keybinds", "") }
        function close(): void { router.theme.closePanel("keybinds") }
    }
    IpcHandler {
        target: "networkMap"
        function changeVisible(tab: string): void {
            router.theme.togglePanel("network", tab === "bluetooth" ? "bluetooth" : "wifi")
        }
    }
    IpcHandler {
        target: "look"
        function anim(): bool {
            router.theme.lookPickerKind = "anim"
            router.theme.togglePanel("lookPicker", "anim")
            return true
        }
        function shader(): bool {
            router.theme.lookPickerKind = "shader"
            router.theme.togglePanel("lookPicker", "shader")
            return true
        }
    }
    IpcHandler {
        target: "lockscreen"
        function lock(): void { Quickshell.execDetached(["dots-lock"]) }
    }
    IpcHandler {
        target: "cavaWidget"
        function toggle(): void { if (router.cavaWidget.item) router.cavaWidget.item.toggle() }
        function edit(): void { if (router.cavaWidget.item) router.cavaWidget.item.edit() }
        function reset(): void { Services.CavaWidget.reset() }
    }
    IpcHandler { target: "timer"; function toggle(): void { router.theme.togglePanel("timer", "") } }
    IpcHandler { target: "avatarPicker"; function toggle(): void { router.theme.togglePanel("avatar", "") } }
    IpcHandler { target: "visualizer"; function toggle(): void { router.shell.visualizerOn = !router.shell.visualizerOn } }
    IpcHandler {
        target: "barstyle"
        function current(): string { return router.theme.barStyle }
        function set(s: string): bool {
            if (s !== "rise" && s !== "island") return false
            router.theme.barStyle = s
            return true
        }
        function cycle(): string {
            router.theme.barStyle = router.theme.barStyle === "rise" ? "island" : "rise"
            return router.theme.barStyle
        }
    }
    IpcHandler {
        target: "island"
        function toggle(): void { router.theme.styleDynamicIsland = !router.theme.styleDynamicIsland }
    }
}

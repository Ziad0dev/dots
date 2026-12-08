pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "Palette.js" as Palette

// Composed Theme root: tray helpers, power profiles, palette watcher, and IPC hooks.
ThemeWidgetStyles {
    id: theme

    // Power Profile state
    readonly property string powerProfileCurrent: PowerProfiles.profile === PowerProfile.PowerSaver ? "power-saver"
        : PowerProfiles.profile === PowerProfile.Performance ? "performance"
        : "balanced"

    function setPowerProfile(key: string): void {
        PowerProfiles.profile = key === "power-saver" ? PowerProfile.PowerSaver
            : key === "performance" ? PowerProfile.Performance
            : PowerProfile.Balanced
    }

    // Tray context-menu state & helpers
    property QtObject trayMenuHandle: null
    property string trayMenuTitle: ""
    property QtObject trayMenuItem: null

    function trayDisplayName(item: QtObject): string {
        if (!item) return "Tray App"
        const title = String(item.title || "").trim()
        if (title !== "") return title
        const tt = String(item.tooltipTitle || "").trim()
        if (tt !== "") return tt
        let fb = String(item.id || "").trim()
        const slash = fb.lastIndexOf("/")
        if (slash >= 0 && slash < fb.length - 1) fb = fb.substring(slash + 1)
        fb = fb.replace(/^org\.(kde|ayatana|freedesktop)\./i, "").replace(/[_-]+/g, " ")
        return fb !== "" ? fb : "Tray App"
    }

    function trayDescription(item: QtObject, displayName: string): string {
        if (!item) return ""
        const desc = String(item.tooltipDescription || "").trim()
        const tt = String(item.tooltipTitle || "").trim()
        const name = String(displayName || "").trim().toLowerCase()
        if (desc !== "" && desc.toLowerCase() !== name) return desc
        return (tt !== "" && tt.toLowerCase() !== name) ? tt : ""
    }

    function openTrayMenu(handle: QtObject, title: string, item: QtObject, anchor: Item, pinned: bool): void {
        if (!handle) return
        if (pinned && isPanelOpen("trayMenu") && !popout.hoverMode && trayMenuItem === item) {
            closePanel("trayMenu")
            return
        }
        trayMenuHandle = handle
        trayMenuTitle = String(title || "App Menu")
        trayMenuItem = item || null
        if (!pinned) { _hoverTrayMenu(anchor); return }
        if (anchor) popout.noteItem("trayMenu", anchor)
        popout.hoverMode = false
        openPanel("trayMenu", "")
    }

    function _hoverTrayMenu(anchor: Item): void {
        if (isPanelOpen("trayMenu") && popout.current === "trayMenu") {
            if (popout.hoverMode) popout.hoverOpen("trayMenu", anchor, true)
            else if (anchor) popout.noteItem("trayMenu", anchor)
            return
        }
        if (anchor) popout.hoverOpen("trayMenu", anchor, false)
    }

    function trayIsSuppressed(item: QtObject): bool {
        if (!item) return false
        const id = String(item.id || "").toLowerCase()
        for (let i = 0; i < trayHiddenIcons.length; i++)
            if (String(trayHiddenIcons[i]).toLowerCase() === id) return true
        return false
    }

    function trayIconSub(item: QtObject): var {
        if (!item) return null
        const id = String(item.id || "").toLowerCase()
        let subs = []
        try { subs = JSON.parse(trayIconSubsJson) } catch (e) { return null }
        for (let i = 0; i < subs.length; i++)
            if (subs[i] && String(subs[i].id || "").toLowerCase() === id) return subs[i]
        return null
    }

    function trayToggleHidden(item: QtObject): void {
        const id = String(item && item.id || "")
        if (id === "") return
        const lower = id.toLowerCase()
        const cur = Array.from(trayHiddenIcons)
        const next = cur.filter(h => String(h).toLowerCase() !== lower)
        trayHiddenIcons = next.length === cur.length ? cur.concat([id]) : next
    }

    // Active theme & palette watcher
    Process {
        id: dotsStateRootProbe
        stdinEnabled: false
        command: ["bash", "-c",
            "state=\"$HOME/.local/state/dots/current\"; legacy=\"$HOME/.local/state/dots/shell/current\"; " +
            "if command -v dots-shell >/dev/null 2>&1 && [ -d \"$state\" ] && [ -d /usr/share/dots ]; then printf '%s\\t%s\\n' \"$state\" /usr/share/dots; " +
            "else printf '%s\\t%s\\n' \"$legacy\" \"${DOTS_SHELL_PATH:-$HOME/dots/config/quickshell/rise}\"; fi"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("\t")
                if (parts[0]) theme.dotsStateRoot = parts[0]
                if (parts[1]) theme.dotsShellRoot = parts[1]
                theme.dotsStateRootResolved = true
                currentThemeNameWatcher.reload()
                theme.reloadCurrentThemeFiles()
            }
        }
    }

    function reloadCurrentThemeFiles(): void {
        if (dotsStateRootResolved) themeReloadDebounce.restart()
    }

    Timer {
        id: themeReloadDebounce
        interval: 40; repeat: false
        onTriggered: { paletteReader.running = false; paletteReader.running = true }
    }

    FileView {
        id: currentThemeNameWatcher
        path: theme.themeNamePath
        watchChanges: theme.dotsStateRootResolved
        printErrors: false
        onLoaded: { theme.setCurrentThemeName(currentThemeNameWatcher.text()); theme.reloadCurrentThemeFiles() }
        onLoadFailed: theme.setCurrentThemeName("")
        onFileChanged: { reload(); theme.reloadCurrentThemeFiles() }
    }

    Process {
        id: paletteReader
        stdinEnabled: false
        command: ["cat", theme.colorsPath]
        running: true
        stdout: StdioCollector { onStreamFinished: Palette.apply(theme, Palette.parse(this.text)) }
    }

    function ipcApplyTheme(payload: string): void {
        let p
        try { p = JSON.parse(payload) } catch (e) { console.warn("theme.apply: bad payload —", e); return }
        if (!p || !p.colors) return
        Palette.apply(theme, Palette.mapKeys(p.colors))
        theme.lastAppliedName = p.name || ""
    }

    function ipcApplyLauncher(payload: string): void {
        let p
        try { p = JSON.parse(payload) } catch (e) { console.warn("theme.applyLauncher: bad payload —", e); return }
        theme.applyLauncherConfig(p)
    }

    function ipcReloadTheme(): void { paletteReader.running = false; paletteReader.running = true }

    function ipcOpenPicker(mode: string): void {
        if (["theme", "wallpaper", "screenshots", "videos", "wallhaven"].indexOf(mode) >= 0)
            openPanel("wallpaperPicker", mode)
    }
}

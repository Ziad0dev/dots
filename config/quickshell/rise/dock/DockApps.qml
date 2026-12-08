pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// App pins, running Wayland/Hyprland toplevel lookup, launch bounce, and window actions for Dock.
QtObject {
    id: ctrl
    required property QtObject root
    required property QtObject workspace
    required property bool onFloating

    property variant pins: []
    readonly property string pinsPath:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/dots/dock-pins"

    property FileView _pinsFile: FileView {
        path: ctrl.pinsPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: ctrl.pins = String(text()).split("\n").map(function (s) { return s.trim() })
            .filter(function (s) { return /^[A-Za-z0-9._+-]+$/.test(s) })
        // no file yet: a terminal and a browser, if they're installed
        onLoadFailed: ctrl.pins = ["com.mitchellh.ghostty", "zen-beta", "zen"]
    }

    function savePins(list) {
        ctrl.pins = list
        _pinsFile.setText(list.join("\n") + "\n")
    }
    function pin(id) { if (id && pins.indexOf(id) < 0) savePins(pins.concat([id])) }
    function unpin(id) { savePins(pins.filter(function (p) { return p !== id })) }

    function entryFor(id) {
        return id ? (DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id)) : null
    }
    function idOf(entry, appId) { return entry ? entry.id : appId }

    readonly property variant toplevels: ToplevelManager.toplevels.values
    readonly property variant apps: {
        const out = [], seen = {}
        for (const p of ctrl.pins) {
            const e = DesktopEntries.byId(p)
            if (!e || seen[e.id]) continue
            seen[e.id] = true
            out.push({ id: e.id, entry: e, pinned: true })
        }
        for (const t of ctrl.toplevels) {
            const e = entryFor(t.appId)
            const id = idOf(e, t.appId)
            if (!id || seen[id]) continue
            seen[id] = true
            out.push({ id: id, entry: e, pinned: false, appId: t.appId })
        }
        return out
    }

    function windowsOf(app) {
        return ctrl.toplevels.filter(function (t) {
            const e = ctrl.entryFor(t.appId)
            return ctrl.idOf(e, t.appId) === app.id
        })
    }

    // an app just launched bounces until a window of it shows up (macOS), or 8s
    property variant bouncing: ({})
    property Timer _bounceStop: Timer { interval: 8000; onTriggered: ctrl.bouncing = ({}) }

    function launch(app) {
        if (!app.entry) return
        app.entry.execute()
        const b = Object.assign({}, bouncing); b[app.id] = windowsOf(app).length; bouncing = b
        _bounceStop.restart()
    }

    onToplevelsChanged: {
        const b = Object.assign({}, bouncing); let changed = false
        for (const id in b) {
            if (windowsOf({ id: id }).length > b[id]) { delete b[id]; changed = true }
        }
        if (changed) bouncing = b
    }

    function hyprToplevelFor(t) {
        if (!t || !Hyprland.toplevels) return null
        const vals = Hyprland.toplevels.values
        for (let i = 0; i < vals.length; i++) {
            if (vals[i] && vals[i].wayland === t) return vals[i]
        }
        return null
    }

    function isMinimized(t) {
        const ht = hyprToplevelFor(t)
        return !!(ht && ht.workspace && ht.workspace.name === "special:minimized")
    }

    function focusWindow(t) {
        if (!t) return
        const ht = hyprToplevelFor(t)
        if (ht && ht.workspace && ht.workspace.name === "special:minimized") {
            const targetWs = ctrl.workspace ? ctrl.workspace.id : 1
            ctrl.root.restoreWindow(ht.address, targetWs)
        }
        t.activate()
    }

    function minimizeApp(app) {
        const wins = windowsOf(app)
        for (let i = 0; i < wins.length; i++) {
            const ht = hyprToplevelFor(wins[i])
            if (ht && ht.address) ctrl.root.minimizeWindow(ht.address)
        }
    }

    function restoreApp(app) {
        const wins = windowsOf(app)
        const targetWs = ctrl.workspace ? ctrl.workspace.id : 1
        let restored = null
        for (let i = 0; i < wins.length; i++) {
            const ht = hyprToplevelFor(wins[i])
            if (ht && ht.workspace && ht.workspace.name === "special:minimized") {
                ctrl.root.restoreWindow(ht.address, targetWs)
                if (!restored) restored = wins[i]
            }
        }
        if (restored) restored.activate()
    }

    function hasMinimized(app) {
        return windowsOf(app).some(function (t) { return ctrl.isMinimized(t) })
    }

    function activate(app) {
        const wins = windowsOf(app)
        if (wins.length === 0) { launch(app); return }
        const minWin = wins.find(function (t) { return ctrl.isMinimized(t) })
        if (minWin) { focusWindow(minWin); return }
        if (wins.length === 1 && wins[0].activated && ctrl.onFloating) {
            minimizeApp(app)
            return
        }
        const i = wins.findIndex(function (t) { return t.activated })
        focusWindow(wins[(i + 1) % wins.length])
    }

    function quit(app) {
        for (const t of windowsOf(app)) t.close()
    }
}

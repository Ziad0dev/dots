pragma Singleton
pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/services/Hyprland.qml), GPL-3.0-or-later.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

Singleton {
    id: root
    signal stateChanged()
    readonly property QtObject toplevels: Hyprland.toplevels
    readonly property QtObject workspaces: Hyprland.workspaces
    readonly property QtObject monitors: Hyprland.monitors
    readonly property Toplevel activeToplevel: ToplevelManager.activeToplevel
    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property int focusedWorkspaceId: focusedWorkspace?.id ?? 1
    property real screenW: focusedMonitor ? focusedMonitor.width : 0
    property real screenH: focusedMonitor ? focusedMonitor.height : 0
    property real screenScale: focusedMonitor ? focusedMonitor.scale : 1

    component HyprWorkspaceRef: QtObject {
        property int id: 0
    }

    component HyprClient: QtObject {
        property string address: ""
        property bool floating: false
        property int focusHistoryID: 0
        property list<int> size: [0, 0]
        property HyprWorkspaceRef workspace: HyprWorkspaceRef {}
    }

    readonly property Component _clientFactory: Component { HyprClient {} }

    // parsed hyprctl data, defaults are empty
    property list<HyprClient> windowList: []
    property list<string> addresses: []
    property list<int> workspaceIds: []
    property string keyboardLayout: "?"

    // rise: whether a screen's desktop is out of sight: its workspace has a
    // fullscreen window, or any tiled one (floating ones leave most of it).
    // Desktop widgets and the visualizer stop drawing then, since a redraw
    // under windows still costs Hyprland a recomposite for nothing.
    function covered(screen) {
        const ws = screen ? Hyprland.monitorFor(screen)?.activeWorkspace ?? null : null;
        return !!ws && (ws.hasFullscreen || windowList.some(w => w.workspace?.id === ws.id && !w.floating));
    }

    // Dispatch a command to Hyprland.
    //
    // Hyprland 0.56+ replaced the legacy string dispatch API with a Lua one
    // (`hl.dsp.*` / `hl.get_active_monitor():set_workspace{...}`), so both
    // Quickshell's `Hyprland.dispatch("cmd args")` and `hyprctl dispatch cmd
    // args` fail with "expected a dispatcher". We translate the handful of
    // legacy dispatch strings this config uses into the new Lua form and run
    // them via `hyprctl eval`, so existing call sites keep working unchanged.
    function dispatch(request: string): void {
        const lua = translateDispatch(request)
        if (lua === "") {
            console.warn("Hyprland.dispatch: unmapped command:", request)
            return
        }
        Quickshell.execDetached(["hyprctl", "eval", lua])
    }

    function luaQuote(s: string): string {
        return '"' + String(s)
            .replace(/\\/g, "\\\\")
            .replace(/"/g, '\\"')
            .replace(/\n/g, "\\n")
            .replace(/\r/g, "\\r")
            .replace(/\0/g, "\\0") + '"'
    }

    function _isInt(s): bool {
        return typeof s === "string" && /^-?\d+$/.test(s)
    }

    function _isWinSel(s): bool {
        return typeof s === "string" && /^(address:0x[0-9a-fA-F]+|pid:\d+|class:[^\0\r\n]+|title:[^\0\r\n]+|activewindow|floating|tiled)$/.test(s)
    }

    function _translateMove(arg, silent: bool): string {
        if (!arg) return ""
        const comma = arg.indexOf(",")
        if (comma < 1) return ""
        const wsRaw = arg.slice(0, comma)
        const winSel = arg.slice(comma + 1)
        if (!_isWinSel(winSel)) return ""
        const ws = _isInt(wsRaw) ? wsRaw : luaQuote(wsRaw)
        const opt = silent ? ", silent=true" : ""
        return 'hl.dispatch(hl.dsp.window.move({workspace=' + ws + opt + ', window=' + luaQuote(winSel) + '}))'
    }

    function _translateWindowCmd(cmd: string, arg): string {
        if (cmd === "focuswindow")
            return _isWinSel(arg) ? 'hl.dispatch(hl.dsp.focus({window=' + luaQuote(arg) + '}))' : ""
        if (cmd === "closewindow")
            return _isWinSel(arg) ? 'hl.dispatch(hl.dsp.window.close({window=' + luaQuote(arg) + '}))' : ""
        if (cmd === "alterzorder") {
            const mode = arg || "top"
            return (mode === "top" || mode === "bottom") ? 'hl.dispatch(hl.dsp.window.alter_zorder({mode=' + luaQuote(mode) + '}))' : ""
        }
        return ""
    }

    function _translateMiscCmd(cmd: string, parts): string {
        if (cmd === "workspace") {
            if (!parts[1]) return ""
            // rise: set_workspace({workspace=…}) is rejected on 0.56 (it wants a
            // selector); focus({ workspace = … }) is what hyprland.lua binds use
            const ws = _isInt(parts[1]) ? parts[1] : luaQuote(parts[1])
            return 'hl.dispatch(hl.dsp.focus({workspace=' + ws + '}))'
        }
        if (cmd === "togglespecialworkspace") {
            return parts.length > 1
                ? 'hl.dispatch(hl.dsp.workspace.toggle_special({name=' + luaQuote(parts[1]) + '}))'
                : 'hl.dispatch(hl.dsp.workspace.toggle_special({}))'
        }
        if (cmd === "movecursor" && _isInt(parts[1]) && _isInt(parts[2]))
            return 'hl.dispatch(hl.dsp.cursor.move({x=' + parts[1] + ', y=' + parts[2] + '}))'
        return ""
    }

    // Map a legacy `dispatch` string to Hyprland's new Lua API. Returns "" if
    // the command is not handled or its arguments fail validation.
    function translateDispatch(request: string): string {
        const parts = request.trim().split(/\s+/)
        const cmd = parts[0]
        if (cmd === "movetoworkspacesilent") return _translateMove(parts[1], true)
        if (cmd === "movetoworkspace") return _translateMove(parts[1], false)
        const winLua = _translateWindowCmd(cmd, parts[1])
        if (winLua !== "") return winLua
        return _translateMiscCmd(cmd, parts)
    }

    // switch workspace safely
    function changeWorkspace(targetWorkspaceId) {
        root.dispatch("workspace " + targetWorkspaceId)
    }

    // find most recently focused window in a workspace
    function focusedWindowForWorkspace(workspaceId) {
        const wsWindows = root.windowList.filter(w => w.workspace.id === workspaceId)
        if (wsWindows.length === 0) return null
        return wsWindows.reduce((best, win) => {
            const bestFocus = best ? best.focusHistoryID : Infinity
            const winFocus = win ? win.focusHistoryID : Infinity
            return winFocus < bestFocus ? win : best
        }, null)
    }

    // check if a workspace has any windows
    function isWorkspaceOccupied(id: int): bool {
        return Hyprland.workspaces.values.find(w => w?.id === id)?.lastIpcObject.windows > 0 || false
    }

    // update all hyprctl processes
    function updateAll() {
        getClients.running = true
        getWorkspaces.running = true
    }

    function _clientArea(win): real {
        if (!win || !win.size || win.size.length < 2) return 0
        return win.size[0] * win.size[1]
    }

    // largest window in a workspace
    function biggestWindowForWorkspace(workspaceId) {
        const windowsInThisWorkspace = root.windowList.filter(w => w.workspace.id === workspaceId)
        return windowsInThisWorkspace.reduce((maxWin, win) => {
            return _clientArea(win) > _clientArea(maxWin) ? win : maxWin
        }, null)
    }

    // refresh keyboard layout
    function refreshKeyboardLayout() {
        hyprctlDevices.running = true
    }

    function _rebuildClients(rawList) {
        const prev = root.windowList
        const next = []
        const addrs = []
        for (let i = 0; i < rawList.length; i++) {
            const raw = rawList[i]
            const c = _clientFactory.createObject(root, {
                address: String(raw.address || ""),
                floating: !!raw.floating,
                focusHistoryID: raw.focusHistoryID || 0,
                size: raw.size ? [raw.size[0] || 0, raw.size[1] || 0] : [0, 0]
            })
            c.workspace.id = raw.workspace ? (raw.workspace.id || 0) : 0
            next.push(c)
            addrs.push(c.address)
        }
        root.windowList = next
        root.addresses = addrs
        for (let j = 0; j < prev.length; j++) prev[j].destroy()
    }

    // only create hyprctl processes if Hyprland is running
    Component.onCompleted: updateAll() // rise: keyboardLayout isn't read by anything here

    // process to get keyboard layout
    Process {
        id: hyprctlDevices
        running: false
        stdinEnabled: false
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const devices = JSON.parse(this.text)
                    const keyboard = devices.keyboards.find(k => k.main) || devices.keyboards[0]
                    root.keyboardLayout = keyboard?.active_keymap?.toUpperCase()?.slice(0, 2) ?? "?"
                } catch (err) {
                    console.error("Failed to parse keyboard layout:", err)
                    root.keyboardLayout = "?"
                }
            }
        }
    }

    Process {
        id: getClients
        running: false
        stdinEnabled: false
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._rebuildClients(JSON.parse(this.text))
                } catch (e) {
                    console.error("Failed to parse clients:", e)
                }
            }
        }
    }

    Process {
        id: getWorkspaces
        running: false
        stdinEnabled: false
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(this.text)
                    root.workspaceIds = list.map(ws => ws.id)
                } catch (e) { console.error("Failed to parse workspaces:", e) }
            }
        }
    }

    // rise: refresh only on the events that change windows or workspaces
    // (upstream ran five hyprctl queries on every event, focus and title
    // changes included), coalesced, and only the two queries anything here
    // reads: the clients (covered(), the switcher, video wallpapers) and the
    // workspaces. Layers, monitors and the active workspace weren't read;
    // Quickshell.Hyprland tracks the latter two itself.
    readonly property list<string> _refreshEvents: ["openwindow", "closewindow", "movewindow", "changefloatingmode", "fullscreen", "workspace", "createworkspace", "destroyworkspace", "moveworkspace", "renameworkspace", "focusedmon", "monitoradded", "monitorremoved", "pin"]

    Timer {
        id: refreshTimer
        interval: 60
        onTriggered: {
            getClients.running = true;
            getWorkspaces.running = true;
            root.stateChanged();
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (root._refreshEvents.indexOf(event.name) < 0)
                return;
            // Quickshell follows the focused monitor's workspace from the
            // `workspace` event, but a workspace shown on another monitor
            // (moveworkspace, a Lua set_workspace) only comes with create/
            // move/destroy events: re-read the monitors too, or their
            // activeWorkspace goes stale (covered() then hid the widgets).
            if (event.name.indexOf("workspace") >= 0 || event.name.indexOf("mon") >= 0) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
            }
            refreshTimer.restart();
        }
    }
}

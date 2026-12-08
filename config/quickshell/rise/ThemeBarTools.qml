pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Part of Theme: bar tools (workspace layouts, Tailscale, world clock, reminders, sudo, remote sessions).
ThemeTelemetry {
    id: theme

    readonly property string barToolsStateDir:
        (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/dots"

    // Workspace layouts
    property string wsLayoutDefault: "dwindle"
    property string wsLayoutsJson: "{}"
    readonly property int wsLayoutWorkspace: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0
    readonly property string wsLayoutCurrent: wsLayoutOf(wsLayoutWorkspace)
    readonly property list<string> wsLayoutModes: ["dwindle", "scrolling", "floating"]

    function _parseObj(raw: string): var {
        try { const p = JSON.parse(raw); return p && typeof p === "object" ? p : {} }
        catch (e) { return {} }
    }
    function _parseArr(raw: string): var {
        try { const p = JSON.parse(raw); return Array.isArray(p) ? p : [] }
        catch (e) { return [] }
    }

    function wsLayoutOf(id: int): string {
        const map = _parseObj(wsLayoutsJson)
        return (id >= 1 && map[String(id)]) ? String(map[String(id)]) : wsLayoutDefault
    }
    function wsLayoutLabel(mode: string): string {
        return mode === "scrolling" ? "Scrolling" : mode === "floating" ? "Floating" : "Tiling"
    }
    function wsLayoutIcon(mode: string): string {
        return mode === "scrolling" ? "view_column" : mode === "floating" ? "filter_none" : "view_quilt"
    }
    function wsLayoutArg(mode: string): string { return mode === "dwindle" ? "tiling" : mode }
    function setWsLayout(mode: string): void {
        if (wsLayoutWorkspace >= 1)
            Quickshell.execDetached(["dots-layout", "set", wsLayoutArg(mode), String(wsLayoutWorkspace)])
    }
    function setDefaultWsLayout(mode: string): void {
        Quickshell.execDetached(["dots-layout", "default", wsLayoutArg(mode)])
    }

    FileView {
        path: theme.barToolsStateDir + "/workspace-layouts"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const modes = {}
            let def = "dwindle"
            String(text()).split("\n").forEach(line => {
                const m = /^\s*(default|[1-9][0-9]*)\s*=\s*(dwindle|scrolling|floating)\s*$/.exec(line)
                if (!m) return
                if (m[1] === "default") def = m[2]
                else modes[m[1]] = m[2]
            })
            theme.wsLayoutDefault = def
            theme.wsLayoutsJson = JSON.stringify(modes)
        }
        onLoadFailed: { theme.wsLayoutDefault = "dwindle"; theme.wsLayoutsJson = "{}" }
    }

    // Tailscale
    property string tsStatusJson: "{}"
    property bool tsBusy: false
    property string tsError: ""
    property bool _tsWantUp: true
    readonly property string tsState: String(_parseObj(tsStatusJson).BackendState || "")
    readonly property bool tsAvailable: tsState !== ""
    readonly property bool tsUp: tsState === "Running"

    function tsSelfObj(): var { return _parseObj(tsStatusJson).Self || {} }
    function tsPeersList(): var {
        const map = _parseObj(tsStatusJson).Peer || {}
        const peers = []
        for (const k in map) peers.push(map[k])
        peers.sort((a, b) => !!a.Online !== !!b.Online ? (a.Online ? -1 : 1)
            : String(a.HostName || "").localeCompare(String(b.HostName || "")))
        return peers
    }
    function refreshTailscale(): void { if (!tsProc.running) tsProc.running = true }
    function setTailscale(up: bool): void {
        if (tsToggleProc.running) return
        tsBusy = true; _tsWantUp = up; tsError = ""
        tsToggleProc.command = ["systemctl", "start", up ? "tailscale-connect.service" : "tailscale-disconnect.service"]
        tsToggleProc.running = true
    }
    function tsName(node: var): string { return String((node && node.DNSName) || "").replace(/\.$/, "") }

    Process {
        id: tsProc
        stdinEnabled: false
        command: ["tailscale", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { theme.tsStatusJson = JSON.stringify(JSON.parse(this.text)) }
                catch (e) { theme.tsStatusJson = "{}" }
            }
        }
    }
    Process {
        id: tsToggleProc
        stdinEnabled: false
        onExited: code => {
            theme.tsBusy = false
            theme.tsError = code === 0 ? ""
                : "Tailscale " + (theme._tsWantUp ? "up" : "down") + " failed: journalctl -u tailscale-"
                  + (theme._tsWantUp ? "connect" : "disconnect")
            theme.refreshTailscale()
        }
    }
    Timer {
        interval: theme.isPanelOpen("tailscale") ? 5000 : 30000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: theme.refreshTailscale()
    }

    // World clock
    readonly property list<string> wcDefaultZones: ["America/Los_Angeles", "America/New_York", "Europe/London", "Asia/Tokyo"]
    property list<string> wcZones: []
    property string wcOffsetsJson: "{}"
    property string wcAddError: ""
    property list<string> _wcQueue: []
    property bool _wcRefreshAgain: false

    function wcOffsetFor(zone: string): int {
        const m = _parseObj(wcOffsetsJson)
        return m[zone] !== undefined ? Number(m[zone]) : 99999
    }

    FileView {
        id: wcFile
        path: theme.barToolsStateDir + "/worldclock"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const zones = String(text()).split("\n").map(s => s.trim()).filter(s => s !== "" && s[0] !== "#")
            theme.wcZones = zones
            theme.refreshZoneOffsets()
        }
        onLoadFailed: { theme.wcZones = theme.wcDefaultZones; theme.refreshZoneOffsets() }
    }
    function wcSave(zones: list<string>): void {
        wcZones = zones
        wcFile.setText(Array.from(zones).join("\n") + "\n")
        refreshZoneOffsets()
    }
    function wcAdd(zone: string): void {
        const z = String(zone || "").trim().replace(/ /g, "_")
        if (z === "" || wcZones.indexOf(z) >= 0 || _wcQueue.indexOf(z) >= 0) return
        wcAddError = ""
        const q = Array.from(_wcQueue); q.push(z); _wcQueue = q
        _wcCheckNext()
    }
    function _wcCheckNext(): void {
        if (wcCheckProc.running || _wcQueue.length === 0) return
        wcCheckProc.command = ["dots-bar-tools", "tz", _wcQueue[0]]
        wcCheckProc.running = true
    }
    function wcRemove(zone: string): void { wcSave(Array.from(wcZones).filter(z => z !== zone)) }
    function refreshZoneOffsets(): void {
        if (wcZones.length === 0) return
        if (wcTzProc.running) { _wcRefreshAgain = true; return }
        wcTzProc.command = ["dots-bar-tools", "tz"].concat(Array.from(wcZones))
        wcTzProc.running = true
    }
    function _wcMinutes(s: string): int {
        const m = /^([+-])(\d\d)(\d\d)$/.exec(s)
        if (!m) return 99999
        const v = parseInt(m[2], 10) * 60 + parseInt(m[3], 10)
        return m[1] === "-" ? -v : v
    }
    Process {
        id: wcTzProc
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: {
                const next = {}
                String(this.text).split("\n").forEach(line => {
                    const p = line.split(" "), mins = theme._wcMinutes(p[1] || "")
                    if (mins !== 99999) next[p[0]] = mins
                })
                theme.wcOffsetsJson = JSON.stringify(next)
            }
        }
        onExited: if (theme._wcRefreshAgain) { theme._wcRefreshAgain = false; theme.refreshZoneOffsets() }
    }
    Process {
        id: wcCheckProc
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: {
                const zone = theme._wcQueue[0]
                theme._wcQueue = Array.from(theme._wcQueue).slice(1)
                const p = String(this.text).trim().split(" ")
                if (theme._wcMinutes(p[1] || "") === 99999)
                    theme.wcAddError = "Unknown zone: " + zone + " (e.g. Asia/Kolkata)"
                else if (theme.wcZones.indexOf(zone) < 0)
                    theme.wcSave(Array.from(theme.wcZones).concat([zone]))
            }
        }
        onExited: theme._wcCheckNext()
    }
    Timer {
        id: wcHourly
        running: true
        interval: 1800000 - Date.now() % 1800000 + 5000
        onTriggered: { theme.refreshZoneOffsets(); interval = 1800000 - Date.now() % 1800000 + 5000; restart() }
    }

    // Reminders
    property string remindersJson: "[]"
    readonly property int remindersCount: _parseArr(remindersJson).length
    function remindersList(): var { return _parseArr(remindersJson) }
    function refreshReminders(): void { if (!remListProc.running) remListProc.running = true }
    function addReminder(seconds: real, text: string): void {
        Quickshell.execDetached(["dots-bar-tools", "remind", "add", String(Math.round(seconds)), String(text || "")])
        remRefreshSoon.restart()
    }
    function cancelReminder(unit: string): void {
        Quickshell.execDetached(["dots-bar-tools", "remind", "cancel", String(unit)])
        remRefreshSoon.restart()
    }
    Timer { id: remRefreshSoon; interval: 700; onTriggered: theme.refreshReminders() }
    Process {
        id: remListProc
        stdinEnabled: false
        command: ["dots-bar-tools", "remind", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { theme.remindersJson = JSON.stringify(JSON.parse(this.text) || []) } catch (e) {}
            }
        }
    }
    Timer {
        interval: theme.remindersCount > 0 || theme.isPanelOpen("reminder") ? 10000 : 60000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: theme.refreshReminders()
    }

    // Cached sudo
    readonly property int sudoTimeoutMin: 5
    property double sudoLastMs: 0
    property double _sudoForgotMs: 0
    property double sudoNowMs: Date.now()
    readonly property bool sudoCached: sudoLastMs > 0 && sudoNowMs - sudoLastMs < sudoTimeoutMin * 60000
    readonly property string sudoUser: Quickshell.env("USER") || ""
    function forgetSudo(): void {
        Quickshell.execDetached(["sudo", "-K"])
        sudoLastMs = 0; _sudoForgotMs = Date.now()
    }
    Process {
        id: sudoWatch
        stdinEnabled: false
        command: ["journalctl", "--follow", "--output=json", "--identifier=sudo",
                  "--since=-" + (theme.sudoTimeoutMin + 1) + "min"]
        running: theme.sudoUser !== ""
        stdout: SplitParser {
            onRead: line => {
                let e
                try { e = JSON.parse(line) } catch (err) { return }
                const msg = typeof e.MESSAGE === "string" ? e.MESSAGE : ""
                const m = /session opened for user \S+ by ([^\s(]+)\(uid=\d+\)/.exec(msg)
                if (!m || m[1] !== theme.sudoUser) return
                const ms = Math.floor(parseInt(e.__REALTIME_TIMESTAMP, 10) / 1000)
                if (ms > theme.sudoLastMs && ms > theme._sudoForgotMs) theme.sudoLastMs = ms
                theme.sudoNowMs = Date.now()
            }
        }
        onExited: sudoRewatch.restart()
    }
    Timer { id: sudoRewatch; interval: 30000; onTriggered: sudoWatch.running = true }
    Timer { interval: 10000; running: theme.sudoLastMs > 0; repeat: true; onTriggered: theme.sudoNowMs = Date.now() }

    // Remote sessions
    property string remoteSessionsJson: "[]"
    readonly property int remoteSessionsCount: _parseArr(remoteSessionsJson).length
    function remoteSessionsList(): var { return _parseArr(remoteSessionsJson) }
    Process {
        id: remoteProc
        stdinEnabled: false
        command: ["dots-bar-tools", "remote"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                String(this.text).split("\n").forEach(line => {
                    const p = line.trim().split(" ")
                    if (p.length >= 3) out.push({ user: p[0], host: p[1], service: p[2] })
                })
                theme.remoteSessionsJson = JSON.stringify(out)
            }
        }
    }
    Timer {
        interval: 15000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!remoteProc.running) remoteProc.running = true
    }
}

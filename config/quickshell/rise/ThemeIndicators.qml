pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Part of Theme: centralized status indicators (stay-awake, DND, recording, voxtype, capslock, NM).
ShellConfig {
    id: theme

    property bool stayAwake: false
    readonly property bool hypridleAwake: stayAwake
    property bool _idleBackendChecked: false
    property bool _idleNixOSShellBackend: false
    property bool _idleNixOSShellSystem: false
    property bool _dotsBackendReprobePending: false
    property int _dotsBackendRetryIndex: 0
    readonly property list<int> _dotsBackendRetryDelays: [2000, 5000, 15000]
    readonly property string dotsShellConfigPath: Quickshell.env("HOME") + "/.local/state/dots/shell/shell.json"
    readonly property string idleStatePath: Quickshell.env("HOME") + "/.local/state/dots/indicators/stay-awake"
    readonly property string voxPhasePath: Quickshell.env("HOME") + "/.local/state/dots/voxtype/phase"
    property bool notifSilenced: false
    property bool capsLockOn: false

    function fileUrl(path: string): string {
        if (!path) return ""
        return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
    }

    Process {
        running: true
        stdinEnabled: false
        command: ["bash", "-c",
            "p=$PPID; exec {t}<> <(:); last=; while kill -0 $p 2>/dev/null; do on=0; " +
            "for f in /sys/class/leds/*::capslock/brightness; do [ -r \"$f\" ] || continue; read -r v < \"$f\" && [ \"$v\" != 0 ] && on=1; done; " +
            "[ \"$on\" != \"$last\" ] && echo $on && last=$on; read -t 0.25 -u $t; done"]
        stdout: SplitParser { onRead: line => { theme.capsLockOn = line.trim() === "1" } }
    }

    property bool _notifBackendChecked: false
    property bool _notifNixOSShellBackend: false
    property bool _notifNixOSShellSystem: false
    readonly property string notificationsStatePath: Quickshell.env("HOME") + "/.local/state/dots/notifications.json"
    property bool screenRecording: false
    property int screenRecordingElapsed: 0
    property string _screenRecordingPid: ""
    property string _screenRecordingElapsedProbePid: ""
    property int _screenRecordingBaseElapsed: 0
    property real _screenRecordingBaseMs: 0
    readonly property string screenRecordingStatePath: Quickshell.env("HOME") + "/.local/state/dots/indicators/screenrecord"
    property bool _recordingRefreshPending: false
    property string voxState: "idle"
    property string voxHint: ""
    property bool voxAvailable: true
    readonly property bool _statusPollingWanted: modStatus
    readonly property bool _voxActive: voxState === "recording" || voxState === "transcribing"

    function refreshIdleStatus(): void {
        if (!_idleBackendChecked) return
        if (_idleNixOSShellSystem) { idleStateFile.reload(); return }
        if (!idleProc.running) idleProc.running = true
    }
    function refreshStatusIndicators(): void { refreshIdleStatus(); refreshNotificationStatus() }
    function reprobeNixOSShellBackends(): void {
        if (idleBackendProc.running || notifBackendProc.running) { _dotsBackendReprobePending = true; return }
        _dotsBackendReprobePending = false
        idleBackendProc.running = true; notifBackendProc.running = true
    }
    function finishNixOSBackendReprobe(): void {
        if (idleBackendProc.running || notifBackendProc.running) return
        if (_dotsBackendReprobePending) { dotsBackendProbeDebounce.restart(); return }
        scheduleNixOSBackendRetry()
    }
    function dotsBackendRetryNeeded(): bool {
        return (_idleNixOSShellSystem && !_idleNixOSShellBackend) || (_notifNixOSShellSystem && !_notifNixOSShellBackend)
    }
    function scheduleNixOSBackendRetry(): void {
        if (!dotsBackendRetryNeeded()) { dotsBackendRetryTimer.stop(); _dotsBackendRetryIndex = 0; return }
        if (dotsBackendConfirmTimer.running || dotsBackendRetryTimer.running || _dotsBackendRetryIndex >= _dotsBackendRetryDelays.length) return
        dotsBackendRetryTimer.interval = _dotsBackendRetryDelays[_dotsBackendRetryIndex]
        _dotsBackendRetryIndex++
        dotsBackendRetryTimer.restart()
    }
    function resetNixOSBackendProbes(): void {
        dotsBackendRetryTimer.stop(); _dotsBackendRetryIndex = 0
        dotsBackendProbeDebounce.restart(); dotsBackendConfirmTimer.restart()
    }
    function parseNotificationsState(text: string): void {
        try { notifSilenced = JSON.parse(String(text || "{}")).dnd === true }
        catch (e) { notifSilenced = false }
    }
    function refreshNotificationStatus(): void {
        if (!_notifBackendChecked) return
        if (_notifNixOSShellSystem) { notificationsStateFile.reload(); return }
        if (!dndProc.running) dndProc.running = true
    }
    function refreshRecordingStatus(): void {
        if (recordingPidProc.running) { _recordingRefreshPending = true; return }
        recordingPidProc.running = true
    }
    function reconcileSlowStatusIndicators(): void { refreshRecordingStatus() }

    function setScreenRecordingPid(pid: string): void {
        const clean = String(pid || "").trim()
        if (clean === _screenRecordingPid) return
        _screenRecordingPid = clean
        if (clean === "") {
            screenRecording = false; screenRecordingElapsed = 0
            _screenRecordingBaseElapsed = 0; _screenRecordingBaseMs = 0; _screenRecordingElapsedProbePid = ""
            return
        }
        screenRecording = true; screenRecordingElapsed = 0
        _screenRecordingBaseElapsed = 0; _screenRecordingBaseMs = Date.now(); _screenRecordingElapsedProbePid = clean
        recordingElapsedProc.command = ["ps", "-o", "etimes=", "-p", clean]
        recordingElapsedProc.running = false; recordingElapsedProc.running = true
    }
    function updateScreenRecordingElapsed(): void {
        if (screenRecording && _screenRecordingBaseMs > 0)
            screenRecordingElapsed = _screenRecordingBaseElapsed + Math.floor((Date.now() - _screenRecordingBaseMs) / 1000)
    }
    function refreshVoxtypeStatus(): void {
        if ((!voxAvailable && !modStatus) || voxProc.running) return
        voxProc.running = true
    }

    Process {
        id: idleBackendProc
        stdinEnabled: false
        command: ["bash", "-c", "root=${DOTS_SHELL_PATH:-/usr/share/dots}; [[ -f $root/shell/plugins/services/idle/manifest.json ]] || exit 2; command -v dots-shell >/dev/null 2>&1 && DOTS_SHELL_PATH=$root dots-shell idle status >/dev/null 2>&1"]
        running: true
        onExited: code => {
            theme._idleNixOSShellSystem = code !== 2
            theme._idleNixOSShellBackend = code === 0
            theme._idleBackendChecked = true
            theme.refreshIdleStatus(); theme.finishNixOSBackendReprobe()
        }
    }

    FileView {
        id: voxPhaseFile
        path: theme.voxPhasePath; watchChanges: true; printErrors: false
        onFileChanged: voxPhaseFile.reload()
        onLoaded: {
            const p = voxPhaseFile.text().trim()
            if ((p !== "recording" && p !== "transcribing" && p !== "idle") || p === theme.voxState) return
            theme.voxState = p; theme.voxAvailable = true; theme.refreshVoxtypeStatus()
        }
    }
    FileView {
        id: idleStateFile
        path: theme.idleStatePath; watchChanges: theme._idleNixOSShellSystem; printErrors: false
        onFileChanged: idleStateFile.reload()
        onLoaded: if (theme._idleNixOSShellSystem) theme.stayAwake = true
        onLoadFailed: if (theme._idleNixOSShellSystem) theme.stayAwake = false
    }

    Process {
        id: notifBackendProc
        stdinEnabled: false
        command: ["bash", "-c", "root=${DOTS_SHELL_PATH:-/usr/share/dots}; [[ -f $root/shell/plugins/notifications/manifest.json ]] || exit 2; command -v dots-shell >/dev/null 2>&1 && DOTS_SHELL_PATH=$root dots-shell notifications ping 2>/dev/null | grep -Fxq ok"]
        running: true
        onExited: code => {
            theme._notifNixOSShellSystem = code !== 2
            theme._notifNixOSShellBackend = code === 0
            theme._notifBackendChecked = true
            theme.refreshNotificationStatus(); theme.finishNixOSBackendReprobe()
        }
    }
    FileView {
        id: notificationsStateFile
        path: theme.notificationsStatePath; watchChanges: theme._notifNixOSShellSystem; printErrors: false
        onFileChanged: notificationsStateFile.reload()
        onLoaded: if (theme._notifNixOSShellSystem) theme.parseNotificationsState(notificationsStateFile.text())
        onLoadFailed: if (theme._notifNixOSShellSystem) theme.notifSilenced = false
    }

    Timer { id: dotsBackendProbeDebounce; interval: 250; repeat: false; onTriggered: theme.reprobeNixOSShellBackends() }
    Timer { id: dotsBackendRetryTimer; repeat: false; onTriggered: theme.reprobeNixOSShellBackends() }
    Timer { id: dotsBackendConfirmTimer; interval: 2000; repeat: false; onTriggered: { theme._dotsBackendRetryIndex = Math.max(1, theme._dotsBackendRetryIndex); theme.reprobeNixOSShellBackends() } }
    FileView { id: dotsShellConfigFile; path: theme.dotsShellConfigPath; watchChanges: true; printErrors: false; onFileChanged: { dotsShellConfigFile.reload(); theme.resetNixOSBackendProbes() } }

    Process { id: idleProc; stdinEnabled: false; command: ["pgrep", "-x", "hypridle"]; running: false; onExited: code => { if (!theme._idleNixOSShellSystem) theme.stayAwake = code !== 0 } }
    Process {
        id: dndProc; stdinEnabled: false
        command: ["bash", "-c", "grep -q '\"dnd\":true' ~/.local/state/dots/notifications.json 2>/dev/null && echo do-not-disturb || echo default"]
        onExited: code => { if (code !== 0 && !theme._notifNixOSShellSystem) theme.notifSilenced = false }
        stdout: StdioCollector { onStreamFinished: if (!theme._notifNixOSShellSystem) theme.notifSilenced = this.text.indexOf("do-not-disturb") >= 0 }
    }
    Process {
        id: recordingPidProc; stdinEnabled: false
        command: ["bash", "-c", "systemctl --user show dots-gsr.service -p MainPID --value 2>/dev/null | grep -qxE '[1-9][0-9]*' && systemctl --user show dots-gsr.service -p MainPID --value || exit 1"]
        onExited: code => {
            if (code !== 0) theme.setScreenRecordingPid("")
            if (theme._recordingRefreshPending) { theme._recordingRefreshPending = false; theme.refreshRecordingStatus() }
        }
        stdout: StdioCollector { onStreamFinished: theme.setScreenRecordingPid(this.text.trim().split(/\s+/)[0] || "") }
    }
    FileView {
        id: screenRecordingStateFile; path: theme.screenRecordingStatePath; watchChanges: true; printErrors: false
        onFileChanged: { screenRecordingStateFile.reload(); theme.refreshRecordingStatus() }
        onLoaded: theme.refreshRecordingStatus(); onLoadFailed: theme.refreshRecordingStatus()
    }
    Process {
        id: recordingElapsedProc; stdinEnabled: false; command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (theme._screenRecordingElapsedProbePid !== theme._screenRecordingPid) return
                const elapsed = parseInt(this.text.trim())
                theme._screenRecordingBaseElapsed = isNaN(elapsed) ? 0 : Math.max(0, elapsed)
                theme._screenRecordingBaseMs = Date.now(); theme.updateScreenRecordingElapsed()
            }
        }
    }
    Process {
        id: voxProc; stdinEnabled: false
        command: ["bash", "-c", "if command -v voxtype >/dev/null 2>&1; then timeout 1 voxtype status --extended --format json 2>/dev/null | jq -r '[(.class // .alt // \"idle\"), ((.tooltip // \"\") | split(\"\\n\")[0])] | @tsv' 2>/dev/null; else echo 'MISSING'; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("\t")
                if (parts[0] === "MISSING") { theme.voxAvailable = false; theme.voxState = "idle"; theme.voxHint = ""; return }
                theme.voxAvailable = true; theme.voxState = parts[0] || "idle"; theme.voxHint = parts[1] || ""
            }
        }
    }

    Timer { interval: 1500; running: theme._statusPollingWanted; repeat: true; triggeredOnStart: true; onTriggered: theme.refreshStatusIndicators() }
    Timer { interval: 45000; running: theme._statusPollingWanted; repeat: true; triggeredOnStart: true; onTriggered: theme.reconcileSlowStatusIndicators() }
    Timer { interval: 1000; running: theme.screenRecording; repeat: true; triggeredOnStart: true; onTriggered: theme.updateScreenRecordingElapsed() }
    Timer { interval: theme._voxActive ? 1000 : (theme.voxAvailable ? 10000 : 60000); running: theme._statusPollingWanted; repeat: true; triggeredOnStart: true; onTriggered: theme.refreshVoxtypeStatus() }

    readonly property bool hasBattery: UPower.displayDevice !== null && UPower.displayDevice.isLaptopBattery
    property bool useNM: false
    Process {
        stdinEnabled: false; running: true
        command: ["bash", "-c", "systemctl is-active --quiet NetworkManager && echo 1 || echo 0"]
        stdout: StdioCollector { onStreamFinished: theme.useNM = this.text.trim() === "1" }
    }
    readonly property string launchWifiCmd: "if systemctl is-active --quiet NetworkManager 2>/dev/null; then dots-launch-or-focus-tui nmtui; else dots-launch-wifi; fi"
    readonly property string launchBtCmd: "if command -v dots-launch-bluetooth >/dev/null 2>&1; then exec dots-launch-bluetooth; elif command -v dots-launch-or-focus-tui >/dev/null 2>&1; then exec dots-launch-or-focus-tui bluetui; fi"
}

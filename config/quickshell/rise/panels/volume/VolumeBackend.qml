pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../../modules"

Item {
    id: backend
    property bool panelOpen: false
    property bool panelVisible: false

    AudioData { id: audio }
    readonly property int volume: audio.volume
    readonly property bool muted: audio.muted
    property bool micMuted: false
    property real micLevel: 0
    property bool notifyMicAfterRefresh: false
    property bool micRefreshPending: false
    readonly property real micNoiseFloorDb: -55
    readonly property bool micMeterAvailable: micPeakLoader.status === Loader.Ready && micPeakLoader.item !== null
    readonly property real micPeakValue: micMeterAvailable ? micPeakLoader.item.peak : 0

    property string defaultSink: ""
    property string appsRaw: ""
    property string sinksRaw: ""
    property bool audioErrorNotified: false

    readonly property alias appsModel: appsModel
    readonly property alias sinksModel: sinksModel

    ListModel { id: appsModel }
    ListModel { id: sinksModel }

    readonly property string outputMuteCommand:
        "(command -v dots-swayosd-client >/dev/null 2>&1 && dots-swayosd-client --output-volume mute-toggle) || " +
        "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle || pamixer -t"

    readonly property string micMuteCommand:
        "if command -v dots-audio-input-mute >/dev/null 2>&1; then " +
        "dots-audio-input-mute; " +
        "else wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle || pamixer --default-source -t; fi"

    Loader {
        id: micPeakLoader
        active: true
        source: "../MicrophonePeakMonitor.qml"
        onLoaded: {
            item.panelOpen = Qt.binding(function() { return backend.panelOpen })
            item.muted = Qt.binding(function() { return backend.micMuted })
        }
    }

    function peakToMeter(peak: real): real {
        if (!isFinite(peak) || peak <= 0)
            return 0
        const amplitude = peak * peak * peak
        const db = 20 * Math.log(amplitude) / Math.LN10
        if (db <= micNoiseFloorDb)
            return 0
        return Math.max(0, Math.min(1, (db - micNoiseFloorDb) / -micNoiseFloorDb))
    }

    FrameAnimation {
        running: backend.panelOpen && backend.micMeterAvailable
        onTriggered: {
            const sample = backend.micMuted ? 0 : backend.peakToMeter(backend.micPeakValue)
            const fall = Math.pow(0.78, Math.min(frameTime, 0.1) / 0.045)
            backend.micLevel = sample >= backend.micLevel
                ? sample : Math.max(sample, backend.micLevel * fall)
        }
        onRunningChanged: if (!running) backend.micLevel = 0
    }

    function runArgs(args: list<string>, refreshAfter: bool): void {
        actProc.running = false
        actProc.refreshAfterExit = refreshAfter
        actProc.command = args
        actProc.running = true
    }

    function notifyAudioError(action: string, exitCode: int): void {
        if (exitCode === 0 || audioErrorNotified)
            return
        audioErrorNotified = true
        Quickshell.execDetached(["notify-send", "-a", "QS-Shell", "Audio command failed",
            action + " failed; audio backend unavailable."])
    }

    function notifyMicState(): void {
        const title = micMuted ? "Microphone muted" : "Microphone active"
        const body = micMuted ? "Input has been disabled" : "Input is ready"
        Quickshell.execDetached(["notify-send", "-a", "Audio",
            "-h", "string:x-canonical-private-synchronous:qs-microphone", title, body])
    }

    function parseMicMuteState(raw: string): int {
        const match = String(raw || "").trim().match(/^Mute:\s*(yes|no)$/i)
        if (!match)
            return -1
        return match[1].toLowerCase() === "yes" ? 1 : 0
    }

    function refreshMicState(notifyAfter: bool): void {
        if (notifyAfter)
            notifyMicAfterRefresh = true
        if (micData.running) {
            micRefreshPending = true
            return
        }
        micData.running = true
    }

    function toggleOutputMute(): void {
        if (!muteRunner.running)
            muteRunner.running = true
    }

    function toggleMicMute(): void {
        if (!micMuteRunner.running)
            micMuteRunner.running = true
    }

    function toggleAppMute(idx: int): void {
        runArgs(["pactl", "set-sink-input-mute", String(idx), "toggle"], true)
    }

    function setAppVolume(idx: int, vol: int): void {
        runArgs(["pactl", "set-sink-input-volume", String(idx), String(vol) + "%"], false)
    }

    function setDefaultSink(sinkIndex: int, sinkName: string): void {
        if (!sinkName)
            return
        const nodeId = sinkIndex >= 0 ? String(sinkIndex) : ""
        defaultSink = sinkName
        runArgs([
            "bash", "-c",
            "node=\"$1\"; sink=\"$2\"; " +
            "[ -n \"$node\" ] && timeout 2 wpctl set-default \"$node\" 2>/dev/null || true; " +
            "timeout 2 pactl set-default-sink \"$sink\" 2>/dev/null || true; " +
            "timeout 2 pactl list short sink-inputs 2>/dev/null | awk '{ print $1 }' | while read -r inp; do " +
            "  [ -n \"$inp\" ] && timeout 2 pactl move-sink-input \"$inp\" \"$sink\" 2>/dev/null || true; " +
            "done",
            "_", nodeId, sinkName
        ], true)
    }

    function refreshAll(): void {
        audio.refresh()
        appsProc.running = false
        appsProc.running = true
        sinksProc.running = false
        sinksProc.running = true
        defSinkProc.running = false
        defSinkProc.running = true
        refreshMicState(false)
    }

    function parseApps(raw: string): void {
        if (raw === appsRaw)
            return
        appsRaw = raw
        appsModel.clear()
        try {
            const j = JSON.parse(raw)
            for (let i = 0; i < j.length; i++)
                appendApp(j[i])
        } catch (e) {}
    }

    function appendApp(s: QtObject): void {
        const p = s.properties || {}
        const nm = p["application.name"] || p["media.name"] || p["application.process.binary"] || "App"
        const vk = Object.keys(s.volume || {})
        const vp = vk.length ? String(s.volume[vk[0]].value_percent) : "0%"
        appsModel.append({
            idx: Number(s.index || 0),
            name: String(nm),
            vol: parseInt(vp.replace("%", ""), 10) || 0,
            muted: Boolean(s.mute)
        })
    }

    function parseSinks(raw: string): void {
        if (raw === sinksRaw)
            return
        sinksRaw = raw
        sinksModel.clear()
        try {
            const j = JSON.parse(raw)
            for (let i = 0; i < j.length; i++)
                appendSink(j[i])
        } catch (e) {}
    }

    function appendSink(s: QtObject): void {
        let d = s.description
        if (!d || d === "(null)") {
            const p = s.properties || {}
            d = p["device.description"] || p["alsa.card_name"] || s.name
        }
        sinksModel.append({
            sinkIndex: Number(s.index || 0),
            name: String(s.name || ""),
            desc: String(d || "")
        })
    }

    function handleMicDataExit(code: int, raw: string): void {
        const state = parseMicMuteState(raw)
        const rerun = micRefreshPending
        micRefreshPending = false
        if (rerun) {
            Qt.callLater(function() { backend.refreshMicState(false) })
            return
        }
        const pending = notifyMicAfterRefresh
        notifyMicAfterRefresh = false
        if (code !== 0 || state < 0) {
            notifyAudioError("Read mic state", code !== 0 ? code : 1)
            return
        }
        micMuted = state === 1
        if (pending)
            notifyMicState()
    }

    Process {
        id: muteRunner
        stdinEnabled: false
        command: ["bash", "-c", backend.outputMuteCommand]
        onExited: (code) => {
            backend.notifyAudioError("Mute volume", code)
            audio.refresh()
        }
    }

    Process {
        id: micMuteRunner
        stdinEnabled: false
        command: ["bash", "-c", backend.micMuteCommand]
        onExited: (code) => {
            backend.notifyAudioError("Mute mic", code)
            backend.refreshMicState(code === 0)
        }
    }

    Process {
        id: actProc
        stdinEnabled: false
        property bool refreshAfterExit: false
        onExited: {
            if (refreshAfterExit) {
                refreshAfterExit = false
                backend.refreshAll()
            }
        }
    }

    Process {
        id: micData
        stdinEnabled: false
        command: ["env", "LC_ALL=C", "pactl", "get-source-mute", "@DEFAULT_SOURCE@"]
        stdout: StdioCollector { id: micDataOut }
        onExited: (code) => backend.handleMicDataExit(code, micDataOut.text)
    }

    Process {
        id: appsProc
        stdinEnabled: false
        command: ["pactl", "-f", "json", "list", "sink-inputs"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: backend.parseApps(String(this.text || "[]"))
        }
    }

    Process {
        id: sinksProc
        stdinEnabled: false
        command: ["pactl", "-f", "json", "list", "sinks"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: backend.parseSinks(String(this.text || "[]"))
        }
    }

    Process {
        id: defSinkProc
        stdinEnabled: false
        command: ["pactl", "get-default-sink"]
        stdout: StdioCollector {
            onStreamFinished: backend.defaultSink = String(this.text || "").trim()
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: backend.panelVisible
        onTriggered: {
            appsProc.running = false
            appsProc.running = true
            defSinkProc.running = false
            defSinkProc.running = true
        }
    }
}

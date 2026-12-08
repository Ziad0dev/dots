pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io

Item {
    id: store
    property string weeklyTitle: ""
    property bool loadedOnce: false
    readonly property bool picking: picksRefresh.running
    readonly property bool checking: refreshProc.running
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")

    readonly property alias weeklyModel: weeklyModel
    readonly property alias missingModel: missingModel
    readonly property alias picksModel: picksModel
    readonly property alias releasesModel: releasesModel

    ListModel { id: weeklyModel }
    ListModel { id: missingModel }
    ListModel { id: picksModel }
    ListModel { id: releasesModel }

    function refreshAll(): void {
        lastProc.running = true
        refreshProc.running = true
        picksLast.running = true
        picksRefresh.running = true
        missingProc.running = true
        weeklyProc.running = true
    }

    function validId(v: string): bool {
        return /^(?:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|\d+)$/i.test(String(v || ""))
    }

    function parseWeekly(raw: string): void {
        try {
            const d = JSON.parse(raw)
            if (!d || !Array.isArray(d.tracks))
                return
            weeklyTitle = String(d.title || "")
            weeklyModel.clear()
            const limit = Math.min(15, d.tracks.length)
            for (let i = 0; i < limit; i++) {
                const t = d.tracks[i]
                weeklyModel.append({
                    mbid: String(t.mbid || ""),
                    title: String(t.title || ""),
                    artist: String(t.artist || ""),
                    owned: Boolean(t.owned)
                })
            }
        } catch (e) {}
    }

    function parseMissing(raw: string): void {
        try {
            const d = JSON.parse(raw)
            if (!Array.isArray(d))
                return
            missingModel.clear()
            for (let i = 0; i < d.length; i++) {
                const m = d[i]
                missingModel.append({
                    artist: String(m.artist || ""),
                    album: String(m.album || ""),
                    why: String(m.why || ""),
                    bandcamp: String(m.bandcamp || ""),
                    qobuz: String(m.qobuz || "")
                })
            }
        } catch (e) {}
    }

    function parsePicks(raw: string): void {
        try {
            const d = JSON.parse(raw)
            if (!Array.isArray(d))
                return
            picksModel.clear()
            const limit = Math.min(12, d.length)
            for (let i = 0; i < limit; i++) {
                const p = d[i]
                picksModel.append({
                    name: String(p.name || ""),
                    mbid: String(p.mbid || ""),
                    becauseText: Array.isArray(p.because) ? p.because.join(", ") : ""
                })
            }
        } catch (e) {}
    }

    function parseReleases(raw: string): void {
        try {
            const d = JSON.parse(raw)
            if (!Array.isArray(d))
                return
            releasesModel.clear()
            for (let i = 0; i < d.length; i++) {
                const r = d[i]
                releasesModel.append({
                    artist: String(r.artist || ""),
                    title: String(r.title || ""),
                    date: String(r.date || ""),
                    releaseType: String(r.type || ""),
                    releaseId: String(r.id || "")
                })
            }
            loadedOnce = true
        } catch (e) {}
    }

    Process {
        id: weeklyProc
        stdinEnabled: false
        command: ["music-scout", "weekly", "--json"]
        stdout: StdioCollector { onStreamFinished: store.parseWeekly(this.text) }
    }

    Process {
        id: missingProc
        stdinEnabled: false
        command: ["music-scout", "missing", "--json", "--limit", "10"]
        stdout: StdioCollector { onStreamFinished: store.parseMissing(this.text) }
    }

    Process {
        id: picksLast
        stdinEnabled: false
        command: ["music-scout", "foryou", "--json", "--last"]
        stdout: StdioCollector { onStreamFinished: store.parsePicks(this.text) }
    }

    Process {
        id: picksRefresh
        stdinEnabled: false
        command: ["music-scout", "foryou", "--json", "--limit", "12"]
        stdout: StdioCollector { onStreamFinished: store.parsePicks(this.text) }
    }

    Process {
        id: lastProc
        stdinEnabled: false
        command: ["music-scout", "new", "--json", "--last"]
        stdout: StdioCollector { onStreamFinished: store.parseReleases(this.text) }
    }

    Process {
        id: refreshProc
        stdinEnabled: false
        command: ["music-scout", "new", "--json"]
        stdout: StdioCollector { onStreamFinished: store.parseReleases(this.text) }
    }
}

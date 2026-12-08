pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Part of Theme: AI usage telemetry (Claude Code OAuth + Antigravity / Google Neon).
ThemeGithub {
    id: theme

    property bool aiClHas: false
    property int aiClPct5h: 0
    property int aiClPct7d: 0
    property bool aiClBlocked: false
    property string aiClTokens: ""
    property string aiClRate: ""
    property int aiClReset5hTs: 0
    property int aiClReset7dTs: 0
    property int aiClToday: 0

    property bool aiAgyHas: false
    property string aiAgySource: ""
    property int aiAgyWrittenAt: 0
    property string aiAgyModel: ""
    property real aiAgyTokens5h: 0
    property real aiAgyTokensToday: 0
    property real aiAgyTokens7d: 0
    property string aiAgyRate: ""
    property int aiAgyTurnsToday: 0

    property bool aiNeonHas: false
    property real aiNeonTokens5h: 0
    property real aiNeonTokensToday: 0
    property real aiNeonTokens7d: 0
    property string aiNeonRate: ""
    property int aiNeonTurnsToday: 0
    readonly property int aiNeonShare7d: aiAgyTokens7d > 0
        ? Math.max(0, Math.min(100, Math.round(aiNeonTokens7d * 100 / aiAgyTokens7d)))
        : 0

    property int aiClockTick: 0

    function aiFmtTok(n: real): string {
        const v = Number(n) || 0
        if (v >= 1e9) return (v / 1e9).toFixed(2) + "B"
        if (v >= 1e6) return (v / 1e6).toFixed(v >= 1e7 ? 1 : 2) + "M"
        if (v >= 1e3) return Math.round(v / 1e3) + "k"
        return String(Math.round(v))
    }

    function aiPct(v: real): int {
        return Math.max(0, Math.min(100, Math.round((parseFloat(String(v)) || 0) * 100)))
    }

    function aiFmtReset(ts: int): string {
        void(aiClockTick)
        const now = Date.now() / 1000
        if (!(ts > now)) return ""
        const mins = Math.round((ts - now) / 60)
        if (mins < 60) return mins + "m"
        const h = Math.floor(mins / 60), m = mins % 60
        if (h < 24) return h + "h " + m + "m"
        return Math.floor(h / 24) + "d " + (h % 24) + "h"
    }

    function aiPad2(n: int): string { return n < 10 ? "0" + n : "" + n }

    function aiFmtResetClock(ts: int): string {
        void(aiClockTick)
        if (!(ts > Date.now() / 1000)) return ""
        const d = new Date(ts * 1000)
        const now = new Date()
        const day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        const resetDay0 = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
        const dayDelta = Math.round((resetDay0 - day0) / 86400000)
        const time = aiPad2(d.getHours()) + ":" + aiPad2(d.getMinutes())
        if (dayDelta <= 0) return time
        const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return days[d.getDay()] + " " + time
    }

    function aiFmtResetDetail(ts: int): string {
        const rel = aiFmtReset(ts)
        const clock = aiFmtResetClock(ts)
        return rel && clock ? rel + " • " + clock : (rel || clock)
    }

    property string aiClSource: ""
    property int aiClWrittenAt: 0
    readonly property bool aiClFresh: {
        void(aiClockTick)
        return aiClHas && aiClSource !== "stale"
            && aiClWrittenAt > 0 && (Date.now() / 1000 - aiClWrittenAt) < 900
    }
    readonly property bool aiAgyFresh: {
        void(aiClockTick)
        return aiAgyHas && aiAgySource !== "stale"
            && aiAgyWrittenAt > 0 && (Date.now() / 1000 - aiAgyWrittenAt) < 900
    }

    function aiClReset(): void {
        aiClHas = false; aiClSource = ""; aiClWrittenAt = 0
        aiClPct5h = 0; aiClPct7d = 0
        aiClBlocked = false; aiClTokens = ""; aiClRate = ""
        aiClReset5hTs = 0; aiClReset7dTs = 0; aiClToday = 0
    }

    function aiAgyReset(): void {
        aiAgyHas = false; aiAgySource = ""; aiAgyWrittenAt = 0
        aiAgyModel = ""; aiAgyTokens5h = 0; aiAgyTokensToday = 0
        aiAgyTokens7d = 0; aiAgyRate = ""; aiAgyTurnsToday = 0
        aiNeonHas = false; aiNeonTokens5h = 0; aiNeonTokensToday = 0
        aiNeonTokens7d = 0; aiNeonRate = ""; aiNeonTurnsToday = 0
    }

    FileView {
        id: aiClaudeFile
        path: Quickshell.env("HOME") + "/.cache/claude-usage.json"
        watchChanges: true
        printErrors: false
        onFileChanged: aiClaudeFile.reload()
        onLoadFailed: theme.aiClReset()
        onLoaded: {
            try {
                const d = JSON.parse(aiClaudeFile.text().trim())
                theme.aiClHas = true
                theme.aiClSource = String(d._source || "")
                theme.aiClWrittenAt = parseInt(d._written_at) || 0
                theme.aiClPct5h = theme.aiPct(d["5h-utilization"])
                theme.aiClPct7d = theme.aiPct(d["7d-utilization"])
                theme.aiClBlocked = d.status === "rejected" || d.status === "blocked"
                theme.aiClReset5hTs = parseInt(d["5h-reset"]) || 0
                theme.aiClReset7dTs = parseInt(d["7d-reset"]) || 0
                const used = (d["_tokens_used"] || 0), lim = (d["_window_limit"] || 0)
                theme.aiClTokens = used ? (used / 1e6).toFixed(2) + "M / " + (lim / 1e6).toFixed(1) + "M" : ""
                const rateH = Math.round((d["_rate_per_hour"] || 0) / 1000)
                theme.aiClRate = rateH > 0 ? rateH + "k tok/h" : ""
                theme.aiClToday = parseInt(d._today_tokens) || 0
            } catch (e) {
                theme.aiClReset()
            }
        }
    }

    FileView {
        id: aiAgyFile
        path: Quickshell.env("HOME") + "/.cache/antigravity-usage.json"
        watchChanges: true
        printErrors: false
        onFileChanged: aiAgyFile.reload()
        onLoadFailed: theme.aiAgyReset()
        onLoaded: {
            try {
                const d = JSON.parse(aiAgyFile.text().trim())
                theme.aiAgyHas = true
                theme.aiAgySource = String(d._source || "")
                theme.aiAgyWrittenAt = parseInt(d._written_at) || 0
                theme.aiAgyModel = String(d.active_model || "")
                theme.aiAgyTokens5h = Number(d.tokens_5h) || 0
                theme.aiAgyTokensToday = Number(d.tokens_today) || 0
                theme.aiAgyTokens7d = Number(d.tokens_7d) || 0
                const rateA = Math.round((Number(d.rate_per_hour) || 0) / 1000)
                theme.aiAgyRate = rateA > 0 ? rateA + "k tok/h" : ""
                theme.aiAgyTurnsToday = parseInt(d.turns_today) || 0

                theme.aiNeonTokens5h = Number(d.neon_tokens_5h) || 0
                theme.aiNeonTokensToday = Number(d.neon_tokens_today) || 0
                theme.aiNeonTokens7d = Number(d.neon_tokens_7d) || 0
                const rateN = Math.round((Number(d.neon_rate_per_hour) || 0) / 1000)
                theme.aiNeonRate = rateN > 0 ? rateN + "k tok/h" : ""
                theme.aiNeonTurnsToday = parseInt(d.neon_turns_today) || 0
                theme.aiNeonHas = theme.aiNeonTokens7d > 0 || theme.aiAgyModel.toLowerCase().indexOf("neon") >= 0
            } catch (e) {
                theme.aiAgyReset()
            }
        }
    }

    function refreshAiUsage(): void {
        aiClockTick++
        aiClaudeFile.reload()
        aiAgyFile.reload()
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: theme.refreshAiUsage()
    }
}

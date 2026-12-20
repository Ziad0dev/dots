pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Part of Theme: AI usage telemetry (Antigravity / Google Neon).
ThemeGithub {
    id: theme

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

    readonly property bool aiAgyFresh: {
        void(aiClockTick)
        return aiAgyHas && aiAgySource !== "stale"
            && aiAgyWrittenAt > 0 && (Date.now() / 1000 - aiAgyWrittenAt) < 900
    }

    function aiAgyReset(): void {
        aiAgyHas = false; aiAgySource = ""; aiAgyWrittenAt = 0
        aiAgyModel = ""; aiAgyTokens5h = 0; aiAgyTokensToday = 0
        aiAgyTokens7d = 0; aiAgyRate = ""; aiAgyTurnsToday = 0
        aiNeonHas = false; aiNeonTokens5h = 0; aiNeonTokensToday = 0
        aiNeonTokens7d = 0; aiNeonRate = ""; aiNeonTurnsToday = 0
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
        aiAgyFile.reload()
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: theme.refreshAiUsage()
    }
}

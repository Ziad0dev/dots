import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import "modules"
import "Palette.js" as Palette

// Part of Theme (see Theme.qml): AI usage: panel state + the single source of usage data.
// Same object as `theme` — split into an inheritance chain only for size;
// every property/function here is still read as theme.<name>.
ThemeGithub {
    id: theme

    // ── AI usage panel state ──
    property bool   aiUsageVisible: false
    onAiUsageVisibleChanged: {
        popupOpened("aiUsageVisible")
        if (aiUsageVisible) refreshAiUsage()
    }
    property bool   githubVisible: false
    onGithubVisibleChanged: {
        popupOpened("githubVisible")
        if (githubVisible) refreshGithub()
    }

    // ── AI usage data (single source of truth) ───────────────────
    // The bar pill (AiWidget) and the AiUsagePanel both render from these —
    // the cache parsing lives ONLY here so the two views can never drift apart.
    // Token strings are bare "X.XXM / Y.YM"; the pill tooltip appends " tokens".

    property bool   aiClHas: false
    property int    aiClPct5h: 0
    property int    aiClPct7d: 0
    property bool   aiClBlocked: false
    property string aiClTokens: ""
    property string aiClRate: ""
    property int    aiClReset5hTs: 0
    property int    aiClReset7dTs: 0
    property int    aiClToday: 0

    // Antigravity CLI + Google Neon (local transcript telemetry)
    property bool   aiAgyHas: false
    property string aiAgySource: ""
    property int    aiAgyWrittenAt: 0
    property string aiAgyModel: ""
    property real   aiAgyTokens5h: 0
    property real   aiAgyTokensToday: 0
    property real   aiAgyTokens7d: 0
    property string aiAgyRate: ""
    property int    aiAgyTurnsToday: 0

    property bool   aiNeonHas: false
    property real   aiNeonTokens5h: 0
    property real   aiNeonTokensToday: 0
    property real   aiNeonTokens7d: 0
    property string aiNeonRate: ""
    property int    aiNeonTurnsToday: 0
    readonly property int aiNeonShare7d: aiAgyTokens7d > 0
        ? Math.max(0, Math.min(100, Math.round(aiNeonTokens7d * 100 / aiAgyTokens7d)))
        : 0

    property int    aiClockTick: 0

    function aiFmtTok(n) {
        var v = Number(n) || 0
        if (v >= 1e9) return (v / 1e9).toFixed(2) + "B"
        if (v >= 1e6) return (v / 1e6).toFixed(v >= 1e7 ? 1 : 2) + "M"
        if (v >= 1e3) return Math.round(v / 1e3) + "k"
        return String(Math.round(v))
    }

    // F15: clamp an external 0..1 utilization to a 0–100 int (a negative/over-range value would
    // otherwise produce wrong text and negative/overwide usage bars)
    function aiPct(v) { return Math.max(0, Math.min(100, Math.round((parseFloat(v) || 0) * 100))) }

    function aiFmtReset(ts) {
        aiClockTick
        var now = Date.now() / 1000
        if (!(ts > now)) return ""
        var mins = Math.round((ts - now) / 60)
        if (mins < 60) return mins + "m"
        var h = Math.floor(mins / 60), m = mins % 60
        if (h < 24) return h + "h " + m + "m"
        var d = Math.floor(h / 24); return d + "d " + (h % 24) + "h"
    }

    function aiPad2(n) { return n < 10 ? "0" + n : "" + n }

    function aiFmtResetClock(ts) {
        aiClockTick
        if (!(ts > Date.now() / 1000)) return ""
        var d = new Date(ts * 1000)
        var now = new Date()
        var day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        var resetDay0 = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
        var dayDelta = Math.round((resetDay0 - day0) / 86400000)
        var time = aiPad2(d.getHours()) + ":" + aiPad2(d.getMinutes())
        if (dayDelta <= 0) return time
        var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return days[d.getDay()] + " " + time
    }

    function aiFmtResetDetail(ts) {
        var rel = aiFmtReset(ts)
        var clock = aiFmtResetClock(ts)
        return rel && clock ? rel + " • " + clock : (rel || clock)
    }

    // Fresh = written by a successful fetch in the last 15 min. The script marks a
    // failed fetch "stale" and keeps the old _written_at, so age keeps counting.
    property string aiClSource: ""
    property int    aiClWrittenAt: 0
    readonly property bool aiClFresh: {
        aiClockTick
        return aiClHas && aiClSource !== "stale"
            && aiClWrittenAt > 0 && (Date.now() / 1000 - aiClWrittenAt) < 900
    }
    readonly property bool aiAgyFresh: {
        aiClockTick
        return aiAgyHas && aiAgySource !== "stale"
            && aiAgyWrittenAt > 0 && (Date.now() / 1000 - aiAgyWrittenAt) < 900
    }

    function aiClReset() {
        aiClHas = false; aiClSource = ""; aiClWrittenAt = 0
        aiClPct5h = 0; aiClPct7d = 0
        aiClBlocked = false; aiClTokens = ""; aiClRate = ""
        aiClReset5hTs = 0; aiClReset7dTs = 0; aiClToday = 0
    }

    function aiAgyReset() {
        aiAgyHas = false; aiAgySource = ""; aiAgyWrittenAt = 0
        aiAgyModel = ""; aiAgyTokens5h = 0; aiAgyTokensToday = 0
        aiAgyTokens7d = 0; aiAgyRate = ""; aiAgyTurnsToday = 0
        aiNeonHas = false; aiNeonTokens5h = 0; aiNeonTokensToday = 0
        aiNeonTokens7d = 0; aiNeonRate = ""; aiNeonTurnsToday = 0
    }

    // dots-ai-usage.timer rewrites this file (write-then-rename) every 10 min;
    // the watch picks that up, so nothing has to poll it
    FileView {
        id: aiClaudeFile
        path: Quickshell.env("HOME") + "/.cache/claude-usage.json"
        watchChanges: true
        printErrors: false
        onFileChanged: aiClaudeFile.reload()
        onLoadFailed: theme.aiClReset()
        onLoaded: {
            try {
                var d = JSON.parse(aiClaudeFile.text().trim())
                theme.aiClHas = true
                theme.aiClSource = String(d._source || "")
                theme.aiClWrittenAt = parseInt(d._written_at) || 0
                theme.aiClPct5h = theme.aiPct(d["5h-utilization"])
                theme.aiClPct7d = theme.aiPct(d["7d-utilization"])
                theme.aiClBlocked = d.status === "rejected" || d.status === "blocked"
                theme.aiClReset5hTs = parseInt(d["5h-reset"]) || 0
                theme.aiClReset7dTs = parseInt(d["7d-reset"]) || 0
                var used = (d["_tokens_used"] || 0), lim = (d["_window_limit"] || 0)
                theme.aiClTokens = used ? (used / 1e6).toFixed(2) + "M / " + (lim / 1e6).toFixed(1) + "M" : ""
                var rateH = Math.round((d["_rate_per_hour"] || 0) / 1000)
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
                var d = JSON.parse(aiAgyFile.text().trim())
                theme.aiAgyHas = true
                theme.aiAgySource = String(d._source || "")
                theme.aiAgyWrittenAt = parseInt(d._written_at) || 0
                theme.aiAgyModel = String(d.active_model || "")
                theme.aiAgyTokens5h = Number(d.tokens_5h) || 0
                theme.aiAgyTokensToday = Number(d.tokens_today) || 0
                theme.aiAgyTokens7d = Number(d.tokens_7d) || 0
                var rateA = Math.round((Number(d.rate_per_hour) || 0) / 1000)
                theme.aiAgyRate = rateA > 0 ? rateA + "k tok/h" : ""
                theme.aiAgyTurnsToday = parseInt(d.turns_today) || 0

                theme.aiNeonTokens5h = Number(d.neon_tokens_5h) || 0
                theme.aiNeonTokensToday = Number(d.neon_tokens_today) || 0
                theme.aiNeonTokens7d = Number(d.neon_tokens_7d) || 0
                var rateN = Math.round((Number(d.neon_rate_per_hour) || 0) / 1000)
                theme.aiNeonRate = rateN > 0 ? rateN + "k tok/h" : ""
                theme.aiNeonTurnsToday = parseInt(d.neon_turns_today) || 0
                theme.aiNeonHas = theme.aiNeonTokens7d > 0 || theme.aiAgyModel.toLowerCase().indexOf("neon") >= 0
            } catch (e) {
                theme.aiAgyReset()
            }
        }
    }

    function refreshAiUsage() {
        aiClockTick++
        aiClaudeFile.reload()
        aiAgyFile.reload()
    }

    Timer {
        // no process spawn: ticks the reset countdowns / freshness and re-reads the
        // file in case a watch event was missed
        interval: 60000
        running: true; repeat: true
        onTriggered: theme.refreshAiUsage()
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Part of Theme: GitHub inbox (shared parse of scripts/github-inbox for pill + panel).
ThemeBarTools {
    id: theme

    readonly property string ghScriptPath:
        Qt.resolvedUrl("scripts/github-inbox").toString().replace(/^file:\/\//, "")
    readonly property string ghCachePath: Quickshell.env("HOME") + "/.cache/dots-github-inbox.json"
    readonly property string ghSeenPath: Quickshell.env("HOME") + "/.cache/quickshell_github_seen"

    property string ghFeedJson: "{}"
    property string ghSeenJson: "{}"
    property double ghFetchedMs: 0

    readonly property QtObject _ghData: QtObject {
        readonly property string user: {
            try { return String(JSON.parse(theme.ghFeedJson).user || "") } catch (e) { return "" }
        }
        readonly property string error: {
            try { return String(JSON.parse(theme.ghFeedJson).error || "") } catch (e) { return "" }
        }
    }

    function _ghObj(raw: string): var {
        try {
            const p = JSON.parse(raw)
            return p && typeof p === "object" ? p : {}
        } catch (e) { return {} }
    }

    function _ghList(key: string): var {
        const arr = _ghObj(ghFeedJson)[key]
        return Array.isArray(arr) ? arr : []
    }

    readonly property string ghUser: _ghData.user
    readonly property string ghError: _ghData.error
    readonly property list<QtObject> _unusedGh: []
    function ghPrsList(): var { return _ghList("prs") }
    function ghReviewsList(): var { return _ghList("reviews") }
    function ghIssuesList(): var { return _ghList("issues") }
    function ghMentionsList(): var { return _ghList("mentions") }
    function ghNotificationsList(): var { return _ghList("notifications") }
    function ghClosedList(): var { return _ghList("closed") }

    readonly property int ghWorkCount: ghPrsList().length + ghReviewsList().length + ghIssuesList().length
    readonly property int ghNotifCount: ghNotificationsList().length
    readonly property int ghUnreadMentions: {
        const list = ghMentionsList()
        let n = 0
        for (let i = 0; i < list.length; i++) if (ghMentionUnread(list[i])) n++
        return n
    }

    function ghMentionUnread(m: var): bool {
        if (!m || m.notifUnread !== true) return false
        const seen = _ghObj(ghSeenJson)
        const seenAt = seen[String(m.url || "")]
        return !seenAt || String(m.updatedAt || "") > String(seenAt)
    }

    function ghMarkSeen(item: var): void {
        if (!item) return
        const seen = _ghObj(ghSeenJson)
        const mentions = ghMentionsList()
        const next = {}
        for (let i = 0; i < mentions.length; i++) {
            const url = String(mentions[i].url || "")
            if (seen[url]) next[url] = seen[url]
        }
        next[String(item.url || "")] = String(item.updatedAt || "")
        ghSeenJson = JSON.stringify(next)
        ghSeenSaveProc.command = ["bash", "-c",
            "p=$1; d=$(dirname \"$p\"); mkdir -p \"$d\"; tmp=$(mktemp \"$d/.gh-seen.XXXXXX\") || exit 1; printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$p\" || { rm -f \"$tmp\"; exit 1; }",
            "_", ghSeenPath, ghSeenJson]
        ghSeenSaveProc.running = false
        ghSeenSaveProc.running = true
        ghMarkThreadRead(String(item.threadId || ""))
    }

    function ghMarkThreadRead(threadId: string): void {
        if (!threadId) return
        Quickshell.execDetached([ghScriptPath, "--mark-read", threadId])
    }

    function ghDismissNotification(item: var): void {
        if (!item) return
        const feed = _ghObj(ghFeedJson)
        const list = Array.isArray(feed.notifications) ? feed.notifications : []
        const remaining = []
        for (let i = 0; i < list.length; i++)
            if (list[i].url !== item.url || list[i].threadId !== item.threadId) remaining.push(list[i])
        feed.notifications = remaining
        ghFeedJson = JSON.stringify(feed)
        ghMarkThreadRead(String(item.threadId || ""))
    }

    function ghOpen(item: var): void {
        const url = String((item && item.url) || "")
        if (url.indexOf("https://github.com/") !== 0) return
        Quickshell.execDetached(["systemd-run", "--user", "--scope", "--quiet", "--collect",
                                 "--", "xdg-open", url])
        closePanel("github")
    }

    function ghFetchedAgo(): string {
        if (ghFetchedMs <= 0) return ""
        const s = Math.max(0, Math.round((Date.now() - ghFetchedMs) / 1000))
        if (s < 90) return s + "s ago"
        const m = Math.round(s / 60)
        return m < 90 ? m + "m ago" : Math.round(m / 60) + "h ago"
    }

    function refreshGithub(force: bool): void {
        if (force === true) ghFetchProc.command = ["bash", "-c",
            "rm -f \"$1\"; exec \"$2\"", "_", ghCachePath, ghScriptPath]
        else ghFetchProc.command = [ghScriptPath]
        ghFetchProc.running = false
        ghFetchProc.running = true
    }

    Process { id: ghMarkProc; stdinEnabled: false }
    Process { id: ghSeenSaveProc; stdinEnabled: false }

    Process {
        id: ghFetchProc
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: {
                const t = String(this.text || "").trim()
                if (!t) return
                try {
                    const parsed = JSON.parse(t)
                    if (parsed && typeof parsed === "object") {
                        theme.ghFeedJson = JSON.stringify(parsed)
                        theme.ghFetchedMs = Date.now()
                    }
                } catch (e) {
                    theme.ghFeedJson = JSON.stringify({ error: "unreadable response from github-inbox" })
                }
            }
        }
    }

    Process {
        id: ghSeenLoadProc
        stdinEnabled: false
        command: ["cat", theme.ghSeenPath]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const t = String(this.text || "").trim()
                if (!t) return
                try {
                    const parsed = JSON.parse(t)
                    if (parsed && typeof parsed === "object") theme.ghSeenJson = JSON.stringify(parsed)
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: theme.isPanelOpen("github") ? 60000 : 300000
        running: theme.modGithub || theme.isPanelOpen("github")
        repeat: true
        triggeredOnStart: true
        onTriggered: theme.refreshGithub(false)
    }
}

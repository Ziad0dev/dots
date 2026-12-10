pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "../../modules/Calc.js" as Calc
import "LauncherCatalog.js" as Catalog

Item {
    id: model
    required property Theme root
    property string query: ""
    property bool menuMode: false
    property list<string> menuPath
    property string appsJsonl: ""

    readonly property alias entriesModel: entriesModel
    readonly property string dotsDir: Quickshell.env("DOTS_REPO") || (Quickshell.env("HOME") + "/dots")
    readonly property bool actionMode: query.trim().charAt(0) === ">"
    readonly property string calcResult: {
        const v = Calc.evaluate(query)
        return v === null ? "" : Calc.format(v)
    }
    readonly property string directUrl: {
        const q = query.trim()
        return /^https?:\/\/\S+$/i.test(q) ? q : ""
    }
    readonly property string menuTitle: "Menu" + (menuPath.length > 0 ? "  ›  " + Array.from(menuPath).join("  ›  ") : "")

    signal closeRequested()
    signal clearInputRequested()
    signal entriesRebuilt()

    ListModel { id: entriesModel }

    Process {
        id: appsProc
        command: ["dots-cli", "find-apps"]
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: {
                model.appsJsonl = this.text
                model.rebuild()
            }
        }
    }

    Component.onCompleted: appsProc.running = true

    onQueryChanged: rebuild()
    onMenuModeChanged: rebuild()
    onMenuPathChanged: rebuild()

    function resetForOpen(openMenu: bool): void {
        menuMode = openMenu
        menuPath = []
        if (appsJsonl === "" && !appsProc.running) appsProc.running = true
        rebuild()
    }

    function menuBack(): bool {
        if (menuPath.length === 0)
            return false
        const next = Array.from(menuPath)
        next.pop()
        menuPath = next
        return true
    }

    function sh(args: list<string>): void {
        closeRequested()
        Quickshell.execDetached(args)
    }

    function openPopup(tag: string): void {
        closeRequested()
        root.activateFocusedPopupScreen()
        root.openPanel(tag, "")
    }

    function runOp(op: string, arg: string, cmdJson: string): void {
        const cmd = cmdJson ? JSON.parse(cmdJson) : []
        if (op === "popup") { openPopup(arg); return }
        if (op === "picker") { closeRequested(); root.ipcOpenPicker(arg); return }
        if (op === "apps") { menuMode = false; menuPath = []; clearInputRequested(); return }
        if (op === "sh") { sh(cmd); return }
        if (op === "ipc") { sh(["qs", "-c", "rise", "ipc", "call"].concat(cmd)); return }
        runSpecialOp(op, cmd)
    }

    function runSpecialOp(op: string, cmd: list<string>): void {
        if (op === "later") {
            sh(["bash", "-c", "sleep 0.3; exec \"$@\"", "_"].concat(cmd))
        } else if (op === "term") {
            sh(["ghostty", "--class=com.dots.float.md", "-e", "bash", "-c",
                "\"$@\"; echo; read -rp 'Done. Enter closes this window.'", "_"].concat(cmd))
        }
    }

    function appendMenuItem(n: QtObject, prefix: string): void {
        const isBranch = !!n.children
        entriesModel.append({
            kind: isBranch ? "menu" : "menuitem",
            name: n.name,
            comment: prefix ? prefix + "  ·  " + n.comment : n.comment,
            icon: "",
            glyph: n.glyph || "",
            op: n.op || "",
            arg: isBranch ? n.name : (n.arg || ""),
            cmdJson: n.cmd ? JSON.stringify(n.cmd) : ""
        })
    }

    function walkMenu(nodes: QtObject, mq: string, prefix: string): void {
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i]
            if (n.name.toLowerCase().indexOf(mq) >= 0 || n.comment.toLowerCase().indexOf(mq) >= 0)
                appendMenuItem(n, prefix)
            if (n.children)
                walkMenu(n.children, mq, prefix ? prefix + " › " + n.name : n.name)
        }
    }

    function rebuildMenu(): void {
        const tree = Catalog.menuTree(dotsDir, root.gameMode, root.notifSilenced, root.glassMode)
        const nodes = Catalog.resolveMenuNodes(tree, Array.from(menuPath))
        const mq = query.trim().toLowerCase()
        if (mq === "") {
            for (let i = 0; i < nodes.length; i++)
                appendMenuItem(nodes[i], "")
        } else {
            walkMenu(nodes, mq, "")
        }
    }

    function rebuildActions(raw: string): void {
        const q = raw.slice(1).trim().toLowerCase()
        const all = Catalog.actions()
        for (let i = 0; i < all.length; i++) {
            const a = all[i]
            if (q === "" || a.name.toLowerCase().indexOf(q) >= 0 || a.comment.toLowerCase().indexOf(q) >= 0) {
                entriesModel.append({
                    kind: "action",
                    name: a.name,
                    comment: a.comment,
                    icon: "",
                    glyph: a.glyph,
                    op: a.op,
                    arg: a.arg || "",
                    cmdJson: a.cmd ? JSON.stringify(a.cmd) : ""
                })
            }
        }
    }

    function rebuildApps(raw: string): void {
        if (directUrl !== "")
            entriesModel.append({ kind: "url", name: directUrl, comment: "Open URL in browser", icon: "", glyph: "public", op: "", arg: directUrl, cmdJson: "" })
        if (calcResult !== "")
            entriesModel.append({ kind: "calc", name: "= " + calcResult, comment: raw + "  ·  Enter to copy", icon: "", glyph: "\uEA5F", op: "", arg: calcResult, cmdJson: "" })
        const vals = DesktopEntries.applications.values.length > 0
            ? DesktopEntries.applications.values
            : Catalog.parseAppsJsonl(appsJsonl)
        const matched = Catalog.searchApps(vals, raw.toLowerCase())
        for (let i = 0; i < matched.length; i++) {
            const d = matched[i]
            const execStr = d.exec || ""
            entriesModel.append({
                kind: "app",
                name: d.name || "",
                comment: d.comment || d.genericName || "",
                icon: d.icon || "",
                glyph: "",
                op: execStr,
                arg: d.id || d.desktopId || "",
                cmdJson: ""
            })
        }
        if (entriesModel.count === 0)
            entriesModel.append({ kind: "web", name: "Search web for \"" + raw + "\"", comment: "Open in default browser", icon: "", glyph: "travel_explore", op: "", arg: raw, cmdJson: "" })
    }

    function rebuild(): void {
        entriesModel.clear()
        if (menuMode) {
            rebuildMenu()
        } else {
            const raw = query.trim()
            if (raw !== "") {
                if (actionMode)
                    rebuildActions(raw)
                else
                    rebuildApps(raw)
            }
        }
        entriesRebuilt()
    }

    function findDesktopEntry(appId: string): QtObject {
        const vals = DesktopEntries.applications.values
        for (let i = 0; i < vals.length; i++) {
            if (vals[i].id === appId)
                return vals[i]
        }
        return null
    }

    function launchDesktopEntry(entry: QtObject): void {
        if (!entry)
            return
        const cmd = entry.command
        if (entry.runInTerminal || !cmd || cmd.length === 0 || /(^|\/)flatpak$/.test(cmd[0])) {
            entry.execute()
        } else {
            const unit = "app-dots-" + String(entry.id).replace(/[^A-Za-z0-9:_.-]/g, "_") + "-" + Date.now().toString(36)
            const dir = entry.workingDirectory
            const full = ["systemd-run", "--user", "--scope", "--quiet", "--collect", "--slice=app.slice", "--unit=" + unit, "--"]
                .concat(dir ? ["env", "-C", dir, "--"] : []).concat(cmd)
            Quickshell.execDetached(full)
        }
        closeRequested()
    }

    function launchExec(execStr: string, appId: string): void {
        const argv = Catalog.splitExec(execStr)
        if (argv.length === 0) return
        if (/(^|\/)flatpak$/.test(argv[0])) {
            Quickshell.execDetached(argv)
        } else {
            const unit = "app-dots-" + String(appId || "app").replace(/[^A-Za-z0-9:_.-]/g, "_") + "-" + Date.now().toString(36)
            Quickshell.execDetached(["systemd-run", "--user", "--scope", "--quiet", "--collect", "--slice=app.slice", "--unit=" + unit, "--"].concat(argv))
        }
        closeRequested()
    }

    function launchAt(idx: int): void {
        if (idx < 0 || idx >= entriesModel.count)
            return
        const e = entriesModel.get(idx)
        if (e.kind === "calc") { Quickshell.execDetached(["wl-copy", "--", e.arg]); closeRequested(); return }
        if (e.kind === "url") { sh(["xdg-open", e.arg]); return }
        if (e.kind === "web") { sh(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(e.arg)]); return }
        if (e.kind === "menu") { menuPath = Array.from(menuPath).concat([e.arg]); clearInputRequested(); return }
        if (e.kind === "action" || e.kind === "menuitem") { runOp(e.op, e.arg, e.cmdJson); return }
        const entry = findDesktopEntry(e.arg)
        if (entry) launchDesktopEntry(entry)
        else launchExec(e.op, e.arg)
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "../../ext/services" as Services

Item {
    id: src
    visible: false
    required property Theme themeRoot

    property alias allItems: allModel
    property alias visibleItems: filteredModel
    property string mode: "wallpaper"
    property string query: ""
    property string phase: "idle"
    property string statusText: ""
    property string busyId: ""
    property string pendingSavePath: ""

    ListModel { id: allModel }
    ListModel { id: filteredModel }

    function reload(nextMode: string, nextQuery: string): void {
        src.mode = nextMode
        src.query = nextQuery.trim()
        src.phase = "loading"
        src.statusText = "Loading…"
        allModel.clear()
        filteredModel.clear()
        localProc.running = false
        wallhavenProc.running = false
        if (nextMode === "wallhaven")
            startWallhaven(src.query)
        else
            startLocal(nextMode)
    }

    function startLocal(targetMode: string): void {
        const home = Quickshell.env("HOME")
        const dotsDir = Quickshell.env("DOTS_DIR") || (home + "/dots")
        if (targetMode === "theme") {
            localProc.command = [
                "bash", "-c",
                "set -euo pipefail; themes=\"$1/config/themes\"; "
                + "names=$(themectl list 2>/dev/null || ls -1 -- \"$themes\" 2>/dev/null || true); "
                + "while IFS= read -r n; do [ -n \"$n\" ] || continue; "
                + "img=$(find \"$themes/$n/backgrounds\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | head -n 1 || true); "
                + "printf '%s\\t%s\\t%s\\n' \"$n\" \"$n\" \"$img\"; done <<< \"$names\"",
                "_", dotsDir
            ]
        } else {
            startMediaScan(targetMode, home, dotsDir)
        }
        localProc.running = true
    }

    function startMediaScan(targetMode: string, home: string, dotsDir: string): void {
        const bgDir = src.themeRoot ? src.themeRoot.currentBackgroundsPath : ""
        const themeName = src.themeRoot ? src.themeRoot.currentThemeName : ""
        const themeBg = themeName !== ""
            ? (dotsDir + "/config/themes/" + themeName + "/backgrounds") : ""
        if (targetMode === "wallpaper") {
            localProc.command = [
                "bash", "-c",
                "set -euo pipefail; for d in \"$1\" \"$2\" \"$3\"; do [ -n \"$d\" ] && [ -d \"$d\" ] || continue; "
                + "find -L \"$d\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \\) -printf '%T@\\t%p\\n' 2>/dev/null; done "
                + "| sort -rn | awk -F'\\t' '!seen[$2]++ { print $2 }' | head -n 240",
                "_", home + "/Pictures/wallpapers", bgDir, themeBg
            ]
            return
        }
        const dir = targetMode === "videos" ? (home + "/Videos") : (home + "/Pictures/Screenshots")
        const exts = targetMode === "videos"
            ? "-iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' -o -iname '*.m4v'"
            : "-iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp'"
        localProc.command = [
            "bash", "-c",
            "set -euo pipefail; [ -d \"$1\" ] || exit 0; "
            + "find \"$1\" -maxdepth 2 -type f \\( " + exts + " \\) -printf '%T@\\t%p\\n' 2>/dev/null "
            + "| sort -rn | cut -f2- | head -n 160",
            "_", dir
        ]
    }

    function startWallhaven(searchText: string): void {
        const sorting = searchText !== "" ? "relevance" : "toplist"
        const qPart = searchText !== "" ? ("&q=" + encodeURIComponent(searchText)) : ""
        const url = "https://wallhaven.cc/api/v1/search?purity=100&sorting=" + sorting + qPart
        wallhavenProc.command = [
            "curl", "-sS", "--fail", "--proto", "=https", "--proto-redir", "=https",
            "--max-time", "15", "--", url
        ]
        wallhavenProc.running = true
    }

    function applyFilter(rawQuery: string): void {
        src.query = rawQuery.trim()
        const needle = src.query.toLowerCase()
        filteredModel.clear()
        for (let i = 0; i < allModel.count; i++) {
            const row = allModel.get(i)
            const hay = (row.title + " " + row.meta).toLowerCase()
            if (needle === "" || hay.indexOf(needle) >= 0)
                filteredModel.append(row)
        }
    }

    function parseLocalOutput(raw: string): void {
        const lines = raw.split("\n")
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim()
            if (line !== "")
                appendLocalLine(line)
        }
        applyFilter(src.query)
        src.phase = "ready"
        src.statusText = filteredModel.count + " items"
    }

    function appendLocalLine(line: string): void {
        if (src.mode === "theme") {
            const parts = line.split("\t")
            const name = parts[0] || ""
            const thumbPath = parts.length > 2 ? parts[2] : ""
            allModel.append({
                itemId: name,
                title: name,
                path: name,
                thumb: thumbPath !== "" ? ("file://" + thumbPath) : "",
                meta: "theme",
                fullUrl: ""
            })
            return
        }
        const slash = line.lastIndexOf("/")
        const name = slash >= 0 ? line.substring(slash + 1) : line
        const isVideo = src.mode === "videos"
        allModel.append({
            itemId: line,
            title: name,
            path: line,
            thumb: isVideo ? "" : ("file://" + line),
            meta: isVideo ? "video" : src.mode,
            fullUrl: ""
        })
    }

    function parseWallhavenOutput(raw: string): void {
        try {
            const parsed = JSON.parse(raw)
            const list = parsed.data || []
            for (let i = 0; i < list.length; i++)
                appendWallhavenItem(list[i])
            applyFilter("")
            src.phase = "ready"
            src.statusText = filteredModel.count + " wallpapers from Wallhaven"
        } catch (err) {
            src.phase = "error"
            src.statusText = "Could not parse Wallhaven response"
        }
    }

    function appendWallhavenItem(entry): void {
        if (!entry || typeof entry.id !== "string" || !/^[A-Za-z0-9_-]+$/.test(entry.id))
            return
        const fullUrl = typeof entry.path === "string" ? entry.path : ""
        const thumbUrl = (entry.thumbs && typeof entry.thumbs.large === "string") ? entry.thumbs.large : ""
        if (!fullUrl.startsWith("https://") || !thumbUrl.startsWith("https://"))
            return
        allModel.append({
            itemId: entry.id,
            title: entry.id,
            path: "",
            thumb: thumbUrl,
            meta: String(entry.resolution || ""),
            fullUrl: fullUrl
        })
    }

    function activateItem(itemId: string, title: string, path: string, fullUrl: string): void {
        if (src.mode === "wallpaper") {
            Services.WallpaperEngine.set(path)
            src.statusText = "Applied wallpaper: " + title
            return
        }
        if (src.mode === "theme") {
            Quickshell.execDetached(["themectl", "set", title])
            src.statusText = "Switched theme: " + title
            return
        }
        if (src.mode === "wallhaven") {
            downloadWallhaven(itemId, fullUrl)
            return
        }
        Quickshell.execDetached(["xdg-open", path])
        src.statusText = "Opened: " + title
    }

    function downloadWallhaven(itemId: string, fullUrl: string): void {
        if (downloadProc.running || !/^[A-Za-z0-9_-]+$/.test(itemId))
            return
        const rawExt = fullUrl.split(".").pop().split("?")[0].toLowerCase()
        const ext = /^(jpg|jpeg|png|webp)$/.test(rawExt) ? rawExt : "jpg"
        const dir = Quickshell.env("HOME") + "/Pictures/wallpapers/wallhaven"
        const savePath = dir + "/" + itemId + "." + ext
        src.busyId = itemId
        src.pendingSavePath = savePath
        src.statusText = "Downloading " + itemId + "…"
        downloadProc.command = [
            "bash", "-c",
            "set -euo pipefail; mkdir -p -- \"$1\"; "
            + "curl -sS --fail --proto =https --proto-redir =https --max-time 60 -L -- \"$2\" -o \"$3.part\" "
            + "&& mv -- \"$3.part\" \"$3\" || { rm -f -- \"$3.part\"; exit 1; }",
            "_", dir, fullUrl, savePath
        ]
        downloadProc.running = true
    }

    function copyPath(path: string): void {
        if (path === "")
            return
        Quickshell.execDetached(["wl-copy", "--", path])
        src.statusText = "Copied path to clipboard"
    }

    Process {
        id: localProc
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: src.parseLocalOutput(text)
        }
        onExited: function(code) {
            if (code !== 0) {
                src.phase = "error"
                src.statusText = "Failed to scan " + src.mode
            }
        }
    }

    Process {
        id: wallhavenProc
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "")
                    src.parseWallhavenOutput(text)
            }
        }
        onExited: function(code) {
            if (code !== 0) {
                src.phase = "error"
                src.statusText = "Offline or Wallhaven unreachable"
            }
        }
    }

    Process {
        id: downloadProc
        stdinEnabled: false
        onExited: function(code) {
            const target = src.pendingSavePath
            src.busyId = ""
            src.pendingSavePath = ""
            if (code === 0 && target !== "") {
                Services.WallpaperEngine.set(target)
                src.statusText = "Applied Wallhaven wallpaper"
            } else {
                src.statusText = "Download failed"
            }
        }
    }
}

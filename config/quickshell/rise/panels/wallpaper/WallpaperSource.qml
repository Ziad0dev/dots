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
                "set -euo pipefail; shopt -s nullglob nocaseglob; themes=\"$1/config/themes\"; "
                + "wdir=\"${XDG_DATA_HOME:-$HOME/.local/share}/dots/wallpapers\"; "
                + "D=\"$HOME/.cache/quickshell-img-thumbs\"; HC=\"$HOME/.cache/quickshell-img-thumb-hashes.tsv\"; "
                + "names=$(themectl list 2>/dev/null || ls -1 -- \"$themes\" 2>/dev/null || true); "
                + "while IFS= read -r n; do [ -n \"$n\" ] || continue; d=\"$themes/$n\"; img=\"\"; "
                + "for c in \"$wdir/$n\".jpg \"$wdir/$n\".jpeg \"$wdir/$n\".png \"$wdir/$n\".webp "
                + "\"$d\"/wallpaper.jpg \"$d\"/wallpaper.jpeg \"$d\"/wallpaper.png \"$d\"/wallpaper.webp "
                + "\"$d\"/preview.png \"$d\"/preview.jpg \"$d\"/preview.jpeg \"$d\"/preview.webp "
                + "\"$d\"/backgrounds/*.jpg \"$d\"/backgrounds/*.jpeg \"$d\"/backgrounds/*.png \"$d\"/backgrounds/*.webp; "
                + "do [ -f \"$c\" ] && { img=\"$c\"; break; }; done; "
                + "printf '%s\\t%s\\t%s\\n' \"$n\" \"$n\" \"$img\"; done <<< \"$names\" "
                + "| awk -F'\\t' -v D=\"$D\" -v HC=\"$HC\" 'BEGIN { while ((getline l < HC) > 0) { i = index(l, \"\\t\"); if (i) h[substr(l, 1, i-1)] = substr(l, i+1) } close(HC) } "
                + "{ p = $3; if (p != \"\") { cmd = \"stat -Lc %s:%Y:%Z -- \\\"\" p \"\\\" 2>/dev/null\"; cmd | getline st; close(cmd); k = p \"|\" st; if (k in h) { t = D \"/\" h[k] \"-512.jpg\"; if ((getline _ < t) >= 0) { close(t); p = t } } } print $1 \"\\t\" $2 \"\\t\" p }'",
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
                "set -euo pipefail; D=\"$HOME/.cache/quickshell-img-thumbs\"; HC=\"$HOME/.cache/quickshell-img-thumb-hashes.tsv\"; "
                + "declare -A seen_roots=(); "
                + "for d in \"$1\" \"$2\" \"$3\"; do [ -n \"$d\" ] && [ -d \"$d\" ] || continue; "
                + "rd=$(readlink -f -- \"$d\" 2>/dev/null || printf '%s' \"$d\"); "
                + "[ -n \"${seen_roots[$rd]:-}\" ] && continue; seen_roots[$rd]=1; "
                + "find -L \"$rd\" -maxdepth 3 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \\) -printf '%T@\\t%D:%i\\t%p\\t%s:%Y:%Z\\n' 2>/dev/null; done "
                + "| sort -rn | awk -F'\\t' -v D=\"$D\" -v HC=\"$HC\" 'BEGIN { while ((getline l < HC) > 0) { i = index(l, \"\\t\"); if (i) h[substr(l, 1, i-1)] = substr(l, i+1) } close(HC) } "
                + "!seen[$2]++ && !seenp[$3]++ { if (++n <= 240) { k = $3 \"|\" $4; t = $3; if (k in h) { c = D \"/\" h[k] \"-512.jpg\"; if ((getline _ < c) >= 0) { close(c); t = c } } print $3 \"\\t\" t } }'",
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
            + "| sort -rn | awk -F'\\t' '{ if (++n <= 160) print $2 }'",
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
        const cols = line.split("\t")
        const filePath = cols[0] || ""
        const thumbPath = cols.length > 1 && cols[1] !== "" ? cols[1] : filePath
        const slash = filePath.lastIndexOf("/")
        const name = slash >= 0 ? filePath.substring(slash + 1) : filePath
        const isVideo = src.mode === "videos"
        allModel.append({
            itemId: filePath,
            title: name,
            path: filePath,
            thumb: isVideo ? "" : ("file://" + thumbPath),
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

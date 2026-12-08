pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

Item {
    id: store
    required property Theme root
    property int tab: 0
    property string query: ""
    property bool loading: false
    property bool confirmWipe: false
    property int thumbTick: 0
    property int totalHistoryCount: historyModel.count
    property int totalEmojiCount: emojiModel.count
    property int totalKaomojiCount: kaomojiModel.count
    readonly property alias shownModel: shownModel
    readonly property string thumbDir: Quickshell.env("XDG_RUNTIME_DIR") + "/qs-clip"
    signal closeRequested()
    signal listReloaded()

    ListModel { id: historyModel }
    ListModel { id: emojiModel }
    ListModel { id: kaomojiModel }
    ListModel { id: shownModel }

    onQueryChanged: rebuildShown()
    onTabChanged: {
        confirmWipe = false
        rebuildShown()
    }

    function thumbPath(id: string, ext: string): string {
        return thumbDir + "/" + id + "." + ext
    }

    function reload(): void {
        loading = true
        listProc.running = false
        listProc.running = true
    }

    function parseLine(line: string): void {
        const sep = line.indexOf("\t")
        if (sep <= 0)
            return
        const id = line.slice(0, sep)
        if (!/^\d+$/.test(id))
            return
        const preview = line.slice(sep + 1)
        const m = preview.match(/^\[\[ binary data .* (png|jpe?g|gif|webp|bmp) (\d+x\d+) \]\]$/)
        historyModel.append({
            line: line,
            itemId: id,
            text: m ? "image · " + m[1] + " · " + m[2] : preview,
            image: m !== null,
            ext: m ? (m[1] === "jpg" ? "jpeg" : m[1]) : "",
            searchName: ""
        })
    }

    function parseHistory(raw: string): void {
        historyModel.clear()
        const lines = raw.split("\n")
        for (let i = 0; i < lines.length; i++)
            parseLine(lines[i])
        loading = false
        rebuildShown()
        listReloaded()
        thumbProc.command = buildThumbCommand()
        thumbProc.running = false
        thumbProc.running = true
    }

    function buildThumbCommand(): list<string> {
        const cmd = [
            "bash", "-c",
            "dir=$1; shift; mkdir -p \"$dir\" && chmod 700 \"$dir\"; " +
            "while [ $# -ge 3 ]; do " +
            "  out=\"$dir/$2.$3\"; " +
            "  if [ ! -s \"$out\" ]; then " +
            "    tmp=$(mktemp \"$dir/.thumb.XXXXXX\") || break; " +
            "    if printf '%s\\n' \"$1\" | cliphist decode > \"$tmp\" && [ -s \"$tmp\" ]; then mv -f \"$tmp\" \"$out\"; else rm -f \"$tmp\"; fi; " +
            "  fi; shift 3; " +
            "done",
            "_", thumbDir
        ]
        let n = 0
        for (let i = 0; i < historyModel.count && n < 40; i++) {
            const it = historyModel.get(i)
            if (it.image) {
                cmd.push(it.line, it.itemId, it.ext)
                n++
            }
        }
        return cmd
    }

    function activeSourceModel(): ListModel {
        if (tab === 1)
            return emojiModel
        if (tab === 2)
            return kaomojiModel
        return historyModel
    }

    function matchesQuery(it: QtObject, q: string): bool {
        if (q === "")
            return true
        if (tab === 0)
            return it.text.toLowerCase().indexOf(q) >= 0
        return it.searchName.indexOf(q) >= 0 || it.text.indexOf(q) >= 0
    }

    function rebuildShown(): void {
        shownModel.clear()
        const src = activeSourceModel()
        const q = query.trim().toLowerCase()
        for (let i = 0; i < src.count; i++) {
            const it = src.get(i)
            if (matchesQuery(it, q)) {
                shownModel.append({
                    line: it.line,
                    itemId: it.itemId,
                    text: it.text,
                    image: it.image,
                    ext: it.ext
                })
            }
        }
    }

    function loadEmojiJson(raw: string): void {
        emojiModel.clear()
        try {
            const d = JSON.parse(raw)
            for (const ch in d) {
                emojiModel.append({
                    line: "",
                    itemId: "",
                    text: ch,
                    image: false,
                    ext: "",
                    searchName: (d[ch].name + " " + d[ch].group).toLowerCase()
                })
            }
        } catch (e) {}
        if (tab === 1)
            rebuildShown()
    }

    function loadKaomojiCategory(groupName: string, cat: QtObject): void {
        const search = (groupName + " " + cat.name).toLowerCase()
        for (let k = 0; k < cat.emoticons.length; k++) {
            kaomojiModel.append({
                line: "",
                itemId: "",
                text: cat.emoticons[k],
                image: false,
                ext: "",
                searchName: search
            })
        }
    }

    function loadKaomojiJson(raw: string): void {
        kaomojiModel.clear()
        try {
            const d = JSON.parse(raw)
            for (let i = 0; i < d.length; i++) {
                for (let j = 0; j < d[i].categories.length; j++)
                    loadKaomojiCategory(d[i].name, d[i].categories[j])
            }
        } catch (e) {}
        if (tab === 2)
            rebuildShown()
    }

    function copyTextAt(idx: int): void {
        if (idx < 0 || idx >= shownModel.count)
            return
        Quickshell.execDetached(["wl-copy", "--", shownModel.get(idx).text])
        closeRequested()
    }

    function copyHistoryAt(idx: int): void {
        if (idx < 0 || idx >= shownModel.count)
            return
        const line = shownModel.get(idx).line
        Quickshell.execDetached(["bash", "-c", "printf '%s\\n' \"$1\" | cliphist decode | wl-copy", "_", line])
        closeRequested()
    }

    function removeHistoryAt(idx: int): void {
        if (idx < 0 || idx >= shownModel.count)
            return
        const it = shownModel.get(idx)
        const targetId = it.itemId
        const thumb = it.image ? thumbPath(it.itemId, it.ext) : ""
        Quickshell.execDetached(["bash", "-c", "printf '%s\\n' \"$1\" | cliphist delete; [ -n \"$2\" ] && rm -f -- \"$2\"", "_", it.line, thumb])
        for (let i = historyModel.count - 1; i >= 0; i--) {
            if (historyModel.get(i).itemId === targetId)
                historyModel.remove(i)
        }
        rebuildShown()
    }

    function wipe(): void {
        if (!confirmWipe) {
            confirmWipe = true
            wipeConfirmTimer.restart()
            return
        }
        confirmWipe = false
        Quickshell.execDetached(["bash", "-c", "cliphist wipe; rm -rf -- \"$1\"", "_", thumbDir])
        historyModel.clear()
        rebuildShown()
    }

    FileView {
        path: store.tab === 1 || store.totalEmojiCount > 0 ? Quickshell.shellPath("ext/files/emoji.json") : ""
        onLoaded: store.loadEmojiJson(text())
    }

    FileView {
        path: store.tab === 2 || store.totalKaomojiCount > 0 ? Quickshell.shellPath("ext/files/kaomoji.json") : ""
        onLoaded: store.loadKaomojiJson(text())
    }

    Process {
        id: listProc
        stdinEnabled: false
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: store.parseHistory(this.text)
        }
    }

    Process {
        id: thumbProc
        stdinEnabled: false
        onExited: store.thumbTick++
    }

    Timer {
        id: wipeConfirmTimer
        interval: 3000
        onTriggered: store.confirmWipe = false
    }
}

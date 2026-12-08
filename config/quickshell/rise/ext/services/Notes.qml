pragma Singleton
pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/services/Notes.qml), GPL-3.0-or-later.
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import qs.ext.components

QtObject {
    id: root

    property variant notes: []
    property list<string> categories: ["notes"]
    property string currentCategory: "notes"
    property variant categoryCommands: ({})
    property variant categoryKeepOpen: ({})
    property bool sortDescending: true

    // Commands from ipc-commands.json (scripts/gen-ipc-commands.py) land here
    readonly property string ipcCategory: "IPC Toggle"
    // Merging before load() would save over the stored notes
    property bool loaded: false

    property Settings store: Settings {
        location: "file://" + Quickshell.env("HOME") + "/.local/state/dots/shell/ext/notes.conf"
        category: "notes"
        property string data: "[]"
        property string categoriesData: "[\"notes\"]"
        property string currentCategoryData: "notes"
        property string categoryCommandsData: "{}"
        property string categoryKeepOpenData: "{}"
        property string sortDescendingData: "true"
        // Commands already seeded from ipc-commands.json, so deleted ones stay deleted
        property string seededIpcData: "[]"
    }

    property FileView ipcFile: FileView {
        path: Quickshell.shellDir + "/ext/ipc-commands.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.mergeIpcCommands()
    }

    function _parseJson(raw, fallback, label) {
        try {
            return JSON.parse(raw)
        } catch (e) {
            console.warn("Failed to load " + label + ":", e)
            return fallback
        }
    }

    function load() {
        const loadedNotes = _parseJson(store.data, [], "notes")
        notes = loadedNotes.map(function(note) {
            if (note.subtext === undefined) note.subtext = ""
            return note
        })

        const loadedCategories = _parseJson(store.categoriesData, ["notes"], "categories")
        if (loadedCategories.indexOf("notes") === -1)
            loadedCategories.unshift("notes")
        categories = loadedCategories

        categoryCommands = _parseJson(store.categoryCommandsData, {}, "category commands")
        categoryKeepOpen = _parseJson(store.categoryKeepOpenData, {}, "category keep-open settings")
        sortDescending = store.sortDescendingData === "true"
        currentCategory = store.currentCategoryData || "notes"

        loaded = true
        mergeIpcCommands()
    }

    function _normCmd(s) {
        return s.trim().split(/\s+/).join(" ")
    }

    function _refreshSubtext(updated, idx, subtext) {
        const note = updated[idx]
        const old = note.subtext || ""
        const base = subtext.split(" · ")[0]
        if (old === subtext || (old !== "" && old !== base && old.indexOf(base + " · ") !== 0))
            return false
        updated[idx] = {
            id: note.id,
            text: note.text,
            subtext: subtext,
            time: note.time,
            category: note.category
        }
        return true
    }

    function _ensureIpcCategory() {
        if (categories.indexOf(ipcCategory) !== -1) return
        categories = categories.concat([ipcCategory])
        const newCommands = JSON.parse(JSON.stringify(categoryCommands))
        newCommands[ipcCategory] = "$text"
        categoryCommands = newCommands
        const newKeepOpen = JSON.parse(JSON.stringify(categoryKeepOpen))
        newKeepOpen[ipcCategory] = false
        categoryKeepOpen = newKeepOpen
    }

    function _indexPresentIpc() {
        const present = {}
        for (let i = 0; i < notes.length; i++) {
            if (notes[i].category === ipcCategory) present[_normCmd(notes[i].text)] = i
        }
        return present
    }

    function mergeIpcCommands() {
        if (!loaded) return
        let entries
        try { entries = JSON.parse(ipcFile.text()) } catch (e) { return }
        const seeded = _parseJson(store.seededIpcData, [], "seeded ipc")
        const present = _indexPresentIpc()
        const added = []
        const updated = notes.slice()
        const newSeeded = seeded.slice()
        let changed = false

        for (let j = 0; j < entries.length; j++) {
            const cmd = _normCmd(entries[j].text)
            const subtext = entries[j].subtext || ""
            if (seeded.indexOf(cmd) === -1) newSeeded.push(cmd)
            if (present[cmd] !== undefined) {
                if (_refreshSubtext(updated, present[cmd], subtext)) changed = true
                continue
            }
            if (seeded.indexOf(cmd) !== -1) continue
            added.push({
                id: Date.now() + Math.random(),
                text: cmd,
                subtext: subtext,
                time: Date.now() - j,
                category: ipcCategory
            })
        }
        if (added.length === 0 && !changed && newSeeded.length === seeded.length) return

        _ensureIpcCategory()
        notes = added.concat(updated)
        store.seededIpcData = JSON.stringify(newSeeded)
        save()
    }

    function save() {
        store.data = JSON.stringify(notes)
        store.categoriesData = JSON.stringify(categories)
        store.categoryCommandsData = JSON.stringify(categoryCommands)
        store.categoryKeepOpenData = JSON.stringify(categoryKeepOpen)
        store.sortDescendingData = sortDescending.toString()
        store.currentCategoryData = currentCategory
    }

    function add(text, category, subtext) {
        if (text.trim() === "") return
        const cat = category || currentCategory
        const newNotes = notes.slice()
        newNotes.unshift({
            id: Date.now() + Math.random(),
            text: text,
            subtext: subtext || "",
            time: Date.now(),
            category: cat
        })
        notes = newNotes
        save()
    }

    function updateNote(index, text, subtext, category) {
        if (index < 0 || index >= notes.length) return
        if (text.trim() === "") return

        const newNotes = notes.slice()
        newNotes[index] = {
            id: newNotes[index].id,
            text: text,
            subtext: subtext || "",
            time: newNotes[index].time,
            category: category || newNotes[index].category
        }
        notes = newNotes
        save()
    }

    function remove(index) {
        const newNotes = notes.slice()
        newNotes.splice(index, 1)
        notes = newNotes
        save()
    }

    function addCategory(categoryName) {
        if (categoryName.trim() === "") return
        if (categories.indexOf(categoryName) !== -1) return

        const newCategories = categories.slice()
        newCategories.push(categoryName)
        categories = newCategories

        const newCommands = JSON.parse(JSON.stringify(categoryCommands))
        newCommands[categoryName] = ""
        categoryCommands = newCommands

        const newKeepOpen = JSON.parse(JSON.stringify(categoryKeepOpen))
        newKeepOpen[categoryName] = false
        categoryKeepOpen = newKeepOpen

        save()
    }

    function copy(text) {
        Quickshell.execDetached(["wl-copy", "--", text])
    }

    function _execTokens(text, keepOpen) {
        const argv = String(text || "").trim().split(/\s+/).filter(s => s.length > 0)
        if (argv.length === 0) return
        const cmd = keepOpen ? ["ghostty", "--wait-after-command=true", "-e"].concat(argv) : argv
        Quickshell.execDetached(cmd)
    }

    function _execShell(command, text, keepOpen) {
        // Pass note text as positional "$1" instead of splicing into sh -c.
        const finalCommand = command.replace(/"\$(?:text|note)"|\$(?:text|note)/g, '"$1"')
        const cmd = keepOpen
            ? ["ghostty", "--wait-after-command=true", "-e", "sh", "-c", finalCommand, "sh", text]
            : ["sh", "-c", finalCommand, "sh", text]
        Quickshell.execDetached(cmd)
    }

    function executeNote(note) {
        if (!note) return
        const command = (categoryCommands[note.category] || "").trim()
        const keepOpen = categoryKeepOpen[note.category] || false

        if (command === "") {
            const extra = (note.subtext && note.subtext.trim() !== "") ? ("\n\n" + note.subtext) : ""
            copy(note.text + extra)
            return
        }
        // IPC Toggle notes store a full command string with "$text" as the
        // template; execute its tokens directly without a shell.
        if (command === "$text" || command === "$note") {
            _execTokens(note.text, keepOpen)
            return
        }
        _execShell(command, note.text, keepOpen)
    }

    function removeCategory(categoryName) {
        if (categoryName === "notes") return
        const newCategories = categories.slice()
        const index = newCategories.indexOf(categoryName)
        if (index === -1) return

        newCategories.splice(index, 1)
        categories = newCategories

        const newCommands = JSON.parse(JSON.stringify(categoryCommands))
        delete newCommands[categoryName]
        categoryCommands = newCommands

        const newKeepOpen = JSON.parse(JSON.stringify(categoryKeepOpen))
        delete newKeepOpen[categoryName]
        categoryKeepOpen = newKeepOpen

        notes = notes.filter(n => n.category !== categoryName)
        if (currentCategory === categoryName)
            currentCategory = "notes"
        save()
    }

    function setCategoryCommand(categoryName, command) {
        if (!categoryName) return
        const newCommands = JSON.parse(JSON.stringify(categoryCommands))
        newCommands[categoryName] = command
        categoryCommands = newCommands
        save()
    }

    function setCategoryKeepOpen(categoryName, keepOpen) {
        if (!categoryName) return
        const newKeepOpen = JSON.parse(JSON.stringify(categoryKeepOpen))
        newKeepOpen[categoryName] = keepOpen
        categoryKeepOpen = newKeepOpen
        save()
    }

    function setCurrentCategory(categoryName) {
        currentCategory = categoryName
        save()
    }

    function toggleSortOrder() {
        sortDescending = !sortDescending
        save()
    }

    function getNotesForCategory(categoryName) {
        const filtered = notes.filter(n => n.category === categoryName)
        return sortDescending ? filtered : filtered.slice().reverse()
    }

    function findNoteIndex(noteId) {
        for (let i = 0; i < notes.length; i++) {
            if (notes[i].id === noteId) return i
        }
        return -1
    }

    Component.onCompleted: load()
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."
import "../../modules"
import "../dash"
import qs.ext.services as Services

Item {
    id: tab
    required property Theme root
    required property M3Palette m3

    property string query: ""

    ListModel { id: catModel }
    ListModel { id: notesModel }

    function rebuildCategories() {
        catModel.clear()
        var cats = Services.Notes.categories
        for (var i = 0; i < cats.length; i++) {
            catModel.append({ name: String(cats[i]) })
        }
    }

    function matchesQuery(text, subtext, needle) {
        if (needle === "") return true
        if (text.toLowerCase().indexOf(needle) >= 0) return true
        return subtext.toLowerCase().indexOf(needle) >= 0
    }

    function appendNoteRow(note, hasCmd, needle) {
        var txt = String(note.text ? note.text : "")
        var sub = String(note.subtext ? note.subtext : "")
        if (!matchesQuery(txt, sub, needle)) return
        notesModel.append({
            noteId: Number(note.id),
            text: txt,
            subtext: sub,
            hasCommand: hasCmd
        })
    }

    function rebuildNotes() {
        notesModel.clear()
        var cat = Services.Notes.currentCategory
        var items = Services.Notes.getNotesForCategory(cat)
        var cmd = Services.Notes.categoryCommands[cat]
        var hasCmd = !!(cmd && String(cmd).trim() !== "")
        var needle = tab.query.trim().toLowerCase()
        for (var i = 0; i < items.length; i++) {
            appendNoteRow(items[i], hasCmd, needle)
        }
    }

    function runNoteById(noteId) {
        var idx = Services.Notes.findNoteIndex(noteId)
        if (idx < 0) return
        Services.Notes.executeNote(Services.Notes.notes[idx])
    }

    function deleteNoteById(noteId) {
        var idx = Services.Notes.findNoteIndex(noteId)
        if (idx < 0) return
        Services.Notes.remove(idx)
    }

    function submitNewNote() {
        var txt = addField.text.trim()
        if (txt === "") return
        Services.Notes.add(txt, Services.Notes.currentCategory, "")
        addField.text = ""
    }

    Component.onCompleted: {
        rebuildCategories()
        rebuildNotes()
    }

    Connections {
        target: Services.Notes
        function onCategoriesChanged() { tab.rebuildCategories() }
        function onNotesChanged() { tab.rebuildNotes() }
        function onCurrentCategoryChanged() { tab.rebuildNotes() }
        function onSortDescendingChanged() { tab.rebuildNotes() }
    }

    Column {
        anchors.fill: parent
        spacing: 10

        Row {
            id: catRow
            width: parent.width
            spacing: 6

            Flow {
                width: parent.width - sortBtn.width - 8
                spacing: 6
                Repeater {
                    model: catModel
                    delegate: DButton {
                        id: catChip
                        required property string name
                        dash: tab.m3
                        height: 30
                        label: catChip.name
                        checked: Services.Notes.currentCategory === catChip.name
                        onClicked: Services.Notes.setCurrentCategory(catChip.name)
                    }
                }
            }

            DButton {
                id: sortBtn
                dash: tab.m3
                height: 30
                icon: Services.Notes.sortDescending ? "arrow_downward" : "arrow_upward"
                onClicked: Services.Notes.toggleSortOrder()
            }
        }

        Row {
            id: inputRow
            width: parent.width
            spacing: 8

            ToolField {
                id: searchField
                width: Math.round((parent.width - 8) * 0.44)
                height: 32
                root: tab.root
                placeholder: "Search notes & commands…"
                onTextChanged: {
                    tab.query = text
                    tab.rebuildNotes()
                }
            }

            ToolField {
                id: addField
                width: parent.width - searchField.width - addBtn.width - 16
                height: 32
                root: tab.root
                placeholder: "New note in " + Services.Notes.currentCategory + "…"
                onAccepted: tab.submitNewNote()
            }

            DButton {
                id: addBtn
                dash: tab.m3
                height: 32
                icon: "add"
                label: "Add"
                onClicked: tab.submitNewNote()
            }
        }

        ListView {
            id: listView
            width: parent.width
            height: Math.max(0, parent.height - catRow.height - inputRow.height - 20)
            model: notesModel
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                id: rowCard
                required property real noteId
                required property string text
                required property string subtext
                required property bool hasCommand

                width: listView.width
                height: Math.max(48, textCol.implicitHeight + 18)
                radius: 12
                color: rowMa.containsMouse ? tab.m3.surfaceContainerHigh : tab.m3.surfaceContainer

                MouseArea {
                    id: rowMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (rowCard.hasCommand) tab.runNoteById(rowCard.noteId)
                        else Services.Notes.copy(rowCard.text)
                    }
                }

                Column {
                    id: textCol
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: actionsRow.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    UiText {
                        width: parent.width
                        text: rowCard.text
                        color: tab.m3.onSurface
                        font.family: tab.root.mono
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                    UiText {
                        width: parent.width
                        visible: rowCard.subtext !== ""
                        text: rowCard.subtext
                        color: tab.m3.onSurfaceVariant
                        font.family: tab.root.mono
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }

                Row {
                    id: actionsRow
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    DButton {
                        visible: rowCard.hasCommand
                        dash: tab.m3
                        height: 28
                        icon: "play_arrow"
                        onClicked: tab.runNoteById(rowCard.noteId)
                    }
                    DButton {
                        dash: tab.m3
                        height: 28
                        icon: "content_copy"
                        onClicked: Services.Notes.copy(rowCard.text)
                    }
                    DButton {
                        dash: tab.m3
                        height: 28
                        icon: "delete"
                        onClicked: tab.deleteNoteById(rowCard.noteId)
                    }
                }
            }
        }
    }
}

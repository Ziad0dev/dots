pragma ComponentBehavior: Bound

import QtQuick
import "../../modules"
import qs.ext.services as Ext

Column {
    id: notesSec
    required property QtObject root
    required property string selKey
    required property string selLabel
    required property variant selNotes
    signal closeRequested()

    spacing: 10
    visible: selKey !== ""

    function focusInput() { noteInput.forceActiveFocus() }
    function clearInput() { noteInput.text = "" }

    Rectangle { width: parent.width; height: 1; color: notesSec.root.sep }

    Item {
        width: parent.width
        height: 16
        UiText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: notesSec.selLabel
            color: notesSec.root.sumiHi
            font.family: notesSec.root.mono
            font.pixelSize: 10
            font.letterSpacing: 1
        }
        UiText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: notesSec.selNotes.length > 0
                ? notesSec.selNotes.length + (notesSec.selNotes.length === 1 ? " note" : " notes")
                : ""
            color: notesSec.root.sumi
            font.family: notesSec.root.mono
            font.pixelSize: 10
        }
    }

    Repeater {
        model: notesSec.selNotes
        delegate: Item {
            id: noteRow
            required property variant modelData
            width: notesSec.width
            height: Math.max(20, noteText.implicitHeight + 4)
            UiText {
                id: noteText
                anchors { left: parent.left; right: repeatBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                text: "⸸ " + noteRow.modelData.text
                color: notesSec.root.ink
                font.family: notesSec.root.mono
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
            UiText {
                id: repeatBtn
                anchors { right: delBtn.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                text: "↻"
                color: noteRow.modelData.repeat === "yearly" ? notesSec.root.seal
                     : repMa.containsMouse ? notesSec.root.ink : notesSec.root.sumi
                font.pixelSize: 12
                MouseArea {
                    id: repMa
                    anchors.fill: parent; anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Ext.CalendarNotes.toggleRepeat(noteRow.modelData.id)
                }
            }
            UiText {
                id: delBtn
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: "✕"
                color: delMa.containsMouse ? notesSec.root.seal : notesSec.root.sumi
                font.pixelSize: 10
                MouseArea {
                    id: delMa
                    anchors.fill: parent; anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Ext.CalendarNotes.remove(noteRow.modelData.id)
                }
            }
        }
    }

    // add a note (Enter; Shift+Enter: every year on this day)
    Rectangle {
        width: parent.width
        height: 26
        radius: notesSec.root.tileRadius
        visible: !notesSec.root.popout.hoverMode
        color: notesSec.root.fillIdle
        border.width: 1
        border.color: noteInput.activeFocus ? notesSec.root.seal : notesSec.root.sep
        TextInput {
            id: noteInput
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
            verticalAlignment: TextInput.AlignVCenter
            color: notesSec.root.ink
            font.family: notesSec.root.mono
            font.pixelSize: 11
            selectByMouse: true
            selectionColor: notesSec.root.seal
            clip: true
            Keys.onReturnPressed: function (e) {
                Ext.CalendarNotes.add(notesSec.selKey, text, (e.modifiers & Qt.ShiftModifier) !== 0)
                text = ""
            }
            Keys.onEnterPressed: function (e) {
                Ext.CalendarNotes.add(notesSec.selKey, text, (e.modifiers & Qt.ShiftModifier) !== 0)
                text = ""
            }
            Keys.onEscapePressed: notesSec.closeRequested()
            UiText {
                anchors.verticalCenter: parent.verticalCenter
                visible: noteInput.text === ""
                text: "add a note · ⇧⏎ yearly"
                color: notesSec.root.sumi
                font: noteInput.font
            }
        }
    }
}

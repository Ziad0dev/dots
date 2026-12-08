pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Rectangle {
    id: field
    required property Theme root
    required property color island
    required property int tab
    required property bool loading
    required property bool confirmWipe
    required property int historyCount
    required property int emojiCount
    required property int kaomojiCount
    required property int gridColumns
    property string query: ""

    signal tabSelected(int nextTab)
    signal wipeClicked()
    signal closeRequested()
    signal moveRequested(int delta)
    signal activateRequested()
    signal deleteRequested()

    height: 42
    radius: 6
    color: island
    border.width: 1
    border.color: root.sep

    function resetFocus(): void {
        input.text = ""
        input.forceActiveFocus()
    }

    function placeholderText(): string {
        if (tab === 1)
            return "search emoji · " + emojiCount
        if (tab === 2)
            return "search kaomoji · " + kaomojiCount
        return loading ? "loading clipboard history…" : "search clipboard · " + historyCount + " entries"
    }

    function handlePickerKey(key: int): bool {
        if (key === Qt.Key_Return || key === Qt.Key_Enter) { activateRequested(); return true }
        if (key === Qt.Key_Left) { moveRequested(-1); return true }
        if (key === Qt.Key_Right) { moveRequested(1); return true }
        if (key === Qt.Key_Down) { moveRequested(gridColumns); return true }
        if (key === Qt.Key_Up) { moveRequested(-gridColumns); return true }
        return key === Qt.Key_Delete
    }

    function handleHistoryKey(key: int, mods: int): bool {
        if (key === Qt.Key_Down || (key === Qt.Key_N && (mods & Qt.ControlModifier))) { moveRequested(1); return true }
        if (key === Qt.Key_Up || (key === Qt.Key_P && (mods & Qt.ControlModifier))) { moveRequested(-1); return true }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) { activateRequested(); return true }
        if (key === Qt.Key_Delete) { deleteRequested(); return true }
        if (key === Qt.Key_PageDown) { moveRequested(8); return true }
        if (key === Qt.Key_PageUp) { moveRequested(-8); return true }
        return false
    }

    function handleKey(key: int, mods: int): bool {
        if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
            tabSelected(tab + (key === Qt.Key_Tab ? 1 : -1))
            return true
        }
        if (key === Qt.Key_Escape) {
            closeRequested()
            return true
        }
        return tab !== 0 ? handlePickerKey(key) : handleHistoryKey(key, mods)
    }

    ListModel {
        id: tabsModel
        ListElement { label: "clipboard" }
        ListElement { label: "emoji" }
        ListElement { label: "kaomoji" }
    }

    IconText {
        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
        text: ""
        font.pixelSize: 18
        color: field.root.sumiHi
    }

    TextInput {
        id: input
        anchors {
            left: parent.left; leftMargin: 40
            right: tabRow.left; rightMargin: 10
            verticalCenter: parent.verticalCenter
        }
        focus: true
        color: field.root.ink
        font.family: field.root.mono
        font.pixelSize: 14
        selectByMouse: true
        selectionColor: field.root.seal
        clip: true
        onTextChanged: field.query = text

        Text {
            anchors.fill: parent
            visible: input.text === ""
            textFormat: Text.PlainText
            text: field.placeholderText()
            font: input.font
            color: field.root.sumiHi
            verticalAlignment: Text.AlignVCenter
        }

        Keys.onPressed: (e) => {
            if (field.handleKey(e.key, e.modifiers))
                e.accepted = true
        }
    }

    Row {
        id: tabRow
        anchors {
            right: wipeButton.visible ? wipeButton.left : parent.right
            rightMargin: 8
            verticalCenter: parent.verticalCenter
        }
        spacing: 4

        Repeater {
            model: tabsModel
            delegate: Rectangle {
                id: tabBtn
                required property int index
                required property string label
                width: tabLabel.implicitWidth + 14
                height: 26
                radius: field.root.tileRadius
                color: field.tab === index ? field.root.fillActive : (tabMa.containsMouse ? field.root.fillHover : "transparent")
                border.color: field.tab === index ? field.root.seal : field.root.sep
                border.width: 1

                UiText {
                    id: tabLabel
                    anchors.centerIn: parent
                    text: tabBtn.label
                    color: field.tab === tabBtn.index ? field.root.ink : field.root.sumiHi
                    font.family: field.root.mono
                    font.pixelSize: 10
                }

                MouseArea {
                    id: tabMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        field.tabSelected(tabBtn.index)
                        input.forceActiveFocus()
                    }
                }
            }
        }
    }

    Rectangle {
        id: wipeButton
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        width: wipeLabel.implicitWidth + 18
        height: 26
        radius: field.root.tileRadius
        visible: field.tab === 0 && field.historyCount > 0
        color: field.confirmWipe ? Qt.rgba(field.root.sealRaw.r, field.root.sealRaw.g, field.root.sealRaw.b, 0.18)
            : (wipeMa.containsMouse ? field.root.fillHover : "transparent")
        border.color: field.confirmWipe || wipeMa.containsMouse ? field.root.sealRaw : field.root.sep
        border.width: 1

        UiText {
            id: wipeLabel
            anchors.centerIn: parent
            text: field.confirmWipe ? "confirm wipe" : "wipe"
            color: field.confirmWipe ? field.root.sealRaw : field.root.sumiHi
            font.family: field.root.mono
            font.pixelSize: 10
        }

        MouseArea {
            id: wipeMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: field.wipeClicked()
        }
    }
}

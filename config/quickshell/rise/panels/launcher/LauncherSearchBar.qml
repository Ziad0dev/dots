pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

Item {
    id: searchBar
    required property Theme root
    required property bool showResults
    required property bool actionMode
    required property bool menuMode
    required property int menuDepth
    required property string menuTitle
    required property string calcResult
    property string query: ""

    signal closeRequested()
    signal backRequested()
    signal moveRequested(int delta)
    signal launchRequested()

    function resetFocus(): void {
        input.text = ""
        input.forceActiveFocus()
    }

    function clearText(): void {
        input.text = ""
    }

    function handleKey(key: int, mods: int): bool {
        if (key === Qt.Key_Escape) { closeRequested(); return true }
        if (key === Qt.Key_Backspace && input.text === "" && menuMode && menuDepth > 0) { backRequested(); return true }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) { launchRequested(); return true }
        return handleNavKey(key, mods)
    }

    function handleNavKey(key: int, mods: int): bool {
        if (key === Qt.Key_Down || (key === Qt.Key_N && (mods & Qt.ControlModifier))) { moveRequested(1); return true }
        if (key === Qt.Key_Up || (key === Qt.Key_P && (mods & Qt.ControlModifier))) { moveRequested(-1); return true }
        if (key === Qt.Key_PageDown) { moveRequested(7); return true }
        if (key === Qt.Key_PageUp) { moveRequested(-7); return true }
        return false
    }

    IconText {
        id: leadIcon
        anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
        text: searchBar.calcResult !== "" ? "calculate"
            : searchBar.actionMode ? "terminal"
            : searchBar.menuMode ? "menu"
            : "search"
        font.pixelSize: 22
        color: searchBar.showResults ? searchBar.root.seal : searchBar.root.sumiHi
        Behavior on color { CAnim { ms: 140 } }
    }

    TextInput {
        id: input
        anchors {
            left: leadIcon.right; leftMargin: 14
            right: rightAffordance.left; rightMargin: 10
            verticalCenter: parent.verticalCenter
        }
        focus: true
        color: searchBar.root.ink
        font.family: searchBar.root.mono
        font.pixelSize: 16
        selectByMouse: true
        selectionColor: searchBar.root.seal
        clip: true
        onTextChanged: searchBar.query = text

        Text {
            anchors.fill: parent
            visible: input.text === ""
            textFormat: Text.PlainText
            text: searchBar.menuMode
                ? searchBar.menuTitle + (searchBar.menuDepth > 0 ? "  ·  ⌫ back" : "  ·  type to search")
                : "Search apps, math, > actions…"
            font: input.font
            color: searchBar.root.sumi
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }

        Keys.onPressed: (e) => {
            if (searchBar.handleKey(e.key, e.modifiers))
                e.accepted = true
        }
    }

    Row {
        id: rightAffordance
        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
        spacing: 8

        UiText {
            visible: searchBar.calcResult !== ""
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "= " + searchBar.calcResult
            color: searchBar.root.seal
            font.family: searchBar.root.mono
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }

        Item {
            visible: input.text !== ""
            width: 24
            height: 24
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.fill: parent
                radius: 12
                color: clearMa.containsMouse ? searchBar.root.fillHover : "transparent"
            }

            IconText {
                anchors.centerIn: parent
                text: "close"
                font.pixelSize: 15
                color: clearMa.containsMouse ? searchBar.root.ink : searchBar.root.sumi
            }

            MouseArea {
                id: clearMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: searchBar.resetFocus()
            }
        }
    }
}

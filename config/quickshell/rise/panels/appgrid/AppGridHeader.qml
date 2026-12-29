pragma ComponentBehavior: Bound

import QtQuick
import "../.."
import "../../modules"

// Integrated top search bar + horizontal category tabs for the floating App Grid card.
Item {
    id: hdr

    required property Theme root
    required property ListModel catsModel
    required property string category
    required property int appCount
    required property bool panelOpen

    property string query: ""

    signal queryEdited(string text)
    signal categoryPicked(string catId)
    signal keyPressed(int key, int mods)

    implicitHeight: searchRow.height + (catStrip.visible ? 1 + catStrip.height : 0)

    function focusSearch(): void {
        searchInput.forceActiveFocus()
    }

    function clearSearch(): void {
        searchInput.text = ""
        searchInput.forceActiveFocus()
    }

    function hasQuery(): bool {
        return searchInput.text !== ""
    }

    Item {
        id: searchRow
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 54

        IconText {
            id: searchGlyph
            anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
            text: "apps"
            font.pixelSize: 21
            color: hdr.query !== "" ? hdr.root.seal : hdr.root.sumiHi
            Behavior on color { CAnim { ms: 130 } }
        }

        TextInput {
            id: searchInput
            anchors {
                left: searchGlyph.right; leftMargin: 12
                right: rightControls.left; rightMargin: 10
                verticalCenter: parent.verticalCenter
            }
            focus: hdr.panelOpen
            color: hdr.root.ink
            font.family: hdr.root.mono
            font.pixelSize: 15
            selectByMouse: true
            selectionColor: hdr.root.seal
            clip: true
            onTextChanged: {
                hdr.query = text
                hdr.queryEdited(text)
            }

            Text {
                anchors.fill: parent
                visible: searchInput.text === ""
                textFormat: Text.PlainText
                text: "Filter applications…"
                font: searchInput.font
                color: hdr.root.sumi
                verticalAlignment: Text.AlignVCenter
            }

            Keys.onPressed: (e) => {
                hdr.keyPressed(e.key, e.modifiers)
                if (e.key === Qt.Key_Escape || e.key === Qt.Key_Return || e.key === Qt.Key_Enter
                    || e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab
                    || e.key === Qt.Key_Left || e.key === Qt.Key_Right
                    || e.key === Qt.Key_Up || e.key === Qt.Key_Down
                    || e.key === Qt.Key_PageUp || e.key === Qt.Key_PageDown)
                    e.accepted = true
            }
        }

        Row {
            id: rightControls
            anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
            spacing: 8

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 22
                width: countTxt.implicitWidth + 14
                radius: 11
                color: Qt.rgba(hdr.root.ink.r, hdr.root.ink.g, hdr.root.ink.b, 0.08)

                UiText {
                    id: countTxt
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(hdr.appCount)
                    color: hdr.root.sumiHi
                    font.family: hdr.root.mono
                    font.pixelSize: 10
                }
            }

            Item {
                visible: searchInput.text !== ""
                width: 24; height: 24
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    anchors.fill: parent; radius: 12
                    color: clearMa.containsMouse ? hdr.root.fillHover : "transparent"
                }
                IconText {
                    anchors.centerIn: parent
                    text: "close"; font.pixelSize: 15
                    color: clearMa.containsMouse ? hdr.root.ink : hdr.root.sumi
                }
                MouseArea {
                    id: clearMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: hdr.clearSearch()
                }
            }
        }
    }

    Rectangle {
        id: topRule
        anchors { top: searchRow.bottom; left: parent.left; right: parent.right; leftMargin: 16; rightMargin: 16 }
        height: 1
        color: hdr.root.sep
    }

    Flickable {
        id: catStrip
        visible: hdr.query.trim() === ""
        anchors {
            top: topRule.bottom
            left: parent.left; right: parent.right
            leftMargin: 14; rightMargin: 14
        }
        height: 44
        contentWidth: catRow.implicitWidth
        contentHeight: height
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds

        Row {
            id: catRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Repeater {
                model: hdr.catsModel
                delegate: Rectangle {
                    id: pill
                    required property string catId
                    required property string label
                    required property string glyph
                    readonly property bool isCurrent: hdr.category === catId

                    height: 28
                    width: pillContent.implicitWidth + 18
                    radius: 14
                    color: isCurrent
                        ? hdr.root.fillActive
                        : (pillMa.containsMouse ? hdr.root.fillHover : "transparent")
                    border.width: isCurrent ? 1 : 0
                    border.color: Qt.rgba(hdr.root.seal.r, hdr.root.seal.g, hdr.root.seal.b, 0.45)
                    Behavior on color { CAnim { ms: 110 } }

                    Row {
                        id: pillContent
                        anchors.centerIn: parent
                        spacing: 5

                        IconText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pill.glyph
                            fill: pill.isCurrent ? 1 : 0
                            font.pixelSize: 14
                            color: pill.isCurrent ? hdr.root.seal : hdr.root.sumi
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: pill.label
                            font.family: hdr.root.mono
                            font.pixelSize: 11
                            font.weight: pill.isCurrent ? Font.DemiBold : Font.Normal
                            color: pill.isCurrent ? hdr.root.ink : hdr.root.sumiHi
                        }
                    }

                    MouseArea {
                        id: pillMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            hdr.categoryPicked(pill.catId)
                            hdr.focusSearch()
                        }
                    }
                }
            }
        }
    }
}

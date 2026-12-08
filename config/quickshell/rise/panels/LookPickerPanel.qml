pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../modules"

// Occult/grimoire picker for Hyprland animations (SUPER+ALT+A) and screen
// shaders (SUPER+ALT+S), replacing plain fuzzel whenever Rise is running.
// Invoked via `qs -c rise ipc call look anim|shader` (and by `dots-look`).
PanelWindow {
    id: picker
    required property QtObject root

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-look-picker"
    WlrLayershell.keyboardFocus: root.isPanelOpen("lookPicker") ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property bool loaded: false
    Component.onCompleted: loaded = true
    property real reveal: loaded && root.isPanelOpen("lookPicker") ? 1 : 0
    Behavior on reveal {
        Anim { kind: root.isPanelOpen("lookPicker") ? "spatial" : "exit" }
    }
    visible: reveal > 0.001

    readonly property string kind: root.lookPickerKind === "shader" ? "shader" : "anim"
    readonly property string titleText: kind === "shader" ? "Shaders" : "Animations"
    readonly property string subtitleText: kind === "shader" ? "Post-processing screen shaders" : "Window & workspace motion presets"

    property variant allItems: []
    property string currentItem: ""
    property string query: ""
    property int sel: 0

    readonly property variant filtered: {
        var q = query.trim().toLowerCase()
        if (q === "") return allItems
        return allItems.filter(function (name) {
            return String(name).toLowerCase().indexOf(q) >= 0
        })
    }
    onFilteredChanged: {
        if (sel >= filtered.length) sel = Math.max(0, filtered.length - 1)
    }

    onVisibleChanged: {
        if (visible) {
            query = ""
            searchInput.text = ""
            refresh()
            searchInput.forceActiveFocus()
        }
    }
    onKindChanged: if (visible) refresh()

    function refresh() {
        listProc.running = false
        curProc.running = false
        listProc.running = true
        curProc.running = true
    }

    function applySelection(name) {
        if (!name) return
        currentItem = name
        Quickshell.execDetached(["dots-look", kind, name])
        root.closePanel("lookPicker")
    }

    Process {
        id: listProc
        command: ["dots-look", picker.kind, "list"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text || "").split("\n")
                    .map(function (s) { return s.trim() })
                    .filter(Boolean)
                picker.allItems = lines
                var idx = lines.indexOf(picker.currentItem)
                picker.sel = idx >= 0 ? idx : 0
            }
        }
    }

    Process {
        id: curProc
        command: ["dots-look", picker.kind]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                picker.currentItem = String(this.text || "").trim()
                var idx = picker.filtered.indexOf(picker.currentItem)
                if (idx >= 0) picker.sel = idx
            }
        }
    }

    // dimmed scrim
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, 0.45 * picker.reveal)
        MouseArea {
            anchors.fill: parent
            onClicked: root.closePanel("lookPicker")
        }
    }

    // centred grimoire card
    Rectangle {
        id: card
        anchors.centerIn: parent
        width: 390
        height: Math.min(parent.height - 120, Math.max(220, headerCol.implicitHeight + searchBox.height + Math.min(picker.filtered.length, 9) * 38 + 64))
        radius: root.glassMode ? 18 : 14
        color: root.cardFill
        border.width: 1
        border.color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.45)
        opacity: picker.reveal
        scale: 0.94 + 0.06 * picker.reveal
        PillShadow { theme: root; visible: root.styleShadow }

        // AMOLED liquid-glass top specular sheen (theme-aware)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, parent.radius - 1)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.paperIsDark ? 0.11 : 0.06) }
                GradientStop { position: 0.28; color: "transparent" }
            }
        }

        // subtle inner double-rule frame (grimoire border)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 5
            radius: parent.radius - 4
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.16)
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            // gothic header
            Column {
                id: headerCol
                width: parent.width
                spacing: 3

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: "✦"
                        color: root.seal
                        font.pixelSize: 11
                    }
                    Text {
                        textFormat: Text.PlainText
                        text: picker.titleText
                        color: root.ink
                        font.family: root.gothic
                        font.pixelSize: 26
                    }
                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: "✦"
                        color: root.seal
                        font.pixelSize: 11
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: picker.currentItem !== ""
                        ? picker.subtitleText + "  ·  " + picker.currentItem
                        : picker.subtitleText
                    color: root.sumi
                    font.family: "Cormorant Garamond"
                    font.italic: true
                    font.pixelSize: 13
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.28)
                }
            }

            // search well
            Rectangle {
                id: searchBox
                width: parent.width
                height: 34
                radius: 10
                color: root.bg
                border.width: 1
                border.color: searchInput.activeFocus ? root.seal : root.sep

                UiText {
                    id: searchGlyph
                    x: 11
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "◈"
                    color: root.seal
                    font.pixelSize: 11
                }

                TextInput {
                    id: searchInput
                    x: 28
                    width: parent.width - 38
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: root.ink
                    selectionColor: root.fillActive
                    selectedTextColor: root.ink
                    font.family: root.mono
                    font.pixelSize: 12
                    clip: true
                    onTextChanged: picker.query = text
                    Keys.onEscapePressed: root.closePanel("lookPicker")
                    Keys.onDownPressed: {
                        if (picker.filtered.length > 0)
                            picker.sel = (picker.sel + 1) % picker.filtered.length
                    }
                    Keys.onUpPressed: {
                        if (picker.filtered.length > 0)
                            picker.sel = (picker.sel - 1 + picker.filtered.length) % picker.filtered.length
                    }
                    Keys.onReturnPressed: {
                        if (picker.filtered.length > 0)
                            picker.applySelection(picker.filtered[picker.sel])
                    }
                    Keys.onEnterPressed: {
                        if (picker.filtered.length > 0)
                            picker.applySelection(picker.filtered[picker.sel])
                    }

                    UiText {
                        visible: searchInput.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: "Filter " + picker.titleText.toLowerCase() + "…"
                        color: root.sumi
                        font.family: root.mono
                        font.pixelSize: 11
                    }
                }
            }

            // preset list
            ListView {
                id: presetList
                width: parent.width
                height: parent.height - headerCol.implicitHeight - searchBox.height - 24
                clip: true
                spacing: 4
                model: picker.filtered
                currentIndex: picker.sel

                delegate: Rectangle {
                    id: row
                    required property variant modelData
                    required property int index
                    readonly property bool isSel: index === picker.sel
                    readonly property bool isCur: modelData === picker.currentItem

                    width: presetList.width
                    height: 34
                    radius: 9
                    color: isSel
                        ? root.fillActive
                        : rowMa.containsMouse ? root.fillHover : "transparent"
                    border.width: isSel ? 1 : 0
                    border.color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.55)
                    Behavior on color { CAnim { ms: 100 } }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 12
                        width: parent.width - 24
                        spacing: 8

                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: row.isCur ? "◈" : row.isSel ? "›" : "·"
                            color: row.isCur || row.isSel ? root.seal : root.sumi
                            font.family: root.mono
                            font.pixelSize: 12
                        }

                        UiText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - (curTag.visible ? curTag.width + 24 : 18)
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: String(row.modelData)
                            color: row.isSel || row.isCur ? root.ink : root.barValue
                            font.family: root.mono
                            font.pixelSize: 12
                            font.weight: row.isCur ? Font.DemiBold : Font.Normal
                        }

                        UiText {
                            id: curTag
                            visible: row.isCur
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "active"
                            color: root.seal
                            font.family: root.mono
                            font.pixelSize: 10
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: picker.sel = row.index
                        onClicked: picker.applySelection(row.modelData)
                    }
                }
            }
        }
    }
}

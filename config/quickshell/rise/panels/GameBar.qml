pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."
import "../modules"
import "gamebar"

// Game Bar: overlay over whatever runs on the focused monitor. A strip of
// widget buttons at the top and one card per open widget: capture, resources,
// tasks, media, sound.
PanelWindow {
    id: bar
    required property Theme root

    property ShellScreen openedOn: null
    Component.onCompleted: {
        openedOn = root.activePopupScreen
        loaded = true
    }

    Connections {
        target: bar.root
        function onActivePanelChanged() {
            if (bar.root.isPanelOpen("gameBar"))
                bar.openedOn = bar.root.activePopupScreen
        }
    }

    screen: openedOn
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-gamebar"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    mask: Region {
        item: strip
        Region { item: cardRow }
    }

    property bool loaded: false
    property bool capturing: false
    property real reveal: loaded && root.isPanelOpen("gameBar") && !capturing ? 1 : 0
    Behavior on reveal { Anim { kind: bar.root.isPanelOpen("gameBar") ? "spatial" : "exit" } }
    visible: reveal > 0.001

    readonly property list<string> widgetOrder: ["capture", "resources", "tasks", "media", "audio"]
    property list<string> openCards: ["resources", "media"]

    ListModel {
        id: widgetsModel
        ListElement { widgetId: "capture"; glyph: "photo_camera"; label: "Capture" }
        ListElement { widgetId: "resources"; glyph: "monitoring"; label: "Resources" }
        ListElement { widgetId: "tasks"; glyph: "list_alt"; label: "Tasks" }
        ListElement { widgetId: "media"; glyph: "music_note"; label: "Media" }
        ListElement { widgetId: "audio"; glyph: "volume_up"; label: "Sound" }
    }

    function isOpen(id: string): bool {
        for (let i = 0; i < openCards.length; i++) {
            if (openCards[i] === id)
                return true
        }
        return false
    }

    function toggleCard(id: string): void {
        const next = []
        for (let i = 0; i < openCards.length; i++)
            next.push(openCards[i])
        const idx = next.indexOf(id)
        if (idx >= 0)
            next.splice(idx, 1)
        else
            next.push(id)
        const ordered = []
        for (let j = 0; j < widgetOrder.length; j++) {
            if (next.indexOf(widgetOrder[j]) >= 0)
                ordered.push(widgetOrder[j])
        }
        openCards = ordered
        stateFile.setText(JSON.stringify({ cards: ordered }) + "\n")
    }

    function loadSavedCards(raw: string): void {
        try {
            const d = JSON.parse(raw)
            if (!d || !Array.isArray(d.cards))
                return
            const valid = []
            for (let i = 0; i < d.cards.length; i++) {
                if (widgetOrder.indexOf(d.cards[i]) >= 0)
                    valid.push(d.cards[i])
            }
            openCards = valid
        } catch (e) {}
    }

    FileView {
        id: stateFile
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/dots/gamebar.json"
        printErrors: false
        onLoaded: bar.loadSavedCards(text())
    }

    readonly property color panelFill: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, root.glassMode ? 0.62 : 0.9)
    readonly property color hair: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.35)

    Item {
        anchors.fill: parent
        opacity: bar.reveal

        Rectangle {
            id: strip
            anchors.horizontalCenter: parent.horizontalCenter
            y: 14 + (1 - bar.reveal) * -24
            width: stripRow.implicitWidth + 20
            height: 48
            radius: 24
            color: bar.panelFill
            border.width: 1
            border.color: bar.hair
            PillShadow { theme: bar.root; visible: bar.root.styleShadow }

            Row {
                id: stripRow
                anchors.centerIn: parent
                spacing: 4

                Repeater {
                    model: widgetsModel
                    delegate: Rectangle {
                        id: stripBtn
                        required property string widgetId
                        required property string glyph
                        readonly property bool on: bar.isOpen(widgetId)
                        width: 38
                        height: 38
                        radius: 19
                        color: on ? bar.root.fillActive : (wma.containsMouse ? bar.root.fillHover : "transparent")

                        IconText {
                            anchors.centerIn: parent
                            text: stripBtn.glyph
                            color: stripBtn.on ? bar.root.seal : bar.root.ink
                            font.pixelSize: 18
                        }

                        MouseArea {
                            id: wma
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bar.toggleCard(stripBtn.widgetId)
                        }
                    }
                }

                Rectangle {
                    width: 1
                    height: 24
                    anchors.verticalCenter: parent.verticalCenter
                    color: bar.hair
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 6
                    rightPadding: 6
                    textFormat: Text.PlainText
                    text: Qt.formatTime(clock.date, "HH:mm")
                    color: bar.root.ink
                    font.family: bar.root.mono
                    font.pixelSize: 14
                    SystemClock { id: clock; precision: SystemClock.Minutes }
                }

                Rectangle {
                    width: 38
                    height: 38
                    radius: 19
                    color: cma.containsMouse ? bar.root.fillHover : "transparent"

                    IconText {
                        anchors.centerIn: parent
                        text: "close"
                        color: bar.root.sumi
                        font.pixelSize: 18
                    }

                    MouseArea {
                        id: cma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bar.root.closePanel("gameBar")
                    }
                }
            }
        }

        Row {
            id: cardRow
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: strip.bottom
            anchors.topMargin: 12
            spacing: 12

            GameCaptureCard {
                root: bar.root
                panelFill: bar.panelFill
                hair: bar.hair
                visible: bar.isOpen("capture")
                onCaptureStarted: bar.capturing = true
                onCaptureEnded: bar.capturing = false
            }

            GameResourcesCard {
                root: bar.root
                panelFill: bar.panelFill
                hair: bar.hair
                visible: bar.isOpen("resources")
            }

            GameTasksCard {
                root: bar.root
                panelFill: bar.panelFill
                hair: bar.hair
                visible: bar.isOpen("tasks")
                pollActive: bar.visible && bar.isOpen("tasks")
            }

            GameMediaCard {
                root: bar.root
                panelFill: bar.panelFill
                hair: bar.hair
                visible: bar.isOpen("media")
            }

            GameAudioCard {
                root: bar.root
                panelFill: bar.panelFill
                hair: bar.hair
                visible: bar.isOpen("audio")
            }
        }
    }
}

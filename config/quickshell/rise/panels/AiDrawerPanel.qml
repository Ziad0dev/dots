pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import "../modules"
import "aidrawer"
import "aidrawer/AiClient.js" as AiClient

// In-shell local AI quick-drawer (SUPER+SHIFT+A, `ipc call ai toggle`):
// talks directly to local Ollama on 127.0.0.1:11434 over XMLHttpRequest with
// streaming replies, model switcher, and one-click wl-copy. Grows out of the
// right frame edge (FrameCard "right"). All model output is Text.PlainText.
PanelWindow {
    id: ai
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-ai"
    WlrLayershell.keyboardFocus: root.isPanelOpen("aiDrawer") ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property string apiBase: "http://127.0.0.1:11434"
    property list<string> models: ["qwen3.5:9b", "inkling-2-mini"]
    property string selectedModel: "qwen3.5:9b"
    property bool busy: false
    property string statusNote: ""

    // loaded on open (VariantRoot): start closed so the reveal animates
    property bool loaded: false
    Component.onCompleted: loaded = true
    Component.onDestruction: {
        AiClient.stopStream(ai)
        AiClient.abortTags()
    }

    property real reveal: loaded && root.isPanelOpen("aiDrawer") ? 1 : 0
    Behavior on reveal {
        Anim { kind: ai.root.isPanelOpen("aiDrawer") ? "spatial" : "exit" }
    }
    visible: reveal > 0.001
    onVisibleChanged: {
        if (visible) {
            AiClient.fetchModels(ai)
            inputField.forceActiveFocus()
        }
    }

    ListModel { id: messages }

    function cycleModel(): void {
        if (models.length === 0) return
        const idx = models.indexOf(selectedModel)
        selectedModel = models[(idx + 1) % models.length]
    }

    function stopStream(): void {
        AiClient.stopStream(ai)
    }

    function clearChat(): void {
        AiClient.stopStream(ai)
        messages.clear()
        statusNote = ""
    }

    function sendPrompt(): void {
        const text = String(inputField.text || "").trim()
        if (text === "" || busy) return
        inputField.text = ""
        AiClient.sendPrompt(ai, messages, chatView, text)
    }

    MouseArea {
        anchors.fill: parent
        onClicked: ai.root.closePanel("aiDrawer")
    }

    FrameCard { root: ai.root; card: card; reveal: ai.reveal; edge: "right" }
    Rectangle {
        id: card
        width: 440
        height: Math.min(parent.height - 96, 720)
        x: parent.width - width - (ai.root.frameOn ? ai.root.frameThickness : 8)
        y: Math.round((parent.height - height) / 2)
        radius: ai.reveal > 0.001 ? ai.root.panelRadius : 0
        color: ai.root.frameCardBg
        border.color: ai.root.pillBorder
        border.width: ai.root.frameCardBorderW
        PillShadow { theme: ai.root; visible: ai.root.styleShadow && !ai.root.frameOn }

        opacity: ai.reveal
        transform: Translate { x: (1 - ai.reveal) * 64 }

        // AMOLED liquid-glass top specular sheen (theme-aware)
        Rectangle {
            visible: !ai.root.frameOn || ai.root.glassMode
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, parent.radius - 1)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(ai.root.ink.r, ai.root.ink.g, ai.root.ink.b, ai.root.paperIsDark ? 0.10 : 0.05) }
                GradientStop { position: 0.25; color: "transparent" }
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            Row {
                id: headerRow
                width: parent.width
                height: 30
                spacing: 8

                UiText {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "Local AI"
                    color: ai.root.ink
                    font.family: ai.root.mono
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(220, modelLbl.implicitWidth + 18)
                    height: 24
                    radius: 12
                    color: modelMa.containsMouse ? ai.root.fillActive : ai.root.fillIdle
                    border.width: 1
                    border.color: ai.root.sep
                    Behavior on color { CAnim { ms: 120 } }

                    UiText {
                        id: modelLbl
                        anchors.centerIn: parent
                        width: parent.width - 14
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        textFormat: Text.PlainText
                        text: ai.selectedModel
                        color: ai.root.seal
                        font.family: ai.root.mono
                        font.pixelSize: 10
                    }
                    MouseArea {
                        id: modelMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ai.cycleModel()
                    }
                }

                Item { width: Math.max(4, parent.width - 280); height: 1 }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48
                    height: 24
                    radius: 10
                    color: clearMa.containsMouse ? ai.root.fillHover : "transparent"
                    border.width: 1
                    border.color: ai.root.sep
                    UiText {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Clear"
                        color: ai.root.sumi
                        font.family: ai.root.mono
                        font.pixelSize: 10
                    }
                    MouseArea {
                        id: clearMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ai.clearChat()
                    }
                }
            }

            AiChatList {
                id: chatView
                root: ai.root
                messages: messages
                busy: ai.busy
                width: parent.width
                height: parent.height - headerRow.height - inputRow.height - (statusBanner.visible ? statusBanner.height + 12 : 0) - 24
            }

            UiText {
                id: statusBanner
                visible: ai.statusNote !== ""
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: ai.statusNote
                color: ai.root.barAlert
                font.family: ai.root.mono
                font.pixelSize: 10
            }

            Row {
                id: inputRow
                width: parent.width
                height: 38
                spacing: 8

                Rectangle {
                    width: parent.width - sendBtn.width - 8
                    height: parent.height
                    radius: 12
                    color: ai.root.bg
                    border.width: 1
                    border.color: inputField.activeFocus ? ai.root.seal : ai.root.sep

                    TextInput {
                        id: inputField
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter
                        color: ai.root.ink
                        selectionColor: ai.root.fillActive
                        selectedTextColor: ai.root.ink
                        font.family: ai.root.mono
                        font.pixelSize: 12
                        clip: true
                        Keys.onEscapePressed: ai.root.closePanel("aiDrawer")
                        Keys.onReturnPressed: ai.sendPrompt()
                        Keys.onEnterPressed: ai.sendPrompt()

                        UiText {
                            visible: inputField.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "Message local Ollama…"
                            color: ai.root.sumi
                            font.family: ai.root.mono
                            font.pixelSize: 12
                        }
                    }
                }

                Rectangle {
                    id: sendBtn
                    width: 64
                    height: parent.height
                    radius: 12
                    color: ai.busy
                        ? Qt.rgba(ai.root.barAlert.r, ai.root.barAlert.g, ai.root.barAlert.b, 0.25)
                        : sendMa.containsMouse ? ai.root.fillActive : ai.root.fillHover
                    border.width: 1
                    border.color: ai.busy ? ai.root.barAlert : ai.root.seal

                    UiText {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: ai.busy ? "Stop" : "Send"
                        color: ai.busy ? ai.root.barAlert : ai.root.ink
                        font.family: ai.root.mono
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        id: sendMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ai.busy ? ai.stopStream() : ai.sendPrompt()
                    }
                }
            }
        }
    }
}

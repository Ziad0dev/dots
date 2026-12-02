import QtQuick
import Quickshell
import Quickshell.Wayland
import "../modules"

// In-shell local AI quick-drawer (SUPER+SHIFT+A, `ipc call ai toggle`):
// talks directly to local Ollama on 127.0.0.1:11434 over XMLHttpRequest with
// streaming replies, model switcher, and one-click wl-copy. Grows out of the
// right frame edge (FrameCard "right"). All model output is Text.PlainText.
PanelWindow {
    id: ai
    required property var root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-ai"
    WlrLayershell.keyboardFocus: root.aiDrawerVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property string apiBase: "http://127.0.0.1:11434"
    property var models: ["qwen3.5:9b", "inkling-2-mini"]
    property string selectedModel: "qwen3.5:9b"
    property bool busy: false
    property string statusNote: ""
    property var activeXhr: null
    property var tagsXhr: null
    property int streamOffset: 0

    // loaded on open (VariantRoot): start closed so the reveal animates
    property bool loaded: false
    Component.onCompleted: loaded = true
    Component.onDestruction: {
        stopStream()
        if (tagsXhr) {
            tagsXhr.abort()
            tagsXhr = null
        }
    }

    property real reveal: loaded && root.aiDrawerVisible ? 1 : 0
    Behavior on reveal {
        Anim { kind: root.aiDrawerVisible ? "spatial" : "exit" }
    }
    visible: reveal > 0.001
    onVisibleChanged: {
        if (visible) {
            fetchModels()
            inputField.forceActiveFocus()
        }
    }

    ListModel { id: messages }

    function fetchModels() {
        if (tagsXhr) {
            tagsXhr.abort()
            tagsXhr = null
        }
        var xhr = new XMLHttpRequest()
        tagsXhr = xhr
        xhr.open("GET", apiBase + "/api/tags")
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (ai.tagsXhr !== xhr) return
            ai.tagsXhr = null
            if (xhr.status !== 200) {
                ai.statusNote = "Ollama offline (127.0.0.1:11434)"
                return
            }
            ai.statusNote = ""
            try {
                var data = JSON.parse(xhr.responseText)
                var list = (data.models || []).map(function (m) { return String(m.name || "") }).filter(Boolean)
                if (list.length > 0) {
                    ai.models = list
                    if (list.indexOf(ai.selectedModel) < 0) {
                        var pref = list.find(function (m) { return m.indexOf("qwen3.5:9b") === 0 || m.indexOf("inkling-2-mini") === 0 })
                        ai.selectedModel = pref || list[0]
                    }
                }
            } catch (e) {
                ai.statusNote = "Could not parse Ollama models"
            }
        }
        xhr.send()
    }

    function cycleModel() {
        if (models.length === 0) return
        var idx = models.indexOf(selectedModel)
        selectedModel = models[(idx + 1) % models.length]
    }

    function stopStream() {
        if (activeXhr) {
            try { activeXhr.abort() } catch (e) {}
            activeXhr = null
        }
        busy = false
    }

    function clearChat() {
        stopStream()
        messages.clear()
        statusNote = ""
    }

    function sendPrompt() {
        var text = String(inputField.text || "").trim()
        if (text === "" || busy) return
        inputField.text = ""
        statusNote = ""
        messages.append({ role: "user", content: text })
        messages.append({ role: "assistant", content: "" })
        var replyIdx = messages.count - 1
        chatList.positionViewAtEnd()

        var history = []
        for (var i = 0; i < replyIdx; i++) {
            var m = messages.get(i)
            history.push({ role: m.role, content: m.content })
        }

        busy = true
        streamOffset = 0
        var xhr = new XMLHttpRequest()
        activeXhr = xhr
        xhr.open("POST", apiBase + "/api/chat")
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.onreadystatechange = function () {
            if (xhr !== ai.activeXhr) return
            if (xhr.readyState === XMLHttpRequest.LOADING || xhr.readyState === XMLHttpRequest.DONE) {
                var resp = String(xhr.responseText || "")
                var chunk = resp.slice(ai.streamOffset)
                var lastNl = chunk.lastIndexOf("\n")
                if (lastNl >= 0 || xhr.readyState === XMLHttpRequest.DONE) {
                    var toParse = lastNl >= 0 ? chunk.slice(0, lastNl + 1) : chunk
                    ai.streamOffset += toParse.length
                    var lines = toParse.split("\n")
                    var appended = ""
                    for (var j = 0; j < lines.length; j++) {
                        var line = lines[j].trim()
                        if (!line) continue
                        try {
                            var obj = JSON.parse(line)
                            if (obj.message && obj.message.content) appended += obj.message.content
                            if (obj.error) ai.statusNote = String(obj.error)
                        } catch (e) {}
                    }
                    if (appended !== "" && replyIdx < messages.count) {
                        var cur = messages.get(replyIdx).content
                        messages.setProperty(replyIdx, "content", cur + appended)
                        chatList.positionViewAtEnd()
                    }
                }
            }
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status !== 200 && xhr.status !== 0) {
                    ai.statusNote = "Ollama error (HTTP " + xhr.status + ")"
                } else if (xhr.status === 0 && ai.busy) {
                    ai.statusNote = "Could not reach Ollama on 127.0.0.1:11434"
                }
                ai.busy = false
                ai.activeXhr = null
            }
        }
        xhr.send(JSON.stringify({
            model: selectedModel,
            messages: history,
            stream: true
        }))
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.aiDrawerVisible = false
    }

    FrameCard { root: ai.root; card: card; reveal: ai.reveal; edge: "right" }
    Rectangle {
        id: card
        width: 440
        height: Math.min(parent.height - 96, 720)
        x: parent.width - width - (root.frameOn ? root.frameThickness : 8)
        y: Math.round((parent.height - height) / 2)
        radius: reveal > 0.001 ? root.panelRadius : 0
        color: root.frameCardBg
        border.color: root.pillBorder
        border.width: root.frameCardBorderW
        PillShadow { theme: root; visible: root.styleShadow && !root.frameOn }

        opacity: ai.reveal
        transform: Translate { x: (1 - ai.reveal) * 64 }

        // AMOLED liquid-glass top specular sheen (theme-aware)
        Rectangle {
            visible: !root.frameOn || root.glassMode
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, parent.radius - 1)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.paperIsDark ? 0.10 : 0.05) }
                GradientStop { position: 0.25; color: "transparent" }
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // header: title, model switcher, clear button
            Row {
                id: headerRow
                width: parent.width
                height: 30
                spacing: 8

                UiText {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "Local AI"
                    color: root.ink
                    font.family: root.mono
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(220, modelLbl.implicitWidth + 18)
                    height: 24
                    radius: 12
                    color: modelMa.containsMouse ? root.fillActive : root.fillIdle
                    border.width: 1
                    border.color: root.sep
                    Behavior on color { CAnim { ms: 120 } }

                    UiText {
                        id: modelLbl
                        anchors.centerIn: parent
                        width: parent.width - 14
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        textFormat: Text.PlainText
                        text: ai.selectedModel
                        color: root.seal
                        font.family: root.mono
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
                    color: clearMa.containsMouse ? root.fillHover : "transparent"
                    border.width: 1
                    border.color: root.sep
                    UiText {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Clear"
                        color: root.sumi
                        font.family: root.mono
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

            // chat transcript
            Item {
                width: parent.width
                height: parent.height - headerRow.height - inputRow.height - (statusBanner.visible ? statusBanner.height + 12 : 0) - 24

                UiText {
                    visible: messages.count === 0
                    anchors.centerIn: parent
                    width: parent.width - 32
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: "Ask anything — runs locally via Ollama\nClick the model chip above to switch models"
                    color: root.sumi
                    font.family: root.mono
                    font.pixelSize: 11
                }

                ListView {
                    id: chatList
                    anchors.fill: parent
                    clip: true
                    spacing: 10
                    model: messages

                    delegate: Item {
                        id: msgWrap
                        required property int index
                        required property string role
                        required property string content
                        width: chatList.width
                        height: bubble.height

                        Rectangle {
                            id: bubble
                            readonly property bool isUser: msgWrap.role === "user"
                            x: isUser ? parent.width - width : 0
                            width: Math.min(parent.width - 24, Math.max(88, msgText.implicitWidth + 24))
                            height: msgText.implicitHeight + (isUser ? 18 : 34)
                            radius: 14
                            color: isUser
                                ? Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.22)
                                : root.fillIdle
                            border.width: 1
                            border.color: isUser
                                ? Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.45)
                                : root.sep

                            UiText {
                                id: msgText
                                x: 12; y: 9
                                width: Math.min(msgWrap.width - 48, implicitWidth)
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                text: msgWrap.content === "" && ai.busy && msgWrap.index === messages.count - 1
                                    ? "…" : msgWrap.content
                                color: root.ink
                                font.family: root.mono
                                font.pixelSize: 11
                            }

                            Rectangle {
                                visible: !bubble.isUser && msgWrap.content !== ""
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: 6
                                width: 42; height: 18; radius: 6
                                color: copyMa.containsMouse ? root.fillActive : "transparent"
                                UiText {
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: "Copy"
                                    color: copyMa.containsMouse ? root.seal : root.sumi
                                    font.family: root.mono
                                    font.pixelSize: 9
                                }
                                MouseArea {
                                    id: copyMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Quickshell.execDetached(["wl-copy", "--", msgWrap.content])
                                }
                            }
                        }
                    }
                }
            }

            // optional status / error banner
            UiText {
                id: statusBanner
                visible: ai.statusNote !== ""
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: ai.statusNote
                color: root.barAlert
                font.family: root.mono
                font.pixelSize: 10
            }

            // prompt input + send/stop button
            Row {
                id: inputRow
                width: parent.width
                height: 38
                spacing: 8

                Rectangle {
                    width: parent.width - sendBtn.width - 8
                    height: parent.height
                    radius: 12
                    color: root.bg
                    border.width: 1
                    border.color: inputField.activeFocus ? root.seal : root.sep

                    TextInput {
                        id: inputField
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.ink
                        selectionColor: root.fillActive
                        selectedTextColor: root.ink
                        font.family: root.mono
                        font.pixelSize: 12
                        clip: true
                        Keys.onEscapePressed: root.aiDrawerVisible = false
                        Keys.onReturnPressed: ai.sendPrompt()
                        Keys.onEnterPressed: ai.sendPrompt()

                        UiText {
                            visible: inputField.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "Message local Ollama…"
                            color: root.sumi
                            font.family: root.mono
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
                        ? Qt.rgba(root.barAlert.r, root.barAlert.g, root.barAlert.b, 0.25)
                        : sendMa.containsMouse ? root.fillActive : root.fillHover
                    border.width: 1
                    border.color: ai.busy ? root.barAlert : root.seal

                    UiText {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: ai.busy ? "Stop" : "Send"
                        color: ai.busy ? root.barAlert : root.ink
                        font.family: root.mono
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

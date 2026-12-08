pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../../modules"

Item {
    id: view
    required property QtObject root
    required property ListModel messages
    required property bool busy

    function scrollToEnd(): void {
        chatList.positionViewAtEnd()
    }

    UiText {
        visible: view.messages.count === 0
        anchors.centerIn: parent
        width: parent.width - 32
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: "Ask anything — runs locally via Ollama\nClick the model chip above to switch models"
        color: view.root.sumi
        font.family: view.root.mono
        font.pixelSize: 11
    }

    ListView {
        id: chatList
        anchors.fill: parent
        clip: true
        spacing: 10
        model: view.messages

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
                    ? Qt.rgba(view.root.seal.r, view.root.seal.g, view.root.seal.b, 0.22)
                    : view.root.fillIdle
                border.width: 1
                border.color: isUser
                    ? Qt.rgba(view.root.seal.r, view.root.seal.g, view.root.seal.b, 0.45)
                    : view.root.sep

                UiText {
                    id: msgText
                    x: 12
                    y: 9
                    width: Math.min(msgWrap.width - 48, implicitWidth)
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: msgWrap.content === "" && view.busy && msgWrap.index === view.messages.count - 1
                        ? "…" : msgWrap.content
                    color: view.root.ink
                    font.family: view.root.mono
                    font.pixelSize: 11
                }

                Rectangle {
                    visible: !bubble.isUser && msgWrap.content !== ""
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 6
                    width: 42
                    height: 18
                    radius: 6
                    color: copyMa.containsMouse ? view.root.fillActive : "transparent"
                    UiText {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "Copy"
                        color: copyMa.containsMouse ? view.root.seal : view.root.sumi
                        font.family: view.root.mono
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

pragma ComponentBehavior: Bound

import QtQuick
import "../../modules"

Column {
    id: sec
    required property QtObject root
    required property string label
    // "open" | "mention" | "notification" | "closed"
    property string mode: "open"
    readonly property int count: rows.count

    width: parent ? parent.width : 0
    spacing: 6
    visible: rows.count > 0

    ListModel { id: rows }

    function setItems(items): void {
        rows.clear()
        for (let i = 0; i < items.length; i++) {
            const e = items[i]
            rows.append({
                title: String(e.title || ""),
                repo: String(e.repo || ""),
                number: Number(e.number) || 0,
                draft: Boolean(e.draft),
                url: String(e.url || ""),
                updatedAt: String(e.updatedAt || ""),
                threadId: String(e.threadId || ""),
                unread: mode === "mention" ? Boolean(root.ghMentionUnread(e)) : false,
                kindMark: mode === "notification" ? String(e.reason || "")
                    : mode === "closed" ? String(e.kind || "") : ""
            })
        }
    }

    function activateRow(url: string, updatedAt: string, threadId: string): void {
        const entry = { url: url, updatedAt: updatedAt, threadId: threadId }
        if (mode === "mention") root.ghMarkSeen(entry)
        else if (mode === "notification") root.ghDismissNotification(entry)
        root.ghOpen(entry)
    }

    Item {
        width: parent.width
        height: 18
        UiText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: sec.label
            color: sec.root.sumiHi
            font.family: sec.root.mono
            font.pixelSize: 10
            font.letterSpacing: 1
        }
        UiText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: String(sec.count)
            color: sec.root.sumi
            font.family: sec.root.mono
            font.pixelSize: 10
        }
    }

    Repeater {
        model: rows
        delegate: Rectangle {
            id: rowRoot
            required property string title
            required property string repo
            required property int number
            required property bool draft
            required property string url
            required property string updatedAt
            required property string threadId
            required property bool unread
            required property string kindMark

            width: sec.width
            height: 34
            radius: 4
            color: rowHover.containsMouse
                ? Qt.rgba(sec.root.seal.r, sec.root.seal.g, sec.root.seal.b, 0.10)
                : "transparent"

            Rectangle {
                visible: rowRoot.unread
                width: 5
                height: 5
                radius: 2.5
                color: sec.root.color01
                anchors.left: parent.left
                anchors.leftMargin: 2
                anchors.verticalCenter: parent.verticalCenter
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                UiText {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: rowRoot.title
                    elide: Text.ElideRight
                    color: sec.root.ink
                    font.family: sec.root.mono
                    font.pixelSize: 11
                }
                UiText {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: {
                        const n = rowRoot.number ? "#" + rowRoot.number : ""
                        const d = rowRoot.draft ? "  draft" : ""
                        return rowRoot.repo + (n ? "  " + n : "") + d
                            + (rowRoot.kindMark ? "  " + rowRoot.kindMark : "")
                    }
                    elide: Text.ElideRight
                    color: sec.root.sumi
                    font.family: sec.root.mono
                    font.pixelSize: 9
                }
            }

            MouseArea {
                id: rowHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sec.activateRow(rowRoot.url, rowRoot.updatedAt, rowRoot.threadId)
            }
        }
    }
}

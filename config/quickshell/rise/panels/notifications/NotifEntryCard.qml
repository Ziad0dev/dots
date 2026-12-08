pragma ComponentBehavior: Bound

import QtQuick
import "../../modules"

// Single notification entry card inside NotificationPanel.
Rectangle {
    id: entry
    required property QtObject root
    required property QtObject panel
    required property variant entryData
    readonly property variant actions: panel.extraActions(entryData)

    height: entryCol.implicitHeight + 18
    radius: root.tileRadius
    color: entryMa.containsMouse ? root.fillHover : root.fillIdle
    border.color: entryMa.containsMouse ? root.seal : root.sep
    border.width: 1
    Behavior on color { CAnim { ms: 120 } }

    // click body → run the notification's default action
    MouseArea {
        id: entryMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: entry.panel.openNotification(entry.entryData)
    }

    Column {
        id: entryCol
        anchors { left: parent.left; right: parent.right; top: parent.top }
        anchors.margins: 9
        anchors.rightMargin: 28   // leave room for the ✕
        spacing: 4

        UiText {
            text: entry.panel.field(entry.entryData, "summary") || ""
            color: entry.root.ink
            font.family: entry.root.mono
            font.pixelSize: 11
            width: parent.width
            elide: Text.ElideRight
            visible: text !== ""
        }
        UiText {
            text: entry.panel.service.safeBody(entry.panel.field(entry.entryData, "body"))
            textFormat: Text.StyledText
            color: Qt.rgba(entry.root.ink.r, entry.root.ink.g, entry.root.ink.b, 0.8)
            font.family: entry.root.mono
            font.pixelSize: 10
            width: parent.width
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            visible: text !== ""
        }
        // action buttons (above the body MouseArea so they get the click)
        Flow {
            id: actFlow
            width: parent.width
            spacing: 6
            visible: entry.actions.length > 0
            z: 1
            Repeater {
                model: entry.actions
                delegate: Rectangle {
                    id: actBtn
                    required property variant modelData
                    width: Math.min(actLabel.implicitWidth + 16, actFlow.width)
                    height: 22
                    radius: 11
                    color: actMa.containsMouse ? entry.root.fillActive : entry.root.fillHover
                    Behavior on color { CAnim { ms: 120 } }
                    UiText {
                        id: actLabel
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, Math.max(0, actBtn.width - 12))
                        elide: Text.ElideRight
                        text: actBtn.modelData.text
                        color: entry.root.ink
                        font.family: entry.root.mono
                        font.pixelSize: 10
                    }
                    MouseArea {
                        id: actMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: entry.panel.service.invoke(entry.entryData.key, actBtn.modelData.identifier)
                    }
                }
            }
        }
    }

    UiText {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 8
        text: entry.panel.ago(entry.entryData.time)
        color: entry.root.sumi
        font.family: entry.root.mono
        font.pixelSize: 9
    }

    // per-item dismiss ✕ (on top, top-right corner)
    Rectangle {
        anchors.top: parent.top; anchors.right: parent.right
        anchors.topMargin: 4; anchors.rightMargin: 4
        width: 18; height: 18; radius: 9
        color: "transparent"
        UiText {
            anchors.centerIn: parent
            text: "✕"
            color: xMa.containsMouse ? entry.root.seal : entry.root.sumi
            font.pixelSize: 10
        }
        MouseArea {
            id: xMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: entry.panel.dismissOne(entry.entryData)
        }
    }
}

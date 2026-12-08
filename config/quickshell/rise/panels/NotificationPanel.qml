pragma ComponentBehavior: Bound

import QtQuick
import "../modules"
import "notifications"
import Quickshell
import Quickshell.Wayland

// Notification centre, a right-hand sidebar. With the frame on it docks against
// the right frame edge between the bar and the bottom band, so its background
// melts out of the frame (FrameCard edge "right"); without it, it floats.
// Notifications are grouped by app (newest group first), each group collapsible
// and dismissable; entries keep click-to-open, per-item dismiss and actions.
PanelWindow {
    id: notifPanel
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-notifications"

    readonly property int barBottom: 35
    readonly property int gap: 8
    readonly property bool framed: root.frameOn
    // frame bands the sidebar sits between (the bar's side is the thick one)
    readonly property int topBand: root.barPosition === "bottom" ? (framed ? root.frameThickness : 0) : barBottom
    readonly property int bottomBand: root.barPosition === "bottom" ? barBottom : (framed ? root.frameThickness : 0)

    // history lives in NotificationService (theme.notifService); this panel only shows it
    readonly property QtObject service: root.notifService
    readonly property variant pending: service ? service.history : []
    readonly property int unreadCount: pending.length

    Binding { target: notifPanel.root; property: "notifCount"; value: notifPanel.unreadCount }

    function dismissOne(entry) { service.dismiss(entry.key) }
    function dismissAll() { service.clearAll() }
    function dismissGroup(group) {
        for (var i = 0; i < group.entries.length; i++) service.dismiss(group.entries[i].key)
    }
    function openNotification(entry) {
        service.invokeDefault(entry.key)
        root.closePanel("notifications")
    }
    function field(entry, name) { return entry.notif ? entry.notif[name] : entry[name] }
    function ago(t) {
        if (!(t > 0)) return ""
        var s = Math.round((Date.now() - t) / 1000)
        if (s < 45) return "now"
        if (s < 3600) return Math.round(s / 60) + "m"
        if (s < 86400) return Math.round(s / 3600) + "h"
        return Math.round(s / 86400) + "d"
    }
    // actions other than the default one (that's the click on the entry itself)
    function extraActions(entry) {
        if (!entry.notif) return []
        var out = [], acts = service.actionsOf(entry.key)
        for (var i = 0; i < acts.length; i++)
            if (acts[i].identifier !== "default" && acts[i].text) out.push(acts[i])
        return out
    }

    // history is newest-first, so first sight of an app orders the groups
    readonly property variant groups: {
        var order = [], byApp = {}
        for (var i = 0; i < pending.length; i++) {
            var app = field(pending[i], "appName") || "App"
            if (!byApp[app]) { byApp[app] = { app: app, entries: [] }; order.push(byApp[app]) }
            byApp[app].entries.push(pending[i])
        }
        return order
    }
    property variant collapsed: ({})
    function toggleGroup(app) {
        var next = {}
        for (var k in collapsed) next[k] = collapsed[k]
        next[app] = !next[app]
        collapsed = next
    }

    property real reveal: root.isPanelOpen("notifications") ? 1 : 0
    Behavior on reveal {
        Anim { kind: notifPanel.root.isPanelOpen("notifications") ? "spatial" : "exit" }
    }
    visible: reveal > 0.001
    // a hover-opened panel must not steal the keyboard (games, editors…)
    WlrLayershell.keyboardFocus: root.isPanelOpen("notifications") && !root.notifHoverOpened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // hover-opened: close once the pointer has left both the card and the frame
    // band beside it (where it came in from)
    Item {
        x: card.x + card.width
        y: card.y
        width: parent.width - x
        height: card.height
        HoverHandler { id: stripHover }
    }
    Timer {
        interval: 350
        running: notifPanel.root.notifHoverOpened && notifPanel.root.isPanelOpen("notifications") && !cardHover.hovered && !stripHover.hovered
        onTriggered: notifPanel.root.closePanel("notifications")
    }

    MouseArea {
        anchors.fill: parent
        onClicked: notifPanel.root.closePanel("notifications")
    }

    FrameCard { root: notifPanel.root; card: card; reveal: notifPanel.reveal; edge: "right" }
    Rectangle {
        id: card
        width: 380
        x: parent.width - width - (notifPanel.framed ? notifPanel.root.frameThickness : notifPanel.gap)
        y: notifPanel.topBand + (notifPanel.framed ? 0 : notifPanel.gap)
        height: parent.height - notifPanel.topBand - notifPanel.bottomBand
                - (notifPanel.framed ? 0 : 2 * notifPanel.gap)
        radius: notifPanel.reveal > 0.001 ? notifPanel.root.panelRadius : 0
        color: notifPanel.root.frameCardBg
        border.color: notifPanel.root.pillBorder
        border.width: notifPanel.root.frameCardBorderW
        PillShadow { theme: notifPanel.root; visible: notifPanel.root.styleShadow && !notifPanel.root.frameOn }

        // content slides in from the frame edge as the blob grows out of it
        opacity: notifPanel.reveal
        transform: Translate { x: (1 - notifPanel.reveal) * 56 }
        focus: notifPanel.root.isPanelOpen("notifications")

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                notifPanel.root.closePanel("notifications")
                event.accepted = true
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }
        HoverHandler { id: cardHover }

        Item {
            id: body
            anchors.fill: parent
            anchors.margins: 14

            // ── header ──
            Item {
                id: header
                width: parent.width
                height: 26
                UiText {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: notifPanel.unreadCount > 0 ? "Notifications · " + notifPanel.unreadCount : "Notifications"
                    color: notifPanel.root.ink
                    font.family: notifPanel.root.mono
                    font.pixelSize: 13
                    font.letterSpacing: 2
                    font.weight: Font.Medium
                }
                UiText {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "✕"
                    color: closeMa.containsMouse ? notifPanel.root.seal : notifPanel.root.sumi
                    font.pixelSize: 12
                    Behavior on color { CAnim { ms: 120 } }
                    MouseArea {
                        id: closeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: notifPanel.root.closePanel("notifications")
                    }
                }
            }

            Rectangle { id: headerSep; anchors.top: header.bottom; anchors.topMargin: 8; width: parent.width; height: 1; color: notifPanel.root.sep }

            // ── grouped list ──
            Flickable {
                anchors { top: headerSep.bottom; topMargin: 10; bottom: clearAll.top; bottomMargin: 10 }
                width: parent.width
                contentHeight: groupsCol.implicitHeight
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick

                Column {
                    id: groupsCol
                    width: parent.width
                    spacing: 12

                    Repeater {
                        model: notifPanel.groups

                        delegate: Column {
                            id: groupCol
                            required property variant modelData
                            readonly property bool folded: notifPanel.collapsed[modelData.app] === true
                            width: groupsCol.width
                            spacing: 6

                            // group header: app · count, fold, dismiss group
                            Item {
                                width: parent.width
                                height: 20
                                UiText {
                                    anchors.left: parent.left
                                    anchors.right: groupFold.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: groupCol.modelData.app + "  ·  " + groupCol.modelData.entries.length
                                    color: groupMa.containsMouse ? notifPanel.root.seal : notifPanel.root.sumiHi
                                    font.family: notifPanel.root.mono
                                    font.pixelSize: 11
                                    font.letterSpacing: 1
                                    Behavior on color { CAnim { ms: 120 } }
                                }
                                UiText {
                                    id: groupFold
                                    anchors.right: groupX.left
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: groupCol.folded ? "▸" : "▾"
                                    color: notifPanel.root.sumi
                                    font.pixelSize: 11
                                }
                                MouseArea {
                                    id: groupMa
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: groupX.left }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: notifPanel.toggleGroup(groupCol.modelData.app)
                                }
                                UiText {
                                    id: groupX
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "✕"
                                    color: groupXMa.containsMouse ? notifPanel.root.seal : notifPanel.root.sumi
                                    font.pixelSize: 10
                                    MouseArea {
                                        id: groupXMa
                                        anchors.fill: parent
                                        anchors.margins: -4
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: notifPanel.dismissGroup(groupCol.modelData)
                                    }
                                }
                            }

                            Repeater {
                                model: groupCol.folded ? [] : groupCol.modelData.entries

                                delegate: NotifEntryCard {
                                    required property variant modelData
                                    width: groupCol.width
                                    root: notifPanel.root
                                    panel: notifPanel
                                    entryData: modelData
                                }
                            }
                        }
                    }

                    UiText {
                        visible: notifPanel.pending.length === 0
                        width: groupsCol.width
                        topPadding: 24
                        horizontalAlignment: Text.AlignHCenter
                        text: "No notifications"
                        color: notifPanel.root.sumi
                        font.family: notifPanel.root.mono
                        font.pixelSize: 11
                    }
                }
            }

            // ── clear all ──
            Rectangle {
                id: clearAll
                anchors.bottom: parent.bottom
                width: parent.width
                height: notifPanel.pending.length > 0 ? 30 : 0
                visible: height > 0
                radius: notifPanel.root.tileRadius
                readonly property bool hovered: clearMa.containsMouse
                color: hovered ? notifPanel.root.fillHover : notifPanel.root.fillIdle
                border.color: hovered ? notifPanel.root.seal : notifPanel.root.sep
                border.width: 1
                Behavior on color { CAnim { ms: 120 } }
                UiText {
                    anchors.centerIn: parent
                    text: "Clear all"
                    color: clearMa.containsMouse ? notifPanel.root.seal : notifPanel.root.sumi
                    font.family: notifPanel.root.mono; font.pixelSize: 11
                }
                MouseArea {
                    id: clearMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: notifPanel.dismissAll()
                }
            }
        }
    }
}

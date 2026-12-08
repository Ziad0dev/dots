pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import "../.."
import "../../ext/services" as Services

ColumnLayout {
    id: tab
    required property Theme root
    property string passwordTarget: ""

    spacing: 10

    ListModel { id: netModel }

    Component.onCompleted: {
        if (Services.Network.refresh)
            Services.Network.refresh()
        syncModel()
    }

    Connections {
        target: Services.Network
        function onConnectionsChanged() { tab.syncModel() }
        function onActiveChanged() { tab.syncModel() }
        function onWifiEnabledChanged() { tab.syncModel() }
    }

    function sortScore(conn): int {
        let score = conn.strength
        if (conn.saved)
            score += 200
        if (conn.active)
            score += 500
        return score
    }

    function syncModel(): void {
        const list = Services.Network.connections || []
        const items = []
        for (let i = 0; i < list.length; i++)
            items.push(list[i])
        items.sort(function(a, b) { return tab.sortScore(b) - tab.sortScore(a) })
        netModel.clear()
        for (let j = 0; j < items.length; j++)
            appendConn(items[j])
    }

    function appendConn(conn): void {
        netModel.append({
            name: String(conn.name || ""),
            connType: String(conn.type || "wifi"),
            active: Boolean(conn.active),
            strength: Number(conn.strength || 0),
            band: String(conn.band || ""),
            isSecure: Boolean(conn.isSecure),
            saved: Boolean(conn.saved),
            security: String(conn.security || "")
        })
    }

    function findConn(targetName: string): QtObject {
        const list = Services.Network.connections || []
        for (let i = 0; i < list.length; i++) {
            if (list[i].name === targetName)
                return list[i]
        }
        return null
    }

    function handleClick(name: string, active: bool, isSecure: bool, saved: bool, connType: string): void {
        const conn = findConn(name)
        if (!conn)
            return
        if (active) {
            Services.Network.disconnect(conn)
            return
        }
        if (saved || !isSecure || connType !== "wifi") {
            tab.passwordTarget = ""
            Services.Network.connect(conn, "", "")
            return
        }
        tab.passwordTarget = name
        pwInput.text = ""
        pwInput.forceActiveFocus()
    }

    function submitPassword(): void {
        const conn = findConn(tab.passwordTarget)
        if (!conn || pwInput.text.length === 0)
            return
        Services.Network.connect(conn, pwInput.text, "")
        pwInput.text = ""
        tab.passwordTarget = ""
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Column {
            Layout.fillWidth: true
            spacing: 2

            Text {
                width: parent.width
                text: Services.Network.active ? Services.Network.active.name : (Services.Network.wifiEnabled ? "Not connected" : "Wi-Fi off")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tab.root.ink
                font.family: tab.root.mono
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Text {
                width: parent.width
                text: Services.Network.ipAddress !== "" ? Services.Network.ipAddress : Services.Network.status
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tab.root.muted
                font.family: tab.root.mono
                font.pixelSize: 11
            }
        }

        NetButton {
            root: tab.root
            visible: Services.Network.wifiEnabled
            label: Services.Network.scanning ? "Scanning…" : "Scan"
            onClicked: Services.Network.rescan()
        }

        NetButton {
            root: tab.root
            active: Services.Network.wifiEnabled
            label: Services.Network.wifiEnabled ? "On" : "Off"
            onClicked: Services.Network.toggleWifi()
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: Services.Network.lastErrorMessage !== ""
        height: errText.implicitHeight + 12
        radius: tab.root.panelButtonRadius
        color: Qt.rgba(tab.root.warn.r, tab.root.warn.g, tab.root.warn.b, 0.14)
        border.color: tab.root.warn
        border.width: 1

        Text {
            id: errText
            anchors.fill: parent
            anchors.margins: 6
            text: Services.Network.lastErrorMessage
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: tab.root.warn
            font.family: tab.root.mono
            font.pixelSize: 11
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: tab.passwordTarget !== ""
        height: pwCol.implicitHeight + 16
        radius: tab.root.panelButtonRadius
        color: tab.root.bg
        border.color: tab.root.seal
        border.width: 1

        ColumnLayout {
            id: pwCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "Password for " + tab.passwordTarget
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tab.root.ink
                font.family: tab.root.mono
                font.pixelSize: 11
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    height: 28
                    radius: 4
                    color: tab.root.fillIdle
                    border.color: pwInput.activeFocus ? tab.root.seal : tab.root.panelBorder
                    border.width: 1

                    TextInput {
                        id: pwInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: TextInput.Password
                        color: tab.root.ink
                        font.family: tab.root.mono
                        font.pixelSize: 12
                        clip: true
                        onAccepted: tab.submitPassword()
                    }
                }

                NetButton { root: tab.root; active: true; label: "Join"; onClicked: tab.submitPassword() }
                NetButton { root: tab.root; label: "×"; onClicked: tab.passwordTarget = "" }
            }
        }
    }

    ListView {
        id: listView
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: netModel

        delegate: Rectangle {
            id: row
            required property string name
            required property string connType
            required property bool active
            required property int strength
            required property string band
            required property bool isSecure
            required property bool saved
            required property string security

            width: listView.width
            height: 46
            radius: tab.root.panelButtonRadius
            color: row.active ? tab.root.fillActive
                : (rowMouse.containsMouse ? tab.root.fillHover : tab.root.fillIdle)
            border.color: row.active ? tab.root.seal : tab.root.panelBorder
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                Column {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        width: parent.width
                        text: row.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: row.active ? tab.root.seal : tab.root.ink
                        font.family: tab.root.mono
                        font.pixelSize: 12
                        font.weight: row.active ? Font.DemiBold : Font.Normal
                    }

                    Text {
                        width: parent.width
                        text: (row.connType === "ethernet" ? "Ethernet" : (row.strength + "%" + (row.band !== "" ? " · " + row.band + "G" : "")))
                            + (row.isSecure ? " · " + row.security : "")
                            + (row.saved ? " · saved" : "")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: tab.root.muted
                        font.family: tab.root.mono
                        font.pixelSize: 10
                    }
                }

                Text {
                    text: row.active ? "Disconnect" : (Services.Network.connecting && Services.Network.lastNetworkAttempt === row.name ? "…" : "Connect")
                    textFormat: Text.PlainText
                    color: row.active ? tab.root.seal : tab.root.muted
                    font.family: tab.root.mono
                    font.pixelSize: 11
                }

                NetButton {
                    visible: row.saved && row.connType === "wifi" && !row.active
                    root: tab.root
                    label: "×"
                    implicitHeight: 22
                    implicitWidth: 22
                    onClicked: Services.Network.forget(row.name)
                }
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                anchors.rightMargin: (row.saved && row.connType === "wifi" && !row.active) ? 32 : 0
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tab.handleClick(row.name, row.active, row.isSecure, row.saved, row.connType)
            }
        }
    }
}

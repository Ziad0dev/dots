pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../.."

ColumnLayout {
    id: tab
    required property Theme root

    readonly property string dnsScript: Qt.resolvedUrl("../../scripts/qs-dns").toString().replace(/^file:\/\//, "")
    property string iface: ""
    property string currentPreset: ""
    property string inUse: ""
    property string pendingKey: ""
    property string errorText: ""

    spacing: 10

    ListModel {
        id: presetModel
        ListElement { key: "auto"; label: "Auto (DHCP)"; subtitle: "Use router / DHCP DNS"; v4: "auto"; v6: ""; host: "" }
        ListElement { key: "quad9"; label: "Quad9"; subtitle: "9.9.9.9 · dns.quad9.net (DoT)"; v4: "9.9.9.9,149.112.112.112"; v6: "2620:fe::fe,2620:fe::9"; host: "dns.quad9.net" }
        ListElement { key: "cloudflare"; label: "Cloudflare"; subtitle: "1.1.1.1 · one.one.one.one (DoT)"; v4: "1.1.1.1,1.0.0.1"; v6: "2606:4700:4700::1111,2606:4700:4700::1001"; host: "one.one.one.one" }
        ListElement { key: "mullvad"; label: "Mullvad"; subtitle: "194.242.2.2 · dns.mullvad.net (DoT)"; v4: "194.242.2.2"; v6: "2a07:e340::2"; host: "dns.mullvad.net" }
        ListElement { key: "tailscale"; label: "Tailscale"; subtitle: "100.100.100.100 · MagicDNS"; v4: "100.100.100.100"; v6: ""; host: "" }
    }

    Component.onCompleted: refreshStatus()

    function refreshStatus(): void {
        tab.errorText = ""
        statusProc.command = ["bash", tab.dnsScript, "status"]
        statusProc.running = false
        statusProc.running = true
    }

    function matchPreset(mode: string, v4: string): string {
        if (mode === "auto")
            return "auto"
        for (let i = 0; i < presetModel.count; i++) {
            const item = presetModel.get(i)
            if (item.v4 === v4)
                return item.key
        }
        return "custom"
    }

    function parseStatus(raw: string): void {
        const line = raw.trim()
        if (line === "")
            return
        const parts = line.split("\t")
        tab.iface = parts[0] || ""
        const mode = parts[1] || "auto"
        const v4 = parts[2] || ""
        tab.inUse = parts[3] || v4
        tab.currentPreset = matchPreset(mode, v4)
    }

    function applyPreset(key: string, v4: string, v6: string, host: string): void {
        if (tab.pendingKey !== "" || key === tab.currentPreset)
            return
        tab.errorText = ""
        tab.pendingKey = key
        if (key === "auto")
            applyProc.command = ["bash", tab.dnsScript, "set", "auto"]
        else
            applyProc.command = ["bash", tab.dnsScript, "set", v4, v6, host]
        applyProc.running = false
        applyProc.running = true
    }

    Process {
        id: statusProc
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: tab.parseStatus(text)
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "")
                    tab.errorText = text.trim()
            }
        }
    }

    Process {
        id: applyProc
        stdinEnabled: false
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "")
                    tab.errorText = text.trim()
            }
        }
        onExited: function(code) {
            tab.pendingKey = ""
            if (code === 0)
                tab.refreshStatus()
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Column {
            Layout.fillWidth: true
            spacing: 2

            Text {
                width: parent.width
                text: tab.iface !== "" ? ("Interface · " + tab.iface) : "DNS Resolver"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tab.root.ink
                font.family: tab.root.mono
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Text {
                width: parent.width
                text: tab.inUse !== "" ? ("Active: " + tab.inUse) : "Checking resolver…"
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tab.root.muted
                font.family: tab.root.mono
                font.pixelSize: 11
            }
        }

        Rectangle {
            height: 28
            width: refLabel.implicitWidth + 18
            radius: tab.root.panelButtonRadius
            color: refArea.containsMouse ? tab.root.fillHover : tab.root.fillIdle
            border.color: tab.root.panelBorder
            border.width: 1

            Text {
                id: refLabel
                anchors.centerIn: parent
                text: statusProc.running ? "…" : "Refresh"
                textFormat: Text.PlainText
                color: tab.root.ink
                font.family: tab.root.mono
                font.pixelSize: 11
            }

            MouseArea {
                id: refArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tab.refreshStatus()
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: tab.errorText !== ""
        height: dnsErr.implicitHeight + 12
        radius: tab.root.panelButtonRadius
        color: Qt.rgba(tab.root.warn.r, tab.root.warn.g, tab.root.warn.b, 0.14)
        border.color: tab.root.warn
        border.width: 1

        Text {
            id: dnsErr
            anchors.fill: parent
            anchors.margins: 6
            text: tab.errorText
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: tab.root.warn
            font.family: tab.root.mono
            font.pixelSize: 11
        }
    }

    ListView {
        id: presetList
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: presetModel

        delegate: Rectangle {
            id: row
            required property string key
            required property string label
            required property string subtitle
            required property string v4
            required property string v6
            required property string host

            readonly property bool selected: tab.currentPreset === key
            readonly property bool applying: tab.pendingKey === key

            width: presetList.width
            height: 52
            radius: tab.root.panelButtonRadius
            color: row.selected ? tab.root.fillActive
                : (rowArea.containsMouse ? tab.root.fillHover : tab.root.fillIdle)
            border.color: row.selected ? tab.root.seal : tab.root.panelBorder
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                Column {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        width: parent.width
                        text: row.label
                        textFormat: Text.PlainText
                        color: row.selected ? tab.root.seal : tab.root.ink
                        font.family: tab.root.mono
                        font.pixelSize: 12
                        font.weight: row.selected ? Font.DemiBold : Font.Normal
                    }

                    Text {
                        width: parent.width
                        text: row.subtitle
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: tab.root.muted
                        font.family: tab.root.mono
                        font.pixelSize: 10
                    }
                }

                Text {
                    text: row.applying ? "Applying…" : (row.selected ? "Active" : "Select")
                    textFormat: Text.PlainText
                    color: row.selected ? tab.root.seal : tab.root.muted
                    font.family: tab.root.mono
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: rowArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tab.applyPreset(row.key, row.v4, row.v6, row.host)
            }
        }
    }
}

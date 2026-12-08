pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import "../.."
import "../../ext/services" as Services

ColumnLayout {
    id: tab
    required property Theme root

    readonly property bool hasAdapter: Boolean(Services.Bluetooth.defaultAdapter)
    readonly property bool adapterOn: hasAdapter && Boolean(Services.Bluetooth.defaultAdapter.enabled)
    readonly property bool hasRequest: Boolean(Services.Bluetooth.request)
    readonly property string reqKind: hasRequest ? String(Services.Bluetooth.request.kind || "") : ""
    readonly property string reqDevice: hasRequest ? Services.Bluetooth.nameOf(String(Services.Bluetooth.request.device || "")) : ""
    readonly property string reqCode: hasRequest ? String(Services.Bluetooth.request.passkey || Services.Bluetooth.request.pin || "") : ""
    readonly property bool reqNeedsInput: reqKind === "pin" || reqKind === "passkey"

    spacing: 10

    ListModel { id: btModel }

    Component.onCompleted: syncModel()

    Timer {
        interval: 1500
        repeat: true
        running: tab.adapterOn
        onTriggered: tab.syncModel()
    }

    Connections {
        target: Services.Bluetooth
        function onDevicesChanged() { tab.syncModel() }
        function onBusyChanged() { tab.syncModel() }
        function onErrorsChanged() { tab.syncModel() }
        function onActiveDeviceChanged() { tab.syncModel() }
    }

    function deviceScore(dev: BluetoothDevice): int {
        if (dev.connected)
            return 3
        if (dev.paired)
            return 2
        return 1
    }

    function syncModel(): void {
        const list = Services.Bluetooth.devices || []
        const items = []
        for (let i = 0; i < list.length; i++)
            items.push(list[i])
        items.sort(function(a, b) { return tab.deviceScore(b) - tab.deviceScore(a) })
        btModel.clear()
        for (let j = 0; j < items.length; j++)
            appendDevice(items[j])
    }

    function appendDevice(dev: BluetoothDevice): void {
        const path = String(dev.dbusPath || "")
        const busyVal = Services.Bluetooth.busy[path]
        const errObj = Services.Bluetooth.errors[path]
        btModel.append({
            dbusPath: path,
            name: String(dev.name || Services.Bluetooth.nameOf(path)),
            glyph: Services.Bluetooth.glyphFor(dev),
            connected: Boolean(dev.connected),
            paired: Boolean(dev.paired),
            busyText: busyVal ? String(busyVal) : "",
            errorText: (errObj && errObj.text) ? String(errObj.text) : ""
        })
    }

    function togglePower(): void {
        if (!tab.hasAdapter)
            return
        Services.Bluetooth.defaultAdapter.enabled = !Services.Bluetooth.defaultAdapter.enabled
    }

    function toggleScan(): void {
        if (Services.Bluetooth.scanning)
            Services.Bluetooth.stopScan()
        else
            Services.Bluetooth.scan()
    }

    function activateDevice(path: string): void {
        const dev = Services.Bluetooth.deviceFor(path)
        if (!dev)
            return
        if (dev.connected) {
            dev.disconnect()
            return
        }
        if (dev.paired)
            Services.Bluetooth.connectDevice(dev)
        else
            Services.Bluetooth.pair(dev)
    }

    function replyRequest(accept: bool): void {
        Services.Bluetooth.respond(accept, pinInput.text, true)
        pinInput.text = ""
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Column {
            Layout.fillWidth: true
            spacing: 2

            Text {
                width: parent.width
                text: !tab.hasAdapter ? "No Bluetooth adapter"
                    : (Services.Bluetooth.activeDevice ? Services.Bluetooth.activeDevice.name : (tab.adapterOn ? "Ready" : "Bluetooth off"))
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tab.root.ink
                font.family: tab.root.mono
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Text {
                width: parent.width
                text: !tab.hasAdapter ? "Unavailable" : (Services.Bluetooth.scanning ? "Discovering devices…" : (btModel.count + " devices"))
                textFormat: Text.PlainText
                color: tab.root.muted
                font.family: tab.root.mono
                font.pixelSize: 11
            }
        }

        NetButton {
            root: tab.root
            visible: tab.adapterOn
            label: Services.Bluetooth.scanning ? "Stop" : "Scan"
            onClicked: tab.toggleScan()
        }

        NetButton {
            root: tab.root
            visible: tab.hasAdapter
            active: tab.adapterOn
            label: tab.adapterOn ? "On" : "Off"
            onClicked: tab.togglePower()
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: tab.hasRequest
        height: reqCol.implicitHeight + 16
        radius: tab.root.panelButtonRadius
        color: tab.root.bg
        border.color: tab.root.seal
        border.width: 1

        ColumnLayout {
            id: reqCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "Pair with " + tab.reqDevice + (tab.reqCode !== "" ? (" · Code: " + tab.reqCode) : "")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: tab.root.ink
                font.family: tab.root.mono
                font.pixelSize: 12
            }

            Rectangle {
                Layout.fillWidth: true
                visible: tab.reqNeedsInput
                height: 28
                radius: 4
                color: tab.root.fillIdle
                border.color: pinInput.activeFocus ? tab.root.seal : tab.root.panelBorder
                border.width: 1

                TextInput {
                    id: pinInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: TextInput.AlignVCenter
                    color: tab.root.ink
                    font.family: tab.root.mono
                    font.pixelSize: 12
                    onAccepted: tab.replyRequest(true)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                NetButton { Layout.fillWidth: true; root: tab.root; active: true; label: "Confirm"; onClicked: tab.replyRequest(true) }
                NetButton { Layout.fillWidth: true; root: tab.root; label: "Reject"; onClicked: tab.replyRequest(false) }
            }
        }
    }

    ListView {
        id: devList
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: btModel

        delegate: Rectangle {
            id: devRow
            required property string dbusPath
            required property string name
            required property string glyph
            required property bool connected
            required property bool paired
            required property string busyText
            required property string errorText

            width: devList.width
            height: devRow.errorText !== "" ? 56 : 46
            radius: tab.root.panelButtonRadius
            color: devRow.connected ? tab.root.fillActive
                : (devMouse.containsMouse ? tab.root.fillHover : tab.root.fillIdle)
            border.color: devRow.connected ? tab.root.seal : tab.root.panelBorder
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 10

                Text {
                    text: devRow.glyph
                    textFormat: Text.PlainText
                    color: devRow.connected ? tab.root.seal : tab.root.ink
                    font.family: tab.root.mono
                    font.pixelSize: 15
                }

                Column {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        width: parent.width
                        text: devRow.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: devRow.connected ? tab.root.seal : tab.root.ink
                        font.family: tab.root.mono
                        font.pixelSize: 12
                        font.weight: devRow.connected ? Font.DemiBold : Font.Normal
                    }

                    Text {
                        width: parent.width
                        text: devRow.errorText !== "" ? devRow.errorText
                            : (devRow.busyText !== "" ? devRow.busyText : (devRow.connected ? "Connected" : (devRow.paired ? "Paired" : "Discovered")))
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: devRow.errorText !== "" ? tab.root.warn : tab.root.muted
                        font.family: tab.root.mono
                        font.pixelSize: 10
                    }
                }

                Text {
                    text: devRow.busyText !== "" ? "…" : (devRow.connected ? "Disconnect" : (devRow.paired ? "Connect" : "Pair"))
                    textFormat: Text.PlainText
                    color: devRow.connected ? tab.root.seal : tab.root.muted
                    font.family: tab.root.mono
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: devMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tab.activateDevice(devRow.dbusPath)
            }
        }
    }
}

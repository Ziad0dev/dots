pragma ComponentBehavior: Bound

import QtQuick
import "../modules"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../DotsPower.js" as DotsPower

PanelWindow {
    id: batPanel
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-battery"

    readonly property int barBottom: 35
    readonly property int gap: 8

    property int    percent: 0
    property string status:  "unknown"
    property string batteryId: ""
    property string healthText: ""
    property string sizeText: ""
    property string timeLabel: "Time left"
    property string timeText: ""
    property string powerRate: ""
    property int    cycles:   0
    readonly property string healthLabel: batteryId !== "" ? "Health (" + batteryId + ")" : "Health"
    readonly property bool charging: status === "charging"
    function refreshBatteryData() {
        if (!batData.running) batData.running = true
    }
    function statusTitle(s) {
        var t = String(s || "unknown")
        if (t === "fully-charged") return "Full"
        return t.length > 0 ? t.charAt(0).toUpperCase() + t.slice(1) : "Unknown"
    }

    property real reveal: root.isPanelOpen("battery") ? 1 : 0
    Behavior on reveal {
        Anim { kind: "effects" }
    }
    visible: reveal > 0.001
        || (root.popout.last === "battery" && root.popout.shown)
    WlrLayershell.keyboardFocus: root.isPanelOpen("battery") && !root.popout.hoverMode
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        readonly property bool hover: batPanel.root.popout.hoverMode
        readonly property int gap: batPanel.root.popout.gap
        x: hover ? popClip.x : 0
        y: hover ? popClip.y - (batPanel.root.popout.barOnTop ? gap : 0) : 0
        width: hover ? popClip.width : batPanel.width
        height: hover ? popClip.height + gap : batPanel.height
    }

    MouseArea { anchors.fill: parent; onClicked: root.closePanel("battery") }

    PopoutClip {
        id: popClip
        root: batPanel.root
        flag: "battery"
        card: card
        Rectangle {
            id: card
            width: 300
            height: col.implicitHeight + 24
            radius: reveal > 0.001 ? root.pillRadius : 0
            color: "transparent"
            border.color: root.pillBorder
            border.width: 0

            x: popClip.cardX
            y: popClip.cardY
            opacity: batPanel.reveal
            focus: root.isPanelOpen("battery")

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) { root.closePanel("battery"); event.accepted = true }
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            Column {
                id: col
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Item {
                    width: parent.width
                    height: 24
                    UiText {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: "Battery"
                        color: root.ink; font.family: root.gothic; font.pixelSize: 20
                        font.letterSpacing: 0.5; font.weight: Font.Medium
                    }
                    UiText {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: "✕"; color: closeMa.containsMouse ? root.seal : root.sumi; font.pixelSize: 12
                        Behavior on color { CAnim { ms: 120 } }
                        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closePanel("battery") }
                    }
                }

                GrimRule { root: batPanel.root; width: parent.width }

                Item {
                    width: parent.width
                    height: 30
                    UiText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        text: batPanel.percent + "%"
                        color: batPanel.charging ? root.indigo : root.seal
                        font.family: root.mono; font.pixelSize: 11; font.weight: Font.Medium
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 8; radius: 4
                        color: root.fillActive
                        Rectangle {
                            width: parent.width * batPanel.percent / 100
                            height: parent.height; radius: 4
                            color: batPanel.charging ? root.indigo : root.seal
                            Behavior on width { Anim { kind: "size"; ms: 300 } }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 4
                    Row {
                        width: parent.width
                        UiText { text: "Status"; color: root.sumiHi; font.family: root.mono; font.pixelSize: 11; width: parent.width * 0.4 }
                        UiText {
                            text: batPanel.statusTitle(batPanel.status)
                            color: batPanel.charging ? root.indigo : root.ink
                            font.family: root.mono; font.pixelSize: 11
                        }
                    }
                    Row {
                        width: parent.width
                        visible: batPanel.timeText !== ""
                        UiText { text: batPanel.timeLabel; color: root.sumiHi; font.family: root.mono; font.pixelSize: 11; width: parent.width * 0.4 }
                        UiText { text: batPanel.timeText; color: root.ink; font.family: root.mono; font.pixelSize: 11 }
                    }
                    Row {
                        width: parent.width
                        visible: batPanel.healthText !== ""
                        UiText { text: batPanel.healthLabel; color: root.sumiHi; font.family: root.mono; font.pixelSize: 11; width: parent.width * 0.4 }
                        UiText { text: batPanel.healthText; color: root.ink; font.family: root.mono; font.pixelSize: 11 }
                    }
                    Row {
                        width: parent.width
                        visible: batPanel.powerRate !== ""
                        UiText { text: batPanel.charging ? "Charge rate" : "Power draw"; color: root.sumiHi; font.family: root.mono; font.pixelSize: 11; width: parent.width * 0.4 }
                        UiText { text: batPanel.powerRate + " W"; color: root.ink; font.family: root.mono; font.pixelSize: 11 }
                    }
                    Row {
                        width: parent.width
                        visible: batPanel.sizeText !== ""
                        UiText { text: "Battery size"; color: root.sumiHi; font.family: root.mono; font.pixelSize: 11; width: parent.width * 0.4 }
                        UiText { text: batPanel.sizeText; color: root.ink; font.family: root.mono; font.pixelSize: 11 }
                    }
                    Row {
                        width: parent.width
                        visible: batPanel.cycles > 0
                        UiText { text: "Charge cycles"; color: root.sumiHi; font.family: root.mono; font.pixelSize: 11; width: parent.width * 0.4 }
                        UiText { text: String(batPanel.cycles); color: root.ink; font.family: root.mono; font.pixelSize: 11 }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: root.sep }

                Rectangle {
                    width: parent.width
                    height: 28; radius: root.tileRadius
                    color: btopMa.containsMouse ? root.fillPrimaryHover : root.seal
                    Behavior on color { CAnim { ms: 120 } }
                    UiText { anchors.centerIn: parent; text: "Open btop"; color: root.paper; font.family: root.mono; font.pixelSize: 11 }
                    MouseArea {
                        id: btopMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { root.closePanel("battery"); btopRunner.running = false; btopRunner.running = true }
                    }
                }
            }
        }
    }

    Process {
        id: batData
        command: ["bash", "-c", DotsPower.batteryDataCmd]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = this.text.trim().split("|")
                if (parts.length >= 9) {
                    batPanel.batteryId = parts[0] || ""
                    batPanel.percent = parseInt(parts[1]) || 0
                    batPanel.status = parts[2] || "unknown"
                    batPanel.timeLabel = parts[3] || "Time left"
                    batPanel.timeText = parts[4] || ""
                    batPanel.powerRate = parts[5] || ""
                    batPanel.sizeText = parts[6] || ""
                    batPanel.healthText = parts[7] || ""
                    batPanel.cycles = parseInt(parts[8]) || 0
                }
            }
        }
    }

    Timer {
        interval: 5000
        running: root.isPanelOpen("battery")
        repeat: true
        triggeredOnStart: true
        onTriggered: batPanel.refreshBatteryData()
    }

    Process { id: btopRunner; command: ["bash", "-c", "dots-launch-floating-terminal-with-presentation 'btop'"] }
}

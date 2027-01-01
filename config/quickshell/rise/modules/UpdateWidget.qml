pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: rootMod
    required property QtObject root

    property string updateSummary: ""
    readonly property bool updateAvailable: updateSummary.length > 0
    onUpdateAvailableChanged: root.dotsUpdateAvail = updateAvailable   // mirror for the swarm reactor

    visible: updateAvailable
    implicitWidth: updateAvailable ? 20 : 0
    implicitHeight: 28


    readonly property string tooltipText: updateSummary.length > 0 ? updateSummary : "NixOS rebuild available"

    IconText {
        anchors.centerIn: parent
        text: "\uE627"   // sync
        color: root.seal
        font.pixelSize: 15
    }

    Process {
        id: updateProc
        command: ["dots-update-available"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: { rootMod.updateSummary = this.text.trim() }
        }
    }

    Connections {
        target: rootMod.root
        function onDotsUpdateCheckTickChanged() { updateProc.running = false; updateProc.running = true }
    }

    Timer {
        interval: 900000   // 15m
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: { updateProc.running = false; updateProc.running = true }
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onEntered: tip.show()
        onExited:  { tip.hide() }
        onClicked: {
            tip.hide()
            Quickshell.execDetached(["dots-launch-floating-terminal-with-presentation", "dots-update"])
        }
    }
}

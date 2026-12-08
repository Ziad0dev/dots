pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: rootMod
    required property QtObject root

    property bool updateAvailable: false
    onUpdateAvailableChanged: root.dotsUpdateAvail = updateAvailable   // mirror for the swarm reactor

    visible: updateAvailable
    implicitWidth: updateAvailable ? 20 : 0
    implicitHeight: 28


    readonly property string tooltipText: "NixOS rebuild available"

    IconText {
        anchors.centerIn: parent
        text: "\uE627"   // sync
        color: root.seal
        font.pixelSize: 15
    }

    Process {
        id: updateProc
        command: ["bash", "-c", "dots-update-available >/dev/null 2>&1 && echo YES || echo NO"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: { rootMod.updateAvailable = this.text.trim() === "YES" }
        }
    }

    Connections {
        target: rootMod.root
        function onDotsUpdateCheckTickChanged() { updateProc.running = false; updateProc.running = true }
    }

    Timer {
        interval: 21600000   // 6h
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

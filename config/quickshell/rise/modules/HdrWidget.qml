pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: rootMod
    required property QtObject root

    implicitWidth: 22
    implicitHeight: 28

    property bool available: false
    property bool on: false
    readonly property string tooltipText: on ? "HDR: ON" : "HDR: OFF"

    Process {
        id: availProbe
        stdinEnabled: false
        command: ["dots-hdr", "available"]
        running: true
        onExited: function(exitCode) { rootMod.available = (exitCode === 0) }
    }

    FileView {
        id: flag
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
              + "/dots/indicators/hdr"
        watchChanges: true
        // no file is the normal "off" state, not an error
        printErrors: false
        onLoaded: rootMod.on = true
        onLoadFailed: rootMod.on = false
        onFileChanged: reload()
    }

    Process {
        id: toggle
        stdinEnabled: false
        command: ["dots-hdr", "toggle"]
    }

    IconText {
        anchors.centerIn: parent
        text: rootMod.on ? "hdr_on" : "hdr_off"
        font.pixelSize: 16
        color: rootMod.on
            ? root.seal
            : Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.45)
        Behavior on color { CAnim { ms: 150 } }
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onEntered: tip.show()
        onExited:  tip.hide()
        onClicked: { tip.hide(); toggle.running = true }
    }
}

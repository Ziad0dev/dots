import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../modules"

// One-click Process Killer / Resource Drawer (after AETHR Shell; SUPER+ALT+K,
// `qs -c rise ipc call processes toggle`), styled in Rise's grimoire/liquid-glass
// palette. Lists top user processes sorted by CPU or RAM with live search.
// Click sends SIGTERM; click again while armed (or right-click) sends SIGKILL.
PanelWindow {
    id: procWin
    required property var root

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-processes"
    WlrLayershell.keyboardFocus: root.processVisible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property bool loaded: false
    Component.onCompleted: loaded = true
    property real reveal: loaded && root.processVisible ? 1 : 0
    Behavior on reveal {
        Anim { kind: root.processVisible ? "spatial" : "exit" }
    }
    visible: reveal > 0.001

    property string sortBy: "cpu"   // "cpu" or "mem"
    property string query: ""
    property var items: []
    property string armedPid: ""
    property string armedMode: ""   // "term" (for protected session procs) or "kill"
    readonly property var protectedComms: ["Hyprland", "quickshell", "qs", "systemd", "dbus-broker", "dbus-daemon", "pipewire", "pipewire-pulse", "wireplumber", "Xwayland", "xdg-desktop-portal"]
    Timer { id: disarmTimer; interval: 3500; onTriggered: { procWin.armedPid = ""; procWin.armedMode = "" } }

    function isProtected(comm) {
        var raw = String(comm || "")
        var c = raw.replace(/^\./, "").replace(/-wrap\w*$/, "")
        return protectedComms.some(function (p) {
            return p === c || (p.indexOf(c) === 0 && raw.length >= 15) || c.indexOf(p + "-") === 0
        })
    }

    readonly property var filtered: {
        var q = query.trim().toLowerCase()
        if (q === "") return items
        return items.filter(function (p) {
            return p.comm.toLowerCase().indexOf(q) >= 0 || p.pid.indexOf(q) >= 0
        })
    }

    onVisibleChanged: {
        if (visible) {
            query = ""
            filterInput.text = ""
            armedPid = ""
            refresh()
            filterInput.forceActiveFocus()
        }
    }
    onSortByChanged: if (visible) refresh()

    function refresh() {
        psProc.running = false
        psProc.running = true
    }

    function killPid(pid, comm, force) {
        if (!/^[0-9]+$/.test(pid)) return
        var guarded = isProtected(comm)
        if (force) {
            if (guarded && !(armedPid === pid && armedMode === "kill")) {
                armedPid = pid
                armedMode = "kill"
                disarmTimer.restart()
                return
            }
            armedPid = ""
            armedMode = ""
            Quickshell.execDetached(["kill", "-KILL", "--", pid])
        } else if (armedPid === pid && armedMode === "kill") {
            armedPid = ""
            armedMode = ""
            Quickshell.execDetached(["kill", "-KILL", "--", pid])
        } else if (armedPid === pid && armedMode === "term") {
            armedMode = "kill"
            disarmTimer.restart()
            Quickshell.execDetached(["kill", "-TERM", "--", pid])
        } else if (guarded) {
            armedPid = pid
            armedMode = "term"
            disarmTimer.restart()
            return
        } else {
            armedPid = pid
            armedMode = "kill"
            disarmTimer.restart()
            Quickshell.execDetached(["kill", "-TERM", "--", pid])
        }
        refreshSoon.restart()
    }

    Timer { id: refreshSoon; interval: 300; onTriggered: procWin.refresh() }
    Timer {
        interval: 2200
        running: procWin.visible
        repeat: true
        onTriggered: procWin.refresh()
    }

    Process {
        id: psProc
        stdinEnabled: false
        command: [
            "ps", "-u", Quickshell.env("USER") || "1000",
            "-o", "pid=,pcpu=,rss=,comm=",
            "--sort=" + (procWin.sortBy === "mem" ? "-rss" : "-pcpu")
        ]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var out = []
                var lines = String(this.text || "").split("\n")
                for (var i = 0; i < lines.length && out.length < 40; i++) {
                    var m = lines[i].trim().match(/^(\d+)\s+([0-9.]+)\s+(\d+)\s+(.+)$/)
                    if (!m) continue
                    var rssMiB = Math.round(Number(m[3]) / 1024)
                    out.push({
                        pid: m[1],
                        cpu: m[2] + "%",
                        mem: rssMiB >= 1024 ? (rssMiB / 1024).toFixed(1) + "G" : rssMiB + "M",
                        comm: m[4].trim()
                    })
                }
                procWin.items = out
            }
        }
    }

    // dimmed scrim
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, 0.45 * procWin.reveal)
        MouseArea {
            anchors.fill: parent
            onClicked: root.processVisible = false
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: 520
        height: Math.min(parent.height - 110, 620)
        radius: root.glassMode ? 18 : 14
        color: root.cardFill
        border.width: 1
        border.color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.45)
        opacity: procWin.reveal
        scale: 0.94 + 0.06 * procWin.reveal
        PillShadow { theme: root; visible: root.styleShadow }

        // AMOLED liquid-glass top specular sheen
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, parent.radius - 1)
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, root.paperIsDark ? 0.11 : 0.06) }
                GradientStop { position: 0.28; color: "transparent" }
            }
        }
        // inner grimoire hairline rule
        Rectangle {
            anchors.fill: parent
            anchors.margins: 5
            radius: Math.max(0, parent.radius - 4)
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.16)
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            // gothic header
            Column {
                id: hdrCol
                width: parent.width
                spacing: 3

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    UiText { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "✦"; color: root.seal; font.pixelSize: 11 }
                    Text { textFormat: Text.PlainText; text: "Processes"; color: root.ink; font.family: root.gothic; font.pixelSize: 26 }
                    UiText { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: "✦"; color: root.seal; font.pixelSize: 11 }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: "Click × to terminate · click again (or right-click) to force kill"
                    color: root.sumi
                    font.family: "Cormorant Garamond"
                    font.italic: true
                    font.pixelSize: 13
                }

                Rectangle { width: parent.width; height: 1; color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.28) }
            }

            // filter + sort controls
            Row {
                id: ctrlRow
                width: parent.width
                height: 34
                spacing: 8

                Rectangle {
                    width: parent.width - sortRow.width - 8
                    height: parent.height
                    radius: 10
                    color: root.bg
                    border.width: 1
                    border.color: filterInput.activeFocus ? root.seal : root.sep

                    UiText {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText; text: "◈"; color: root.seal; font.pixelSize: 11
                    }
                    TextInput {
                        id: filterInput
                        x: 28; width: parent.width - 36; height: parent.height
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.ink
                        selectionColor: root.fillActive
                        selectedTextColor: root.ink
                        font.family: root.mono; font.pixelSize: 12
                        clip: true
                        onTextChanged: procWin.query = text
                        Keys.onEscapePressed: root.processVisible = false

                        UiText {
                            visible: filterInput.text === ""
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "Filter by name or PID…"
                            color: root.sumi
                            font.family: root.mono; font.pixelSize: 11
                        }
                    }
                }

                Row {
                    id: sortRow
                    spacing: 4
                    Repeater {
                        model: [ { id: "cpu", label: "CPU" }, { id: "mem", label: "RAM" } ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: procWin.sortBy === modelData.id
                            width: 48; height: 34; radius: 10
                            color: active ? root.fillActive : sortMa.containsMouse ? root.fillHover : root.fillIdle
                            border.width: 1
                            border.color: active ? root.seal : root.sep
                            UiText {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: parent.modelData.label
                                color: parent.active ? root.seal : root.sumi
                                font.family: root.mono; font.pixelSize: 10; font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: sortMa
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: procWin.sortBy = parent.modelData.id
                            }
                        }
                    }
                }
            }

            // process list
            ListView {
                id: procList
                width: parent.width
                height: parent.height - hdrCol.implicitHeight - ctrlRow.height - 24
                clip: true
                spacing: 4
                model: procWin.filtered

                delegate: Rectangle {
                    id: prow
                    required property var modelData
                    readonly property bool isArmed: procWin.armedPid === modelData.pid
                    width: procList.width
                    height: 34
                    radius: 9
                    color: isArmed
                        ? Qt.rgba(root.barAlert.r, root.barAlert.g, root.barAlert.b, 0.22)
                        : pMa.containsMouse ? root.fillHover : "transparent"
                    border.width: isArmed ? 1 : 0
                    border.color: root.barAlert
                    Behavior on color { CAnim { ms: 100 } }

                    MouseArea { id: pMa; anchors.fill: parent; hoverEnabled: true }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 10; width: parent.width - 20
                        spacing: 8

                        UiText {
                            width: 56; anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText; text: prow.modelData.pid
                            color: root.sumi; font.family: root.mono; font.pixelSize: 10
                        }
                        UiText {
                            width: parent.width - 56 - 52 - 52 - 54 - 32
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            textFormat: Text.PlainText; text: prow.modelData.comm
                            color: root.ink; font.family: root.mono; font.pixelSize: 12
                        }
                        UiText {
                            width: 52; horizontalAlignment: Text.AlignRight
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText; text: prow.modelData.cpu
                            color: procWin.sortBy === "cpu" ? root.seal : root.sumi
                            font.family: root.mono; font.pixelSize: 11
                        }
                        UiText {
                            width: 52; horizontalAlignment: Text.AlignRight
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText; text: prow.modelData.mem
                            color: procWin.sortBy === "mem" ? root.seal : root.sumi
                            font.family: root.mono; font.pixelSize: 11
                        }
                        Rectangle {
                            width: 54; height: 22; radius: 7
                            anchors.verticalCenter: parent.verticalCenter
                            color: prow.isArmed || kMa.containsMouse
                                ? Qt.rgba(root.barAlert.r, root.barAlert.g, root.barAlert.b, 0.28)
                                : root.fillIdle
                            border.width: prow.isArmed ? 1 : 0
                            border.color: root.barAlert
                            UiText {
                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: prow.isArmed
                                    ? (procWin.armedMode === "term" ? "TERM?" : "KILL!")
                                    : "×"
                                color: prow.isArmed || kMa.containsMouse ? root.barAlert : root.sumi
                                font.family: root.mono; font.pixelSize: 10; font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: kMa
                                anchors.fill: parent; hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: function (e) {
                                    procWin.killPid(prow.modelData.pid, prow.modelData.comm, e.button === Qt.RightButton)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

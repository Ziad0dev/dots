pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

GameCard {
    id: tasksCard
    property bool pollActive: false
    property string armedPid: ""
    readonly property list<string> protectedComms: [
        "Hyprland", "quickshell", "qs", "systemd", "dbus-broker",
        "dbus-daemon", "pipewire", "pipewire-pulse", "wireplumber",
        "Xwayland", "gamescope", "xdg-desktop-portal"
    ]

    title: "TASKS  ·  click End twice"

    ListModel { id: tasksModel }

    function isProtected(comm: string): bool {
        const raw = String(comm || "")
        const c = raw.replace(/^\./, "").replace(/-wrap\w*$/, "")
        for (let i = 0; i < protectedComms.length; i++) {
            const p = protectedComms[i]
            if (p === c || (p.startsWith(c) && raw.length >= 15) || c.startsWith(p + "-"))
                return true
        }
        return false
    }

    function parseOutput(rawText: string): void {
        tasksModel.clear()
        const lines = String(rawText || "").split("\n")
        for (let i = 0; i < lines.length && tasksModel.count < 5; i++)
            appendLine(lines[i])
    }

    function appendLine(line: string): void {
        const m = line.trim().match(/^(\d+)\s+([0-9.]+)\s+(\d+)\s+(.+)$/)
        if (!m || m[4] === "ps")
            return
        const mib = Math.round(Number(m[3]) / 1024)
        const mem = mib >= 1024 ? (mib / 1024).toFixed(1) + "G" : mib + "M"
        tasksModel.append({ pid: m[1], cpu: m[2], mem: mem, comm: m[4].trim() })
    }

    function hasTask(pid: string, comm: string): bool {
        for (let i = 0; i < tasksModel.count; i++) {
            const it = tasksModel.get(i)
            if (it.pid === pid && it.comm === comm)
                return true
        }
        return false
    }

    function endTask(pid: string, comm: string): void {
        if (isProtected(comm))
            return
        if (armedPid !== pid) {
            armedPid = pid
            disarm.restart()
            return
        }
        armedPid = ""
        if (!hasTask(pid, comm))
            return
        Quickshell.execDetached(["kill", "-TERM", "--", pid])
    }

    Timer { id: disarm; interval: 3000; onTriggered: tasksCard.armedPid = "" }

    Timer {
        interval: 2000
        running: tasksCard.pollActive
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!psProc.running) psProc.running = true
    }

    Process {
        id: psProc
        stdinEnabled: false
        command: ["ps", "-u", Quickshell.env("USER") || "root", "-o", "pid=,pcpu=,rss=,comm=", "--sort=-pcpu"]
        stdout: StdioCollector {
            onStreamFinished: tasksCard.parseOutput(this.text)
        }
    }

    Repeater {
        model: tasksModel
        delegate: Item {
            id: taskRow
            required property string pid
            required property string cpu
            required property string mem
            required property string comm
            readonly property bool guarded: tasksCard.isProtected(comm)
            readonly property bool armed: tasksCard.armedPid === pid

            width: parent.width
            height: 26

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 120
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: taskRow.comm
                color: tasksCard.root.ink
                font.family: tasksCard.root.mono
                font.pixelSize: 12
            }

            Text {
                anchors.right: endBtn.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: taskRow.cpu + "%  " + taskRow.mem
                color: tasksCard.root.sumi
                font.family: tasksCard.root.mono
                font.pixelSize: 10
            }

            Rectangle {
                id: endBtn
                visible: !taskRow.guarded
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                height: 20
                radius: 10
                color: taskRow.armed ? tasksCard.root.barAlert : (ema.containsMouse ? tasksCard.root.fillHover : tasksCard.root.fillIdle)

                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: taskRow.armed ? "Sure?" : "End"
                    color: taskRow.armed ? tasksCard.root.paper : tasksCard.root.ink
                    font.family: tasksCard.root.mono
                    font.pixelSize: 10
                }

                MouseArea {
                    id: ema
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tasksCard.endTask(taskRow.pid, taskRow.comm)
                }
            }
        }
    }

    Text {
        visible: tasksModel.count === 0
        textFormat: Text.PlainText
        text: "…"
        color: tasksCard.root.sumi
        font.family: tasksCard.root.mono
        font.pixelSize: 12
    }
}

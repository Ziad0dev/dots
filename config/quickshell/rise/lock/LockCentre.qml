pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// Lock screen side columns: now playing (left), system load & notifications (right).
// Notifications show only app name and relative time to avoid leaking body text.
Item {
    id: centre
    required property LockTheme theme
    property string notificationsPath: Quickshell.env("HOME") + "/.cache/qs-rise-notifications.json"
    readonly property double lockedAt: Date.now()
    readonly property bool roomy: width >= 1500
    readonly property int colWidth: Math.min(380, Math.round(width * 0.2))
    readonly property int sideMargin: Math.round(width * 0.06)
    property double nowMs: Date.now()

    function tint(c: color, a: real): color { return Qt.rgba(c.r, c.g, c.b, a) }
    function ago(ms: double): string {
        if (!(ms > 0)) return ""
        const s = Math.max(0, Math.round((centre.nowMs - ms) / 1000))
        if (s < 60) return "now"
        if (s < 3600) return Math.floor(s / 60) + "m"
        return s < 86400 ? Math.floor(s / 3600) + "h" : Math.floor(s / 86400) + "d"
    }

    Timer { interval: 30000; running: centre.visible; repeat: true; onTriggered: centre.nowMs = Date.now() }

    component Card: Rectangle {
        id: cardRoot
        default property alias content: inner.data
        property string title: ""
        width: centre.colWidth
        height: inner.implicitHeight + 36 + (title !== "" ? 18 : 0)
        radius: 20
        color: centre.tint(centre.theme.bg, 0.62)
        border.color: centre.tint(centre.theme.ink, 0.12)
        border.width: 1
        Text {
            visible: cardRoot.title !== ""
            x: 18; y: 14
            text: cardRoot.title.toUpperCase()
            textFormat: Text.PlainText
            color: centre.theme.seal
            font.family: centre.theme.mono
            font.pixelSize: 10
            font.letterSpacing: 3
        }
        Column {
            id: inner
            x: 18
            y: cardRoot.title !== "" ? 36 : 18
            width: cardRoot.width - 36
            spacing: 10
        }
    }

    component MeterRow: Column {
        id: meter
        required property string label
        required property real value
        width: parent ? parent.width : 0
        spacing: 4
        Row {
            width: meter.width
            Text {
                width: meter.width / 2
                text: meter.label
                color: centre.theme.sumi
                font.family: centre.theme.mono; font.pixelSize: 11
            }
            Text {
                width: meter.width / 2
                horizontalAlignment: Text.AlignRight
                text: meter.value < 0 ? "··" : Math.round(meter.value) + "%"
                color: meter.value >= 90 ? centre.theme.err : centre.theme.ink
                font.family: centre.theme.mono; font.pixelSize: 11
            }
        }
        Rectangle {
            width: meter.width; height: 4; radius: 2
            color: centre.tint(centre.theme.ink, 0.1)
            Rectangle {
                height: parent.height; radius: 2
                width: parent.width * Math.max(0, Math.min(1, meter.value / 100))
                color: meter.value >= 90 ? centre.theme.err : centre.theme.seal
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
    }

    component MediaBtn: Text {
        id: mbtn
        required property string glyph
        required property bool ok
        signal triggered()
        text: glyph
        color: ok ? (ctl.containsMouse ? centre.theme.seal : centre.theme.ink) : centre.tint(centre.theme.ink, 0.25)
        font.pixelSize: 20
        MouseArea {
            id: ctl
            anchors.fill: parent
            anchors.margins: -8
            hoverEnabled: true
            enabled: mbtn.ok
            cursorShape: Qt.PointingHandCursor
            onClicked: mbtn.triggered()
        }
    }

    // Left: now playing
    Column {
        visible: centre.roomy
        x: centre.sideMargin
        anchors.verticalCenter: parent.verticalCenter
        spacing: 16

        Card {
            id: mediaCard
            title: "Now playing"
            visible: media.player !== null
            Row {
                spacing: 14
                Rectangle {
                    width: 72; height: 72; radius: 12
                    color: centre.tint(centre.theme.ink, 0.06)
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: /^file:\/\//.test(media.art) ? media.art : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(144, 144)
                    }
                }
                Column {
                    width: mediaCard.width - 36 - 86
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text {
                        width: parent.width
                        text: media.title
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: centre.theme.ink
                        font.family: centre.theme.mono; font.pixelSize: 14
                    }
                    Text {
                        width: parent.width
                        text: media.artist
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: centre.theme.sumi
                        font.family: centre.theme.mono; font.pixelSize: 12
                    }
                }
            }
            Rectangle {
                width: parent.width; height: 3; radius: 2
                visible: media.length > 0
                color: centre.tint(centre.theme.ink, 0.12)
                Rectangle {
                    height: parent.height; radius: 2
                    width: parent.width * Math.min(1, media.position / Math.max(1, media.length))
                    color: centre.theme.seal
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 28
                MediaBtn { glyph: "⏮"; ok: media.player !== null && media.player.canGoPrevious; onTriggered: if (media.player) media.player.previous() }
                MediaBtn { glyph: media.playing ? "⏸" : "▶"; ok: media.player !== null && media.player.canTogglePlaying; onTriggered: if (media.player) media.player.togglePlaying() }
                MediaBtn { glyph: "⏭"; ok: media.player !== null && media.player.canGoNext; onTriggered: if (media.player) media.player.next() }
            }
        }
    }

    // Right: system load & notifications
    Column {
        visible: centre.roomy
        x: parent.width - centre.sideMargin - centre.colWidth
        anchors.verticalCenter: parent.verticalCenter
        spacing: 16

        Card {
            title: "System"
            MeterRow { label: "CPU"; value: res.cpu }
            MeterRow { label: "Memory"; value: res.mem }
            MeterRow { label: "Disk"; value: res.disk }
            Text {
                text: res.uptime
                textFormat: Text.PlainText
                color: centre.theme.sumi
                font.family: centre.theme.mono; font.pixelSize: 11
            }
        }

        Card {
            id: notifCard
            title: notes.away > 0 ? notes.away + " while you were away" : "Notifications"
            Text {
                visible: notesModel.count === 0
                text: "Nothing new"
                color: centre.theme.sumi
                font.family: centre.theme.mono; font.pixelSize: 12
            }
            Repeater {
                model: notesModel
                delegate: Row {
                    required property string appName
                    required property double timestamp
                    width: notifCard.width - 36
                    spacing: 10
                    Rectangle {
                        width: 6; height: 6; radius: 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: timestamp >= centre.lockedAt ? centre.theme.seal : centre.tint(centre.theme.ink, 0.2)
                    }
                    Text {
                        width: parent.width - 56
                        anchors.verticalCenter: parent.verticalCenter
                        text: appName
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: centre.theme.ink
                        font.family: centre.theme.mono; font.pixelSize: 12
                    }
                    Text {
                        width: 40
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignRight
                        text: centre.ago(timestamp)
                        color: centre.theme.sumi
                        font.family: centre.theme.mono; font.pixelSize: 10
                    }
                }
            }
        }
    }

    QtObject {
        id: media
        readonly property MprisPlayer player: {
            const ps = Mpris.players.values
            for (let i = 0; i < ps.length; i++) if (ps[i].isPlaying) return ps[i]
            return ps.length > 0 ? ps[0] : null
        }
        readonly property bool playing: player !== null && player.isPlaying
        readonly property string title: player ? String(player.trackTitle || "Unknown") : ""
        readonly property string artist: player ? String(player.trackArtist || "") : ""
        readonly property string art: player ? String(player.trackArtUrl || "") : ""
        readonly property real length: player && player.lengthSupported ? player.length : 0
        property real position: 0
    }
    Timer {
        interval: 1000
        running: centre.roomy && media.playing
        repeat: true
        triggeredOnStart: true
        onTriggered: if (media.player && media.player.positionSupported) media.position = media.player.position
    }

    QtObject {
        id: res
        property real cpu: -1
        property real mem: -1
        property real disk: -1
        property string uptime: ""
        property real lastTotal: 0
        property real lastIdle: 0
        property bool hasCpu: false

        function updateCpu(text: string): void {
            const parts = String(text).split("\n")[0].trim().split(/\s+/).slice(1).map(Number)
            if (parts.length < 4) return
            const idle = parts[3] + (parts[4] || 0)
            const total = parts.reduce((a, b) => a + b, 0)
            if (hasCpu && total > lastTotal)
                cpu = 100 * (1 - (idle - lastIdle) / (total - lastTotal))
            lastTotal = total
            lastIdle = idle
            hasCpu = true
        }
    }
    FileView { id: statFile; path: "/proc/stat"; printErrors: false }
    FileView { id: memFile; path: "/proc/meminfo"; printErrors: false }
    FileView { id: upFile; path: "/proc/uptime"; printErrors: false }
    Process {
        id: dfProc
        command: ["df", "--output=pcent", "/"]
        stdinEnabled: false
        stdout: StdioCollector {
            onStreamFinished: {
                const m = /(\d+)%/.exec(this.text)
                if (m) res.disk = Number(m[1])
            }
        }
    }
    Timer {
        interval: 2000
        running: centre.roomy
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            statFile.reload(); memFile.reload(); upFile.reload()
            res.updateCpu(statFile.text())
            const mt = /MemTotal:\s+(\d+)/.exec(memFile.text())
            const ma = /MemAvailable:\s+(\d+)/.exec(memFile.text())
            if (mt && ma) res.mem = 100 * (1 - Number(ma[1]) / Number(mt[1]))
            const up = Number(String(upFile.text()).split(" ")[0])
            if (up > 0) {
                const d = Math.floor(up / 86400), h = Math.floor(up % 86400 / 3600), mi = Math.floor(up % 3600 / 60)
                res.uptime = "up " + (d ? d + "d " : "") + h + "h " + mi + "m"
            }
            if (!dfProc.running) dfProc.running = true
        }
    }

    QtObject { id: notes; property int away: 0 }
    ListModel { id: notesModel }
    FileView {
        path: centre.notificationsPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            notesModel.clear()
            notes.away = 0
            try {
                const arr = JSON.parse(text())
                if (!Array.isArray(arr)) return
                for (let i = 0; i < arr.length; i++) {
                    const t = Number(arr[i].time || 0)
                    if (t >= centre.lockedAt) notes.away++
                    if (i < 6) notesModel.append({ appName: String(arr[i].appName || "App"), timestamp: t })
                }
            } catch (e) {}
        }
    }
}

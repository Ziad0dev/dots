pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../IconMap.js" as IconMap

Item {
    id: rootMod
    // folded readings show while true (the bar sets it from hover)
    property bool detail: true
    required property QtObject root
    property string gid: "G11"

    property string mode: "none"    // "wifi" | "ethernet" | "none"
    property string ssid: ""
    property int signal: 0
    property string iface: ""
    property string ifaceCur: ""

    // ── speed tracking ──
    property real prevRx: -1; property real prevTx: -1; property real prevMs: 0
    property real dlRate: 0; property real ulRate: 0
    property variant dlHistory: []; property variant ulHistory: []
    readonly property int maxSamples: 30

    function formatSpeed(bps) {
        var mb = bps / 1048576
        var s = mb < 10 ? mb.toFixed(2) : mb.toFixed(1)
        return s.padStart(5) + "M"  // always 6 chars: " 0.00M" … "100.0M"
    }

    function _pushSample(hist, val) {
        var next = hist.slice()
        next.push(val)
        if (next.length > maxSamples) next.shift()
        return next
    }

    function updateSpeeds(rx, tx, now) {
        if (prevRx >= 0 && prevMs > 0) {
            var dt = (now - prevMs) / 1000
            if (dt > 0) {
                dlRate = Math.max(0, (rx - prevRx) / dt)
                ulRate = Math.max(0, (tx - prevTx) / dt)
                dlHistory = _pushSample(dlHistory, dlRate)
                ulHistory = _pushSample(ulHistory, ulRate)
            }
        }
        prevRx = rx; prevTx = tx; prevMs = now
    }

    readonly property list<string> wifiIcons: [
        "signal_wifi_0_bar", "network_wifi_1_bar", "network_wifi_2_bar",
        "network_wifi_3_bar", "signal_wifi_4_bar"
    ]
    readonly property string wifiIconName: signal > 0
        ? wifiIcons[Math.min(4, Math.floor(signal / 22))]
        : "signal_wifi_off"

    readonly property string tooltipText: {
        if (mode === "wifi") return ssid + " · " + signal + "%"
        if (mode === "ethernet") return "↓ " + formatSpeed(dlRate) + "/s  ↑ " + formatSpeed(ulRate) + "/s"
        return "Offline"
    }

    // hideable via modNetwork — but only on ethernet/none; on WiFi always shown
    implicitWidth: (root.modNetwork || mode === "wifi") ? (row.implicitWidth + 18) : 0
    // mirror the connection type so the ControlPanel can gate the Network toggle
    Binding { target: rootMod.root; property: "networkMode"; value: rootMod.mode }
    implicitHeight: 28

    Rectangle {
        x: 0; anchors.verticalCenter: parent.verticalCenter
        width: Math.round(row.implicitWidth) + 18; height: rootMod.root.pillH; radius: rootMod.root.pillRadius
        color: rootMod.root.widgetFillColor(rootMod.gid)
        border.color: rootMod.root.widgetBorderColor(rootMod.gid); border.width: rootMod.root.widgetBorderWidth(rootMod.gid)
        PillShadow { theme: rootMod.root }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5

        BarLabel {
            root: rootMod.root
            anchors.verticalCenter: parent.verticalCenter
            visible: !rootMod.root.compactNetwork
            label: "NET"
            glyph: "swap_vert"
            tint: rootMod.mode === "none"
                ? Qt.rgba(rootMod.root.seal.r, rootMod.root.seal.g, rootMod.root.seal.b, 0.7)
                : Qt.rgba(rootMod.root.ink.r, rootMod.root.ink.g, rootMod.root.ink.b, 0.6)
        }

        // ── ethernet: dual sparkline ──
        DetailFold {
            anchors.verticalCenter: parent.verticalCenter
            shown: rootMod.detail && rootMod.mode === "ethernet" && !rootMod.root.compactNetwork
            contentWidth: netGraph.implicitWidth
            contentHeight: netGraph.implicitHeight
            Canvas {
                id: netGraph
                visible: rootMod.mode === "ethernet" && !rootMod.root.compactNetwork
                width: 36; height: 14; implicitWidth: 36; implicitHeight: 14
                anchors.verticalCenter: parent.verticalCenter

                property color tint: rootMod.root.seal
                onTintChanged: requestPaint()
                property color upTint: rootMod.root.barValueSoft
                onUpTintChanged: requestPaint()

                function _drawLine(ctx, history, maxV, col, fillAlpha, strokeW) {
                    if (history.length < 2) return
                    var pts = []
                    var last = history.length - 1
                    for (var i = 0; i < history.length; i++) {
                        pts.push({
                            x: width - ((last - i) / (rootMod.maxSamples - 1)) * width,
                            y: height - (history[i] / maxV) * height
                        })
                    }
                    ctx.beginPath()
                    ctx.moveTo(pts[0].x, height); ctx.lineTo(pts[0].x, pts[0].y)
                    for (var j = 1; j < pts.length; j++) {
                        var cx = (pts[j - 1].x + pts[j].x) / 2
                        ctx.bezierCurveTo(cx, pts[j - 1].y, cx, pts[j].y, pts[j].x, pts[j].y)
                    }
                    ctx.lineTo(pts[pts.length - 1].x, height); ctx.closePath()
                    ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, fillAlpha); ctx.fill()

                    ctx.beginPath()
                    ctx.moveTo(pts[0].x, pts[0].y)
                    for (var k = 1; k < pts.length; k++) {
                        var mx = (pts[k - 1].x + pts[k].x) / 2
                        ctx.bezierCurveTo(mx, pts[k - 1].y, mx, pts[k].y, pts[k].x, pts[k].y)
                    }
                    ctx.strokeStyle = col; ctx.lineWidth = strokeW
                    ctx.lineCap = "round"; ctx.lineJoin = "round"; ctx.stroke()
                }

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    var dl = rootMod.dlHistory, ul = rootMod.ulHistory
                    if (dl.length < 2 && ul.length < 2) return
                    var maxV = 1
                    for (var n = 0; n < dl.length; n++) if (dl[n] > maxV) maxV = dl[n]
                    for (var m = 0; m < ul.length; m++) if (ul[m] > maxV) maxV = ul[m]
                    maxV *= 1.15
                    _drawLine(ctx, dl, maxV, rootMod.root.seal, 0.12, 1.5)
                    _drawLine(ctx, ul, maxV, upTint, 0.10, 1.0)
                }

                Connections {
                    target: rootMod
                    function onDlHistoryChanged() { netGraph.requestPaint() }
                    function onUlHistoryChanged() { netGraph.requestPaint() }
                }
                Component.onCompleted: requestPaint()
            }
        }

        // ── ethernet: down/up speed, stacked to save width ──
        DetailFold {
            anchors.verticalCenter: parent.verticalCenter
            shown: rootMod.detail && rootMod.mode === "ethernet" && !rootMod.root.compactNetwork
            contentWidth: foldValue8.implicitWidth
            contentHeight: foldValue8.implicitHeight
            Column {
                id: foldValue8
                anchors.verticalCenter: parent.verticalCenter
                visible: rootMod.mode === "ethernet" && !rootMod.root.compactNetwork
                spacing: 0
                UiText {
                    width: 54; height: 11; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignRight
                    text: "↓" + rootMod.formatSpeed(rootMod.dlRate)
                    color: rootMod.root.barValue; font.family: rootMod.root.mono; font.pixelSize: 10
                }
                UiText {
                    width: 54; height: 11; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignRight
                    text: "↑" + rootMod.formatSpeed(rootMod.ulRate)
                    color: rootMod.root.barValueSoft; font.family: rootMod.root.mono; font.pixelSize: 10
                }
            }
        }

        // ── wifi / compact icons ──
        IconText {
            anchors.verticalCenter: parent.verticalCenter
            visible: rootMod.mode === "wifi"
            text: IconMap.icon(rootMod.wifiIconName)
            color: rootMod.root.compactNetwork ? rootMod.root.seal : rootMod.root.ink
            font.pixelSize: rootMod.root.compactNetwork ? 15 : 14
            Behavior on color { CAnim { ms: 160 } }
        }
        IconText {
            anchors.verticalCenter: parent.verticalCenter
            visible: rootMod.root.compactNetwork && rootMod.mode !== "wifi"
            text: IconMap.icon(rootMod.mode === "ethernet" ? "lan" : "signal_wifi_off")
            color: rootMod.mode === "ethernet"
                ? rootMod.root.seal
                : Qt.rgba(rootMod.root.seal.r, rootMod.root.seal.g, rootMod.root.seal.b, 0.65)
            font.pixelSize: rootMod.mode === "ethernet" ? 14 : 15
            Behavior on color { CAnim { ms: 160 } }
        }

        // ── wifi: ssid ──
        DetailFold {
            anchors.verticalCenter: parent.verticalCenter
            shown: rootMod.detail && rootMod.mode === "wifi" && !rootMod.root.compactNetwork
            contentWidth: foldValue9.implicitWidth
            contentHeight: foldValue9.implicitHeight
            UiText {
                id: foldValue9
                anchors.verticalCenter: parent.verticalCenter
                visible: rootMod.mode === "wifi" && !rootMod.root.compactNetwork
                text: rootMod.ssid
                color: rootMod.root.barValue; font.family: rootMod.root.mono; font.pixelSize: 12; font.letterSpacing: 1
            }
        }
    }

    Process { id: wifiRadio; command: ["rfkill", "toggle", "wifi"] }

    function netRefresh() { routeFile.reload() }

    function fetchSsid() {
        if (rootMod.ifaceCur === "") { rootMod.ssid = ""; return }
        ssidProc.running = false
        ssidProc.command = ["bash", "-c",
            "iw dev \"$1\" link 2>/dev/null | sed -n 's/^[[:space:]]*SSID: //p' | head -1", "_", rootMod.ifaceCur]
        ssidProc.running = true
    }

    Process {
        id: ssidProc
        running: false
        stdout: StdioCollector { onStreamFinished: rootMod.ssid = String(this.text || "").trim() }
    }

    FileView {
        id: routeFile
        path: "/proc/net/route"
        onLoaded: {
            var best = "", bestMetric = -1
            var lines = String(routeFile.text() || "").split("\n")
            for (var i = 1; i < lines.length; i++) {
                var f = lines[i].trim().split(/\s+/)
                if (f.length < 8 || f[1] !== "00000000") continue
                var m = parseInt(f[6]); if (isNaN(m)) m = 0
                if (bestMetric < 0 || m < bestMetric) { bestMetric = m; best = f[0] }
            }
            if (best === "") {
                rootMod.ifaceCur = ""; rootMod.mode = "none"; rootMod.ssid = ""
                rootMod.prevRx = -1; rootMod.prevTx = -1
                return
            }
            if (best !== rootMod.ifaceCur) {
                rootMod.ifaceCur = best; rootMod.prevRx = -1; rootMod.prevTx = -1
                rootMod.ssid = ""; rootMod.fetchSsid()
            }
            rootMod.iface = best
            wirelessFile.reload(); devFile.reload()
        }
        onLoadFailed: { rootMod.ifaceCur = ""; rootMod.mode = "none"; rootMod.prevRx = -1; rootMod.prevTx = -1 }
    }

    FileView {
        id: wirelessFile
        path: "/proc/net/wireless"
        onLoaded: {
            var isWifi = false, qual = 0
            var lines = String(wirelessFile.text() || "").split("\n")
            for (var i = 2; i < lines.length; i++) {
                var line = lines[i].trim(), c = line.indexOf(":")
                if (c < 0 || line.substring(0, c).trim() !== rootMod.ifaceCur) continue
                isWifi = true
                var f = line.substring(c + 1).trim().split(/\s+/)
                var lvl = parseFloat(String(f[2] || "").replace(".", ""))
                if (!isNaN(lvl)) qual = Math.max(0, Math.min(100, Math.round((lvl + 110) * 100 / 70)))
                break
            }
            rootMod.mode = isWifi ? "wifi" : "ethernet"
            if (isWifi) rootMod.signal = qual
        }
        onLoadFailed: if (rootMod.ifaceCur !== "") rootMod.mode = "ethernet"
    }

    FileView {
        id: devFile
        path: "/proc/net/dev"
        onLoaded: {
            if (rootMod.ifaceCur === "") return
            var lines = String(devFile.text() || "").split("\n")
            for (var i = 2; i < lines.length; i++) {
                var line = lines[i].trim(), c = line.indexOf(":")
                if (c < 0 || line.substring(0, c).trim() !== rootMod.ifaceCur) continue
                var f = line.substring(c + 1).trim().split(/\s+/)
                rootMod.updateSpeeds(parseFloat(f[0]) || 0, parseFloat(f[8]) || 0, Date.now())
                break
            }
        }
    }

    // Fast (2 s) while pill is shown, panel is open, or on Wi-Fi; 60 s when hidden on Ethernet/offline.
    readonly property bool fastPoll: root.modNetwork || root.isPanelOpen("network") || mode === "wifi"
    onFastPollChanged: if (fastPoll) rootMod.netRefresh()

    Timer {
        interval: rootMod.fastPoll ? 2000 : 60000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: rootMod.netRefresh()
    }
    Timer {
        interval: 30000; running: rootMod.mode === "wifi"; repeat: true
        onTriggered: rootMod.fetchSsid()
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText; popout: "network" }
    Process { id: clickRunner; command: ["bash", "-c", rootMod.root.launchWifiCmd] }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onEntered: tip.show()
        onExited: tip.hide()
        onClicked: (e) => {
            tip.hide()
            if (e.button === Qt.RightButton) { clickRunner.running = false; clickRunner.running = true }
            else if (e.button === Qt.MiddleButton) { wifiRadio.running = false; wifiRadio.running = true }
            else rootMod.root.popout.click("network")
        }
    }
}

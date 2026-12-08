pragma ComponentBehavior: Bound

import QtQuick
import "../modules"
import "dash"
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Dashboard (SUPER+I, hover the lower-left frame corner, `ipc call dashboard toggle`).
// Laid out after Caelestia's: a wide card with Dashboard · Media · Performance ·
// Weather tabs, Material 3 shapes and type, colour roles derived from the active
// palette so it follows every theme. With the frame on it grows out of the
// bottom-left corner (FrameCard "bottom"). The tabs live in panels/dash/.
PanelWindow {
    id: dash
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-dashboard"

    readonly property int barBottom: 35
    readonly property int gap: 8
    readonly property bool framed: root.frameOn
    readonly property int bottomBand: root.barPosition === "bottom" ? barBottom : (framed ? root.frameThickness : 0)

    // ── Material 3 colour roles (dash/M3Palette), re-exported for the tabs ──
    M3Palette { id: m3; root: dash.root }
    property alias primary: m3.primary
    property alias secondary: m3.secondary
    property alias tertiary: m3.tertiary
    property alias error: m3.error
    property alias inkOnPrimary: m3.inkOnPrimary
    property alias onSurface: m3.onSurface
    property alias onSurfaceVariant: m3.onSurfaceVariant
    property alias outline: m3.outline
    property alias outlineVariant: m3.outlineVariant
    property alias surfaceContainer: m3.surfaceContainer
    property alias surfaceContainerHigh: m3.surfaceContainerHigh
    property alias surfaceContainerHighest: m3.surfaceContainerHighest
    property alias primaryContainer: m3.primaryContainer
    property alias secondaryContainer: m3.secondaryContainer
    property alias tertiaryContainer: m3.tertiaryContainer
    property alias inkOnPrimaryContainer: m3.inkOnPrimaryContainer
    property alias inkOnSecondaryContainer: m3.inkOnSecondaryContainer
    property alias inkOnTertiaryContainer: m3.inkOnTertiaryContainer
    property alias blood: m3.blood
    property alias bloodText: m3.bloodText
    property alias bone: m3.bone
    property alias ash: m3.ash

    // ── clock / session ──
    property date now: new Date()
    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: dash.visible
        onTriggered: dash.now = new Date()
    }
    readonly property string user: Quickshell.env("USER") || ""
    property string host: ""
    property real uptimeS: 0
    readonly property string uptimeText: {
        var m = Math.floor(uptimeS / 60), h = Math.floor(m / 60), d = Math.floor(h / 24)
        return d > 0 ? d + "d " + (h % 24) + "h" : h > 0 ? h + "h " + (m % 60) + "m" : m + "m"
    }
    property variant quote: ({ text: "", author: "" })
    Process {
        id: sessionProc
        command: ["bash", "-c", "cat /proc/sys/kernel/hostname; cut -d' ' -f1 /proc/uptime; shuf -n1 \"$1\" 2>/dev/null || echo",
                  "_", Qt.resolvedUrl("../quotes.txt").toString().replace(/^file:\/\//, "")]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = String(this.text || "").trim().split("\n")
                dash.host = l[0] || ""
                dash.uptimeS = parseFloat(l[1] || "0") || 0
                var q = (l[2] || "").split("|")
                dash.quote = { text: (q[0] || "").trim(), author: (q[1] || "").trim() }
            }
        }
    }

    // ── weather (wttr.in, fetched while open, at most every 10 min) ──
    property variant wx: null
    property double wxFetched: 0
    readonly property bool wxLoading: wxProc.running
    readonly property variant wxIcons: ({
        "119": "cloud", "122": "cloud",
        "143": "foggy", "248": "foggy", "260": "foggy",
        "200": "thunderstorm", "386": "thunderstorm", "389": "thunderstorm", "392": "thunderstorm", "395": "thunderstorm",
        "179": "weather_snowy", "182": "weather_snowy", "185": "weather_snowy", "227": "weather_snowy", "230": "weather_snowy",
        "317": "weather_snowy", "320": "weather_snowy", "323": "weather_snowy", "326": "weather_snowy", "329": "weather_snowy",
        "332": "weather_snowy", "335": "weather_snowy", "338": "weather_snowy", "350": "weather_snowy", "362": "weather_snowy",
        "365": "weather_snowy", "368": "weather_snowy", "371": "weather_snowy", "374": "weather_snowy", "377": "weather_snowy"
    })
    Process {
        id: wxProc
        command: ["curl", "-fs", "--max-time", "5", "https://wttr.in?format=j1"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(String(this.text || ""))
                    var c = d.current_condition[0], days = d.weather || [], today = days[0]
                    var area = d.nearest_area && d.nearest_area[0]
                    var astro = today && today.astronomy && today.astronomy[0]
                    dash.wx = {
                        code: parseInt(c.weatherCode),
                        tempC: c.temp_C, tempF: c.temp_F,
                        feelsC: c.FeelsLikeC, feelsF: c.FeelsLikeF,
                        desc: c.weatherDesc && c.weatherDesc[0] ? c.weatherDesc[0].value : "",
                        humidity: c.humidity, wind: c.windspeedKmph, windDir: c.winddir16Point || "",
                        pressure: c.pressure, uv: c.uvIndex, visibility: c.visibility, precip: c.precipMM,
                        minC: today ? today.mintempC : "", maxC: today ? today.maxtempC : "",
                        minF: today ? today.mintempF : "", maxF: today ? today.maxtempF : "",
                        sunrise: astro ? astro.sunrise : "", sunset: astro ? astro.sunset : "",
                        place: area && area.areaName && area.areaName[0] ? area.areaName[0].value : "",
                        forecast: days.map(function (w) {
                            var noon = w.hourly && (w.hourly[4] || w.hourly[0])
                            var rain = 0
                            for (var i = 0; w.hourly && i < w.hourly.length; i++)
                                rain = Math.max(rain, parseInt(w.hourly[i].chanceofrain) || 0)
                            return { date: w.date, minC: w.mintempC, maxC: w.maxtempC, minF: w.mintempF, maxF: w.maxtempF,
                                     code: noon ? parseInt(noon.weatherCode) : 113, rain: rain }
                        })
                    }
                    dash.wxFetched = Date.now()
                } catch (e) { }
            }
        }
    }
    // wttr.in condition code → Material Symbols name (day forms for forecasts)
    function wxIcon(code, day) {
        var h = now.getHours()
        var suffix = (!day && (h < 6 || h >= 19)) ? "night" : "day"
        if (code === 113) return "clear_" + suffix
        if (code === 116) return "partly_cloudy_" + suffix
        return wxIcons[String(code)] || "rainy"
    }
    function deg(c, f) { return (root.weatherImperial ? f : c) + "°" }

    onVisibleChanged: if (visible) {
        sessionProc.running = false; sessionProc.running = true
        if (Date.now() - wxFetched > 600000) { wxProc.running = false; wxProc.running = true }
    }

    // ── now playing ──
    MprisSelect { id: sel }
    readonly property QtObject player: sel.player
    readonly property bool playing: sel.playing
    property real pos: 0
    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: dash.visible && dash.player !== null
        onTriggered: dash.pos = dash.player ? (dash.player.position || 0) : 0
    }
    function clock(sec) {
        if (!(sec > 0)) return "0:00"
        var m = Math.floor(sec / 60), x = Math.floor(sec % 60)
        return m + ":" + (x < 10 ? "0" : "") + x
    }

    // ── shortcuts ──
    // detached: the dashboard unloads after closing, which would kill a child
    function run(cmd) {
        root.closePanel("dashboard")
        Quickshell.execDetached(["bash", "-c", cmd])
    }
    function action(a) {
        if (a === "lock") run("dots-lock")
        else if (a === "shot") run("sleep 0.4; dots-shot region")
        else if (a === "themes") { root.closePanel("dashboard"); root.openPanel("drawer", "") }
        else if (a === "power") { root.closePanel("dashboard"); root.openPanel("session", "") }
        else { root.closePanel("dashboard"); root.openPanel("control", "") }
    }

    // ── tabs ──
    property string tab: "dashboard"
    readonly property variant tabs: [
        { id: "dashboard", label: "Almanac", sign: "☉" },
        { id: "media", label: "Hymns", sign: "♀" },
        { id: "performance", label: "Engine", sign: "☿" },
        { id: "weather", label: "Omens", sign: "☽" }
    ]
    readonly property int tabIndex: Math.max(0, tabs.findIndex(function (t) { return t.id === dash.tab }))
    function stepTab(d) { tab = tabs[(tabIndex + d + tabs.length) % tabs.length].id }

    // ── network rates from /proc/net/dev (only while the performance tab shows) ──
    function push(arr, v) { var a = arr.slice(); a.push(v); if (a.length > root.histLen) a.shift(); return a }
    property real rxRate: 0
    property real txRate: 0
    property variant rxHist: []
    property variant txHist: []
    property variant _net: null
    Timer {
        interval: 2000; repeat: true; triggeredOnStart: true
        running: dash.visible && dash.tab === "performance"
        onTriggered: { netProc.running = false; netProc.running = true }
    }
    Process {
        id: netProc
        command: ["awk", "NR > 2 && $1 !~ /^(lo|docker|veth|br-|virbr)/ { rx += $2; tx += $10 } END { print rx, tx }", "/proc/net/dev"]
        stdout: StdioCollector {
            onStreamFinished: {
                var f = String(this.text || "").trim().split(/\s+/), now = Date.now()
                var rx = parseFloat(f[0]) || 0, tx = parseFloat(f[1]) || 0
                if (dash._net) {
                    var dt = Math.max(0.5, (now - dash._net.t) / 1000)
                    dash.rxRate = Math.max(0, (rx - dash._net.rx) / dt)
                    dash.txRate = Math.max(0, (tx - dash._net.tx) / dt)
                    dash.rxHist = dash.push(dash.rxHist, dash.rxRate)
                    dash.txHist = dash.push(dash.txHist, dash.txRate)
                }
                dash._net = { t: now, rx: rx, tx: tx }
            }
        }
    }
    function rate(b) {
        return b >= 1048576 ? (b / 1048576).toFixed(1) + " MB/s" : b >= 1024 ? (b / 1024).toFixed(0) + " KB/s" : Math.round(b) + " B/s"
    }

    // loaded on open (VariantRoot): start closed so the reveal animates
    property bool loaded: false
    Component.onCompleted: loaded = true
    property real reveal: loaded && root.isPanelOpen("dashboard") ? 1 : 0
    Behavior on reveal {
        Anim { kind: dash.root.isPanelOpen("dashboard") ? "spatial" : "exit" }
    }
    visible: reveal > 0.001
    WlrLayershell.keyboardFocus: root.isPanelOpen("dashboard") && !root.dashboardHoverOpened
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        onClicked: dash.root.closePanel("dashboard")
    }

    // hover-opened: close once the pointer has left the card and the frame bands
    // it grew out of (the left band below it and the bottom band under it)
    Item {
        x: 0; y: card.y
        width: card.x; height: parent.height - y
        HoverHandler { id: leftStripHover }
    }
    Item {
        x: 0; y: card.y + card.height
        width: card.x + card.width; height: parent.height - y
        HoverHandler { id: bottomStripHover }
    }
    Timer {
        interval: 350
        running: dash.root.dashboardHoverOpened && dash.root.isPanelOpen("dashboard") && !cardHover.hovered
            && !leftStripHover.hovered && !bottomStripHover.hovered
        onTriggered: dash.root.closePanel("dashboard")
    }

    FrameCard { root: dash.root; card: card; reveal: dash.reveal; edge: "bottom" }
    Rectangle {
        id: card
        // the tabs take the panel as `dash`; `dash: dash` there would bind the
        // tab's own property to itself, so they get it through this
        readonly property QtObject panel: dash
        readonly property int pad: 16
        // one size for every tab (the largest), so switching tabs never moves the
        // tab bar out from under the pointer; smaller tabs stretch to fill it
        readonly property real contentW: Math.max(ovTab.implicitWidth, medTab.implicitWidth, perfTab.implicitWidth, wxTab.implicitWidth)
        readonly property real contentH: Math.max(ovTab.implicitHeight, medTab.implicitHeight, perfTab.implicitHeight, wxTab.implicitHeight)
        width: contentW + 2 * pad
        height: tabBar.height + 12 + contentH + 2 * pad
        Behavior on width { Anim { kind: "size"; ms: 280 } }
        Behavior on height { Anim { kind: "size"; ms: 280 } }
        x: dash.framed ? dash.root.frameThickness : dash.gap
        y: parent.height - dash.bottomBand - (dash.framed ? 0 : dash.gap) - height
        radius: dash.reveal > 0.001 ? dash.root.panelRadius : 0
        color: m3.sheet   // readable over any wallpaper (FrameCard still melts it into the frame)
        border.color: dash.root.liquidGlass ? Qt.rgba(1, 1, 1, 0.14) : dash.root.pillBorder
        border.width: dash.root.liquidGlass ? 1 : dash.root.frameCardBorderW
        clip: true
        PillShadow { theme: dash.root; visible: dash.root.styleShadow && !dash.root.frameOn }

        // Specular top-edge highlight when Liquid Glass is active
        Rectangle {
            visible: dash.root.liquidGlass
            z: 10
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 18; rightMargin: 18; topMargin: 1 }
            height: 1
            color: Qt.rgba(1, 1, 1, 0.22)
        }

        opacity: dash.reveal
        transform: Translate { y: (1 - dash.reveal) * 56 }
        focus: dash.root.isPanelOpen("dashboard")
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) { dash.root.closePanel("dashboard"); event.accepted = true }
            else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4) { dash.tab = dash.tabs[event.key - Qt.Key_1].id; event.accepted = true }
            else if (event.key === Qt.Key_Tab) { dash.stepTab(1); event.accepted = true }
            else if (event.key === Qt.Key_Backtab) { dash.stepTab(-1); event.accepted = true }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }
        HoverHandler { id: cardHover }

        DashTabBar {
            id: tabBar
            dash: card.panel
            x: card.pad; y: card.pad - 6
            width: card.width - 2 * card.pad
        }

        // ── the current tab ──
        // all four live while the dashboard is open (it unloads on close); a hidden
        // tab stops its own timers, cava and lyrics, which all follow `visible`
        Item {
            id: view
            x: card.pad
            y: tabBar.y + tabBar.height + 12
            width: card.contentW
            height: card.contentH
            Overview { id: ovTab; dash: card.panel; anchors.fill: parent; shown: dash.tab === "dashboard" }
            MediaTab { id: medTab; dash: card.panel; anchors.fill: parent; shown: dash.tab === "media" }
            PerformanceTab { id: perfTab; dash: card.panel; anchors.fill: parent; shown: dash.tab === "performance" }
            WeatherTab { id: wxTab; dash: card.panel; anchors.fill: parent; shown: dash.tab === "weather" }
        }
    }
}

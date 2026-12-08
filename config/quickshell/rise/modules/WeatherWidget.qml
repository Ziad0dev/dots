pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: rootMod
    required property QtObject root

    property string weatherIcon: "·"
    property string weatherPlace: ""
    property string weatherTemp: ""
    property string weatherDesc: ""
    property bool weatherLoaded: false
    property bool weatherUnavailable: false

    // honor the global imperial toggle in the widget tooltip too (the panel already converts);
    // the fetch stores temp in °C, so convert here when imperial is set
    readonly property string weatherTempStr: root.weatherImperial
        ? (Math.round((parseFloat(weatherTemp) || 0) * 9 / 5 + 32) + "°F")
        : (weatherTemp + "°C")
    readonly property string tooltipText: weatherUnavailable
        ? (weatherLoaded
            ? "Weather stale · " + ((weatherPlace ? weatherPlace + " · " : "") + weatherTempStr + (weatherDesc ? " / " + weatherDesc : ""))
            : "Weather offline")
        : (weatherLoaded
            ? (weatherPlace ? weatherPlace + " · " : "") + weatherTempStr + (weatherDesc ? " / " + weatherDesc : "")
            : "Weather…")

    implicitWidth: root.modWeather ? ico.implicitWidth : 0
    implicitHeight: 28

    function refresh(force) {
        if (weatherProc.running) {
            if (!force) return
            weatherProc.running = false
        }
        weatherProc.running = true
    }

    Process {
        id: weatherProc
        running: false
        command: ["curl", "-fs", "--max-time", "3", "https://wttr.in?format=j1"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const txt = String(this.text || "").trim()
                if (txt === "") {
                    rootMod.weatherUnavailable = true
                    return
                }
                try {
                    const d = JSON.parse(txt)
                    const current = d.current_condition && d.current_condition[0] ? d.current_condition[0] : null
                    const area = d.nearest_area && d.nearest_area[0] ? d.nearest_area[0] : null
                    const astronomy = d.weather && d.weather[0] && d.weather[0].astronomy
                        ? d.weather[0].astronomy[0]
                        : null
                    if (!current) {
                        rootMod.weatherUnavailable = true
                        return
                    }

                    rootMod.weatherIcon = rootMod.glyphForCode(
                        current.weatherCode,
                        rootMod.isNight(astronomy ? astronomy.sunrise : "", astronomy ? astronomy.sunset : "")
                    )
                    rootMod.weatherTemp = current.temp_C || ""
                    rootMod.weatherDesc = current.weatherDesc && current.weatherDesc[0]
                        ? current.weatherDesc[0].value || ""
                        : ""
                    rootMod.weatherPlace = area && area.areaName && area.areaName[0]
                        ? area.areaName[0].value || ""
                        : ""
                    rootMod.weatherLoaded = true
                    rootMod.weatherUnavailable = false
                } catch (e) {
                    rootMod.weatherUnavailable = true
                }
            }
        }
    }

    Timer {
        interval: 60000
        running: root.modWeather || root.isPanelOpen("weather")
        repeat: true
        triggeredOnStart: true
        onTriggered: rootMod.refresh(false)
    }

    function minutesForClock(s) {
        const m = String(s || "").match(/^(\d{1,2}):(\d{2})\s*([AP]M)$/i)
        if (!m) return -1
        let h = parseInt(m[1]) || 0
        const min = parseInt(m[2]) || 0
        const ap = m[3].toUpperCase()
        if (ap === "PM" && h !== 12) h += 12
        if (ap === "AM" && h === 12) h = 0
        return h * 60 + min
    }

    function isNight(sunrise, sunset) {
        const rise = minutesForClock(sunrise)
        const set = minutesForClock(sunset)
        if (rise < 0 || set < 0) return false
        const now = new Date()
        const mins = now.getHours() * 60 + now.getMinutes()
        return mins < rise || mins >= set
    }

    function glyphForCode(code: string, night: bool): string {
        const n = parseInt(code) || 0
        const pair = (d, ni) => String.fromCodePoint(night ? ni : d)
        if (n === 113) return pair(0xe30d, 0xe32b)
        if (n === 116) return pair(0xe302, 0xe32e)
        const flat = { 119: 0xe33d, 122: 0xe33d, 143: 0xe313, 248: 0xe313, 260: 0xe313 }
        if (flat[n]) return String.fromCodePoint(flat[n])
        if ([176, 263, 266, 293, 296, 353].indexOf(n) >= 0) return pair(0xe308, 0xe333)
        if ([179, 227, 230, 323, 326, 368].indexOf(n) >= 0) return pair(0xe30a, 0xe327)
        return _glyphHeavy(n)
    }

    function _glyphHeavy(n: int): string {
        if ([182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377].indexOf(n) >= 0) return String.fromCodePoint(0xe3ad)
        if ([200, 386, 389, 392, 395].indexOf(n) >= 0) return String.fromCodePoint(0xe31d)
        if ([299, 302, 305, 308, 356, 359].indexOf(n) >= 0) return String.fromCodePoint(0xe318)
        if ([329, 332, 335, 338, 371].indexOf(n) >= 0) return String.fromCodePoint(0xe31a)
        return String.fromCodePoint(0xe33d)
    }

    Text {
        id: ico
        anchors.centerIn: parent
        text: rootMod.weatherLoaded ? rootMod.weatherIcon
              : (rootMod.weatherUnavailable ? "?" : "·")
        color: rootMod.weatherUnavailable && !rootMod.weatherLoaded
               ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.4)
               : root.ink
        font.family: root.mono
        font.pixelSize: 14
    }

    TooltipMixin { id: tip; root: rootMod.root; owner: rootMod; text: rootMod.tooltipText; popout: "weather" }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: { if (rootMod.tooltipText) tip.show(); }
        onExited: { tip.hide(); }
        onClicked: (e) => {
            tip.hide();
            if (e.button === Qt.RightButton) {
                rootMod.refresh(true);
            } else {
                root.popout.click("weather");
            }
        }
    }
}

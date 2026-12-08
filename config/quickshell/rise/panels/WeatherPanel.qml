pragma ComponentBehavior: Bound

import QtQuick
import "../modules"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: wxPanel
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-weather"

    readonly property int barBottom: 35
    readonly property int gap: 8

    property string temp: ""
    property string feels: ""
    property string desc: ""
    property string location: ""
    property string humidity: ""
    property string wind: ""
    property variant forecastDays: []
    property bool refreshing: false

    readonly property variant codeGlyphs: ({
        "113": 0xe30d, "116": 0xe302, "119": 0xe33d, "122": 0xe33d,
        "143": 0xe313, "248": 0xe313, "260": 0xe313,
        "176": 0xe308, "263": 0xe308, "266": 0xe308, "293": 0xe308, "296": 0xe308, "353": 0xe308,
        "179": 0xe30a, "227": 0xe30a, "230": 0xe30a, "323": 0xe30a, "326": 0xe30a, "368": 0xe30a,
        "182": 0xe3ad, "185": 0xe3ad, "281": 0xe3ad, "284": 0xe3ad, "311": 0xe3ad, "314": 0xe3ad,
        "317": 0xe3ad, "320": 0xe3ad, "350": 0xe3ad, "362": 0xe3ad, "365": 0xe3ad, "374": 0xe3ad, "377": 0xe3ad,
        "200": 0xe31d, "386": 0xe31d, "389": 0xe31d, "392": 0xe31d, "395": 0xe31d,
        "299": 0xe318, "302": 0xe318, "305": 0xe318, "308": 0xe318, "356": 0xe318, "359": 0xe318,
        "329": 0xe31a, "332": 0xe31a, "335": 0xe31a, "338": 0xe31a, "371": 0xe31a
    })

    function refresh() {
        if (wxData.running) return
        refreshing = true
        wxData.running = true
    }

    // data is fetched in °C / km·h; convert on display per root.weatherImperial
    function tConv(c) {
        var n = parseFloat(c); if (isNaN(n)) return c
        return root.weatherImperial ? String(Math.round(n * 9 / 5 + 32)) : String(Math.round(n))
    }
    function wConv(kmh) {
        var n = parseFloat(kmh); if (isNaN(n)) return kmh
        return root.weatherImperial ? (Math.round(n * 0.621371) + " mph") : (kmh + " km/h")
    }
    function glyphForCode(code) {
        var cp = codeGlyphs[String(parseInt(code) || 0)]
        return String.fromCodePoint(cp || 0xe33d)
    }
    function dayLabel(dateStr, index) {
        if (index === 0) return "Today"
        if (index === 1) return "Tomorrow"
        var d = new Date(dateStr + "T00:00:00")
        if (isNaN(d.getTime())) return dateStr
        return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()]
    }
    function dayRange(day) {
        var unit = root.weatherImperial ? "°F" : "°C"
        return tConv(day.min) + "°/" + tConv(day.max) + unit
    }
    function chanceOfRain(day) {
        var hourly = (day && day.hourly) ? day.hourly : []
        var maxRain = 0
        for (var i = 0; i < hourly.length; i++) {
            var rain = parseFloat(hourly[i].chanceofrain)
            if (!isNaN(rain) && rain > maxRain) maxRain = rain
        }
        return maxRain
    }
    function forecastCode(day) {
        var hourly = (day && day.hourly) ? day.hourly : []
        var noon = hourly.length > 4 ? hourly[4] : (hourly.length > 0 ? hourly[0] : null)
        return noon ? (noon.weatherCode || "") : ""
    }
    function firstStr(arr) {
        return (arr && arr[0] && arr[0].value) ? arr[0].value : ""
    }
    function strVal(v) { return v ? String(v) : "" }
    function parseDays(reportDays) {
        var days = [], count = Math.min(reportDays.length, 3)
        for (var i = 0; i < count; i++) {
            var day = reportDays[i]
            days.push({
                date: strVal(day.date), min: strVal(day.mintempC), max: strVal(day.maxtempC),
                code: forecastCode(day), desc: "", rain: chanceOfRain(day)
            })
        }
        return days
    }
    function parseReport(raw) {
        var d = JSON.parse(raw)
        var current = d.current_condition ? d.current_condition[0] : null
        if (!current) return false
        var area = d.nearest_area ? d.nearest_area[0] : null
        wxPanel.temp = strVal(current.temp_C)
        wxPanel.feels = strVal(current.FeelsLikeC)
        wxPanel.desc = firstStr(current.weatherDesc)
        wxPanel.humidity = strVal(current.humidity)
        wxPanel.wind = strVal(current.windspeedKmph)
        wxPanel.location = area ? firstStr(area.areaName) : ""
        wxPanel.forecastDays = parseDays(d.weather || [])
        return true
    }

    property real reveal: root.isPanelOpen("weather") ? 1 : 0
    Behavior on reveal { Anim { kind: "effects" } }
    visible: reveal > 0.001 || (root.popout.last === "weather" && root.popout.shown)
    WlrLayershell.keyboardFocus: root.isPanelOpen("weather") && !root.popout.hoverMode
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        readonly property bool hover: wxPanel.root.popout.hoverMode
        readonly property int gap: wxPanel.root.popout.gap
        x: hover ? popClip.x : 0
        y: hover ? popClip.y - (wxPanel.root.popout.barOnTop ? gap : 0) : 0
        width: hover ? popClip.width : wxPanel.width
        height: hover ? popClip.height + gap : wxPanel.height
    }

    MouseArea { anchors.fill: parent; onClicked: wxPanel.root.closePanel("weather") }

    PopoutClip {
        id: popClip
        root: wxPanel.root
        flag: "weather"
        card: card
        Rectangle {
            id: card
            width: 300
            height: col.implicitHeight + 24
            radius: wxPanel.reveal > 0.001 ? wxPanel.root.pillRadius : 0
            color: "transparent"
            border.color: wxPanel.root.pillBorder
            border.width: 0

            x: popClip.cardX
            y: popClip.cardY
            opacity: wxPanel.reveal
            focus: wxPanel.root.isPanelOpen("weather")

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) { wxPanel.root.closePanel("weather"); event.accepted = true }
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            Column {
                id: col
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Item {
                    width: parent.width; height: 24
                    UiText {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: "Weather"
                        color: wxPanel.root.ink; font.family: wxPanel.root.gothic; font.pixelSize: 20
                        font.letterSpacing: 0.5; font.weight: Font.Medium
                    }
                    UiText {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: "✕"; color: closeMa.containsMouse ? wxPanel.root.seal : wxPanel.root.sumi; font.pixelSize: 12
                        Behavior on color { CAnim { ms: 120 } }
                        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wxPanel.root.closePanel("weather") }
                    }
                }

                GrimRule { root: wxPanel.root; width: parent.width }

                Item {
                    width: parent.width
                    height: Math.max(36, descText.implicitHeight)
                    UiText {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: wxPanel.temp !== "" ? wxPanel.tConv(wxPanel.temp) + "°" + (wxPanel.root.weatherImperial ? "F" : "C") : "—"
                        color: wxPanel.root.seal; font.family: wxPanel.root.mono; font.pixelSize: 26; font.weight: Font.Medium
                    }
                    UiText {
                        id: descText
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: wxPanel.desc
                        color: wxPanel.root.ink; font.family: wxPanel.root.mono; font.pixelSize: 11
                        horizontalAlignment: Text.AlignRight
                        width: parent.width * 0.55; wrapMode: Text.WordWrap
                        maximumLineCount: 2; elide: Text.ElideRight
                    }
                }

                Column {
                    width: parent.width; spacing: 4
                    Repeater {
                        model: [
                            { label: "Location", val: wxPanel.location },
                            { label: "Feels like", val: wxPanel.feels !== "" ? wxPanel.tConv(wxPanel.feels) + "°" + (wxPanel.root.weatherImperial ? "F" : "C") : "" },
                            { label: "Humidity", val: wxPanel.humidity !== "" ? wxPanel.humidity + "%" : "" },
                            { label: "Wind", val: wxPanel.wind !== "" ? wxPanel.wConv(wxPanel.wind) : "" }
                        ]
                        delegate: Row {
                            id: detRow
                            required property variant modelData
                            width: col.width
                            visible: modelData.val !== ""
                            UiText { text: detRow.modelData.label; color: wxPanel.root.sumiHi; font.family: wxPanel.root.mono; font.pixelSize: 11; width: detRow.width * 0.4 }
                            UiText { text: detRow.modelData.val; color: wxPanel.root.ink; font.family: wxPanel.root.mono; font.pixelSize: 11; width: detRow.width * 0.6; elide: Text.ElideRight }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: wxPanel.root.sep }

                Column {
                    width: parent.width; spacing: 5
                    visible: wxPanel.forecastDays.length > 0

                    UiText {
                        text: "3-DAY FORECAST"
                        color: wxPanel.root.sumiHi; font.family: wxPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1
                    }

                    Repeater {
                        model: wxPanel.forecastDays
                        delegate: Item {
                            id: fcRow
                            required property variant modelData
                            required property int index
                            width: col.width; height: 24

                            UiText {
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; width: 66
                                text: wxPanel.dayLabel(fcRow.modelData.date || "", fcRow.index)
                                color: wxPanel.root.ink; font.family: wxPanel.root.mono; font.pixelSize: 11; elide: Text.ElideRight
                            }
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 76; anchors.verticalCenter: parent.verticalCenter
                                text: wxPanel.glyphForCode(fcRow.modelData.code)
                                color: wxPanel.root.seal; font.family: wxPanel.root.mono; font.pixelSize: 14
                            }
                            UiText {
                                anchors.left: parent.left; anchors.leftMargin: 106; anchors.verticalCenter: parent.verticalCenter; width: 76
                                text: wxPanel.dayRange(fcRow.modelData)
                                color: wxPanel.root.ink; font.family: wxPanel.root.mono; font.pixelSize: 11
                            }
                            UiText {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: 76
                                text: fcRow.modelData.rain !== undefined ? Math.round(fcRow.modelData.rain) + "% rain" : ""
                                color: wxPanel.root.sumiHi; font.family: wxPanel.root.mono; font.pixelSize: 10; horizontalAlignment: Text.AlignRight
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: wxPanel.root.sep; visible: wxPanel.forecastDays.length > 0 }

                Row {
                    width: parent.width; height: 28; spacing: 6
                    Rectangle {
                        width: wxPanel.root.evenW((parent.width - parent.spacing) / 2)
                        height: 28; radius: wxPanel.root.tileRadius
                        color: wxPanel.refreshing ? Qt.rgba(wxPanel.root.seal.r, wxPanel.root.seal.g, wxPanel.root.seal.b, 0.45)
                               : wxBtnMa.containsMouse ? wxPanel.root.fillPrimaryHover : wxPanel.root.seal
                        Behavior on color { CAnim { ms: 120 } }
                        UiText {
                            anchors.centerIn: parent
                            text: wxPanel.refreshing ? "Refreshing…" : "Refresh"
                            color: wxPanel.root.paper; font.family: wxPanel.root.mono; font.pixelSize: 11
                        }
                        MouseArea {
                            id: wxBtnMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: !wxPanel.refreshing
                            onClicked: wxPanel.refresh()
                        }
                    }
                    Rectangle {
                        width: wxPanel.root.evenW((parent.width - parent.spacing) / 2)
                        height: 28; radius: wxPanel.root.tileRadius
                        color: unitMa.containsMouse ? wxPanel.root.fillHover : wxPanel.root.fillIdle
                        border.color: unitMa.containsMouse ? wxPanel.root.seal : wxPanel.root.sep
                        border.width: 1
                        Behavior on color { CAnim { ms: 120 } }
                        Behavior on border.color { CAnim { ms: 120 } }
                        UiText {
                            anchors.centerIn: parent
                            text: wxPanel.root.weatherImperial ? "metric" : "imperial"
                            color: unitMa.containsMouse ? wxPanel.root.seal : wxPanel.root.ink
                            font.family: wxPanel.root.mono; font.pixelSize: 11
                            Behavior on color { CAnim { ms: 120 } }
                        }
                        MouseArea {
                            id: unitMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: wxPanel.root.weatherImperial = !wxPanel.root.weatherImperial
                        }
                    }
                }
            }
        }
    }

    Process {
        id: wxData
        command: ["curl", "-fs", "--max-time", "5", "https://wttr.in?format=j1"]
        running: false
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                var txt = String(this.text || "").trim()
                if (txt === "") return
                try { wxPanel.parseReport(txt) } catch (e) { }
            }
        }
        onExited: wxPanel.refreshing = false
    }

    onVisibleChanged: { if (visible && wxPanel.temp === "") wxPanel.refresh() }
}

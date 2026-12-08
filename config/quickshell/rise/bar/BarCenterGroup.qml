pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../modules"

// G8: center bar group — weather · clock · date · status indicators,
// with responsive hysteresis staging on narrow monitors.
Item {
    id: g8
    required property QtObject root
    required property ShellScreen screen
    required property QtObject island
    required property ListModel centerModel

    implicitWidth: Math.round(centerRow.implicitWidth) + 18
    implicitHeight: 28

    property int stage: 0                        // 0 normal · 1 compact · 2 minimal
    readonly property bool showWeather: stage <= 1
    readonly property bool showDate: stage === 0
    readonly property bool showIcons: iconsRow.hasActive

    readonly property real needMinimal: 18 + clock.implicitWidth
        + (showIcons && iconsRow.implicitWidth > 0.5 ? 8 + iconsRow.implicitWidth : 0)
    readonly property real needCompact: needMinimal
        + (weather.implicitWidth > 0.5 ? 8 + weather.implicitWidth : 0)
    readonly property real needNormal: needCompact
        + (dateLabel.implicitWidth > 0.5 ? 8 + dateLabel.implicitWidth : 0)

    function _stepStage(s, avail) {
        if (s === 0 && needNormal + 24 > avail) s = 1
        if (s === 1 && needCompact + 24 > avail) s = 2
        if (s === 2 && needCompact + 48 <= avail) s = 1
        if (s === 1 && needNormal + 48 <= avail) s = 0
        return s
    }

    function updateStage() {
        // compact only while G8 occupies the center slot; as a side widget stay normal
        if (centerModel.count < 1 || centerModel.get(0).gid !== "G8") {
            if (stage !== 0) stage = 0
            return
        }
        var next = _stepStage(stage, island.centerAvail)
        if (next !== stage) stage = next
    }

    Binding { target: g8.island; property: "g8FloorWidth"; value: g8.needMinimal }
    Timer { id: restageTimer; interval: 80; repeat: false; onTriggered: g8.updateStage() }
    onNeedNormalChanged: restageTimer.restart()
    onNeedCompactChanged: restageTimer.restart()
    Connections { target: g8.island; function onCenterAvailChanged() { restageTimer.restart() } }
    Component.onCompleted: restageTimer.restart()

    Rectangle {
        anchors.centerIn: parent
        width: parent.implicitWidth; height: g8.root.pillH; radius: g8.root.pillRadius
        color: g8.root.widgetFillColor("G8")
        border.color: g8.root.widgetBorderColor("G8")
        border.width: g8.root.widgetBorderWidth("G8")
        PillShadow { theme: g8.root }
    }

    Row {
        id: centerRow
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round((parent.width - width) / 2)
        spacing: 8

        Item {
            visible: width > 0.5
            width: g8.showWeather ? weather.implicitWidth : 0
            height: 28; clip: true
            opacity: g8.showWeather ? 1 : 0
            Behavior on width { Anim { kind: "size"; ms: 250 } }
            Behavior on opacity { Anim { kind: "effects"; ms: 140 } }
            WeatherWidget { id: weather; anchors.fill: parent; root: g8.root }
        }

        ClockWidget { id: clock; root: g8.root }

        Item {
            visible: width > 0.5
            width: g8.showDate ? dateLabel.implicitWidth : 0
            height: 28; clip: true
            opacity: g8.showDate ? 1 : 0
            Behavior on width { Anim { kind: "size"; ms: 250 } }
            Behavior on opacity { Anim { kind: "effects"; ms: 140 } }
            UiText {
                id: dateLabel
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    void(clock.now)
                    var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                    var d = new Date()
                    return days[d.getDay()] + " " + d.getDate()
                }
                color: Qt.rgba(g8.root.ink.r, g8.root.ink.g, g8.root.ink.b, 0.5)
                font.family: g8.root.mono; font.pixelSize: 10; font.letterSpacing: 0.5
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onEntered: {
                    g8.root.calendarTick++
                    g8.root.popout.hoverOpen("calendar", parent)
                }
                onExited: g8.root.popout.hoverLeave()
                onClicked: {
                    g8.root.activatePopupScreen(g8.screen)
                    g8.root.calendarTick++
                    g8.root.popout.click("calendar")
                }
            }
        }

        Item {
            visible: g8.showIcons || width > 0.5
            width: g8.showIcons ? iconsRow.implicitWidth : 0
            height: 28; clip: true
            opacity: g8.showIcons ? 1 : 0
            Behavior on width { Anim { kind: "size"; ms: 250 } }
            Behavior on opacity { Anim { kind: "effects"; ms: 140 } }
            Row {
                id: iconsRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                readonly property bool hasActive: idleInd.awake
                    || privacyInd.active
                    || capsInd.on
                    || dndInd.silenced
                    || screenRecInd.recording
                    || voxInd.state === "recording"
                    || voxInd.state === "transcribing"
                    || dotsUpdateInd.updateAvailable
                    || dotsUpstreamInd.landed > 0
                    || sudoInd.on
                    || remoteInd.on
                PrivacyWidget             { id: privacyInd;      root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                CapsLockWidget            { id: capsInd;         root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                SudoCachedWidget          { id: sudoInd;         root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                RemoteSessionWidget       { id: remoteInd;       root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                IdleWidget                { id: idleInd;         root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                NotificationSilenceWidget { id: dndInd;          root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                ScreenRecordWidget        { id: screenRecInd;    root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                VoxtypeWidget             { id: voxInd;          root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                UpdateWidget              { id: dotsUpdateInd;   root: g8.root; anchors.verticalCenter: parent.verticalCenter }
                UpstreamWidget            { id: dotsUpstreamInd; root: g8.root; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}

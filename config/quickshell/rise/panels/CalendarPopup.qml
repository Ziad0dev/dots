pragma ComponentBehavior: Bound

import QtQuick
import "../modules"
import "calendar"
import Quickshell
import Quickshell.Wayland
import qs.ext.services as Ext

PanelWindow {
    id: calPopup
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-calendar"

    readonly property int barBottom: 35
    readonly property int gap: 8

    // ── day notes (ext CalendarNotes, from dhrruvsharma/shell) ──
    // The selected day can be in any month: selOffset is its month's offset.
    property int selOffset: 0
    Timer { id: noteFocus; interval: 120; onTriggered: notesSection.focusInput() }
    function dayKey(offset, day) {
        const now = new Date()
        return Ext.CalendarNotes.dateKey(new Date(now.getFullYear(), now.getMonth() + offset, day))
    }
    readonly property string selKey: root.selectedDay > 0 ? dayKey(selOffset, root.selectedDay) : ""
    readonly property variant selNotes: {
        void Ext.CalendarNotes.notesByDate
        return selKey ? Ext.CalendarNotes.notesFor(selKey) : []
    }
    readonly property string selLabel: {
        if (!selKey) return ""
        const p = selKey.split("-")
        const d = new Date(+p[0], +p[1] - 1, +p[2])
        return d.toLocaleDateString(Qt.locale(), "dddd d MMMM")
    }
    readonly property variant calendarCells: {
        void root.calendarTick
        const now = new Date()
        const target = new Date(now.getFullYear(), now.getMonth() + root.calendarMonthOffset, 1)
        const yr = target.getFullYear(), mo = target.getMonth()
        const lead = (target.getDay() + 6) % 7
        const daysInMonth = new Date(yr, mo + 1, 0).getDate()
        const isCurMonth = yr === now.getFullYear() && mo === now.getMonth()
        const todayDate = now.getDate()
        const out = []
        for (let i = 0; i < lead; i++) out.push({ day: 0, today: false })
        for (let d = 1; d <= daysInMonth; d++) out.push({ day: d, today: isCurMonth && d === todayDate })
        return out
    }
    Connections {
        target: calPopup.root
        function onActivePanelChanged() {
            if (!calPopup.root.isPanelOpen("calendar")) return
            calPopup.selOffset = 0
            notesSection.clearInput()
            // the bar popout opens it without picking a day: today
            if (calPopup.root.selectedDay <= 0) calPopup.root.selectedDay = (new Date()).getDate()
            if (!calPopup.root.popout.hoverMode) noteFocus.restart()
        }
    }

    property real reveal: root.isPanelOpen("calendar") ? 1 : 0
    Behavior on reveal {
        Anim { kind: "effects" }
    }
    visible: reveal > 0.001
        || (root.popout.last === "calendar" && root.popout.shown)
    WlrLayershell.keyboardFocus: root.isPanelOpen("calendar") && !root.popout.hoverMode
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        readonly property bool hover: calPopup.root.popout.hoverMode
        readonly property int gap: calPopup.root.popout.gap
        x: hover ? popClip.x : 0
        y: hover ? popClip.y - (calPopup.root.popout.barOnTop ? gap : 0) : 0
        width: hover ? popClip.width : calPopup.width
        height: hover ? popClip.height + gap : calPopup.height
    }

    MouseArea {
        anchors.fill: parent
        onClicked: calPopup.root.closePanel("calendar")
    }

    PopoutClip {
        id: popClip
        root: calPopup.root
        flag: "calendar"
        card: card
        Rectangle {
            id: card
            width: 280
            height: col.implicitHeight + 24
            radius: calPopup.reveal > 0.001 ? calPopup.root.pillRadius : 0
            color: "transparent"
            border.color: calPopup.root.pillBorder
            border.width: 0

            x: popClip.cardX
            y: popClip.cardY
            opacity: calPopup.reveal
            focus: calPopup.root.isPanelOpen("calendar")

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) {
                    calPopup.root.closePanel("calendar")
                    event.accepted = true
                }
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            Column {
                id: col
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ── header: month name + navigation chevrons ──
                Item {
                    width: parent.width
                    height: 24

                    Rectangle {
                        id: prevBtn
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24; radius: calPopup.root.tileRadius
                        color: "transparent"
                        UiText {
                            anchors.centerIn: parent
                            text: "‹"
                            color: prevMa.containsMouse ? calPopup.root.seal : calPopup.root.sumi
                            font.family: calPopup.root.mono; font.pixelSize: 16
                        }
                        MouseArea {
                            id: prevMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calPopup.root.calendarMonthOffset--
                        }
                    }

                    // month + year — click to jump back to today
                    UiText {
                        anchors.centerIn: parent
                        text: calPopup.root.calendarMonthName + "  " + calPopup.root.calendarYear
                        color: monthMa.containsMouse && calPopup.root.calendarMonthOffset !== 0 ? calPopup.root.seal : calPopup.root.ink
                        font.family: calPopup.root.mono
                        font.pixelSize: 12
                        font.letterSpacing: 2
                        font.weight: Font.Medium
                        MouseArea {
                            id: monthMa
                            anchors.fill: parent; anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: calPopup.root.calendarMonthOffset !== 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: calPopup.root.calendarMonthOffset = 0
                        }
                    }

                    Rectangle {
                        id: nextBtn
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24; radius: calPopup.root.tileRadius
                        color: "transparent"
                        UiText {
                            anchors.centerIn: parent
                            text: "›"
                            color: nextMa.containsMouse ? calPopup.root.seal : calPopup.root.sumi
                            font.family: calPopup.root.mono; font.pixelSize: 16
                        }
                        MouseArea {
                            id: nextMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calPopup.root.calendarMonthOffset++
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: calPopup.root.sep }

                // ── weekday headers ──
                Row {
                    id: dowRow
                    width: parent.width
                    Repeater {
                        model: ["MO","TU","WE","TH","FR","SA","SU"]
                        delegate: Item {
                            id: dowItem
                            required property string modelData
                            required property int index
                            width: dowRow.width / 7
                            height: 20
                            UiText {
                                anchors.centerIn: parent
                                text: dowItem.modelData
                                color: dowItem.index >= 5 ? calPopup.root.seal : calPopup.root.inkDeep
                                opacity: dowItem.index >= 5 ? 0.85 : 0.7
                                font.family: calPopup.root.mono
                                font.pixelSize: 10
                                font.letterSpacing: 2
                            }
                        }
                    }
                }

                // ── day grid ──
                Grid {
                    id: dayGrid
                    columns: 7
                    rowSpacing: 2
                    columnSpacing: 0
                    width: parent.width
                    Repeater {
                        model: calPopup.calendarCells
                        delegate: Item {
                            id: dayCell
                            required property variant modelData
                            required property int index
                            width: dayGrid.width / 7
                            height: 28

                            readonly property int dayOfWeek: index % 7
                            readonly property bool isCurrentMonth: modelData.day !== 0
                            readonly property bool isToday: modelData.today
                            readonly property bool isSelected: isCurrentMonth && calPopup.root.selectedDay === modelData.day && calPopup.root.calendarMonthOffset === calPopup.selOffset
                            readonly property int noteCount: {
                                void Ext.CalendarNotes.notesByDate
                                return isCurrentMonth ? Ext.CalendarNotes.countFor(calPopup.dayKey(calPopup.root.calendarMonthOffset, modelData.day)) : 0
                            }
                            readonly property color textColor: {
                                if (isToday) return calPopup.root.seal.hsvValue < 0.5 ? calPopup.root.ink : calPopup.root.paper
                                if (!isCurrentMonth) return calPopup.root.inkDeep
                                return dayOfWeek >= 5 ? calPopup.root.seal : calPopup.root.ink
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 24; height: 24; radius: 12
                                color: calPopup.root.seal
                                visible: dayCell.isToday
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 24; height: 24; radius: 12
                                border.color: calPopup.root.seal; border.width: 1
                                color: "transparent"
                                visible: dayCell.isSelected && !dayCell.isToday
                            }

                            UiText {
                                anchors.centerIn: parent
                                text: dayCell.modelData.day === 0 ? "" : String(dayCell.modelData.day)
                                color: dayCell.textColor
                                opacity: dayCell.isCurrentMonth ? 1.0 : 0.35
                                font.family: calPopup.root.mono
                                font.pixelSize: 12
                                font.weight: dayCell.isToday ? Font.Medium : Font.Light
                            }

                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: -1
                                width: 4; height: 4; radius: 2
                                color: dayCell.isToday ? calPopup.root.ink : calPopup.root.seal
                                visible: dayCell.noteCount > 0
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: dayCell.isCurrentMonth
                                enabled: dayCell.isCurrentMonth
                                cursorShape: dayCell.isCurrentMonth ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    calPopup.selOffset = calPopup.root.calendarMonthOffset
                                    calPopup.root.selectedDay = dayCell.modelData.day
                                }
                            }
                        }
                    }
                }

                CalendarNotesSection {
                    id: notesSection
                    width: parent.width
                    root: calPopup.root
                    selKey: calPopup.selKey
                    selLabel: calPopup.selLabel
                    selNotes: calPopup.selNotes
                    onCloseRequested: calPopup.root.closePanel("calendar")
                }
            }
        }
    }
}

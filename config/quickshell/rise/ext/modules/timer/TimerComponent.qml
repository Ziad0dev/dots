pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/modules/timer/TimerComponent.qml), GPL-3.0-or-later.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.ext.colors
import qs.ext.components
import qs.ext.services as Services

Item {
    id: root

    implicitWidth:  740
    implicitHeight: 310
    focus: true
    property int  totalSeconds:     0
    property int  remainingSeconds: 0
    property bool running:          false
    property bool finished:         false
    property real progress:         totalSeconds > 0
        ? (1 - remainingSeconds / totalSeconds)
        : 0

    function pad(n) { return n < 10 ? "0" + n : "" + n }

    function displayTime(secs) {
        var h = Math.floor(secs / 3600)
        var m = Math.floor((secs % 3600) / 60)
        var s = secs % 60
        return pad(h) + ":" + pad(m) + ":" + pad(s)
    }

    function startTimer() {
        var h = parseInt(hoursField.text)   || 0
        var m = parseInt(minutesField.text) || 0
        var s = parseInt(secondsField.text) || 0
        var total = h * 3600 + m * 60 + s
        if (total <= 0) return
        totalSeconds     = total
        remainingSeconds = total
        finished         = false
        running          = true
    }

    function resetTimer() {
        running          = false
        finished         = false
        remainingSeconds = 0
        totalSeconds     = 0
        hoursField.text   = ""
        minutesField.text = ""
        secondsField.text = ""
    }

    function sendNotification() {
        var msg = notifField.text.trim() !== "" ? notifField.text : "Timer finished!"
        Quickshell.execDetached(["notify-send", "-a", "Quickshell Timer", "\u23f0 Timer Done", msg])
    }

    Timer {
        interval: 1000
        repeat:   true
        running:  root.running
        onTriggered: {
            if (root.remainingSeconds > 0) {
                root.remainingSeconds--
            } else {
                root.running  = false
                root.finished = true
                root.sendNotification()
            }
        }
    }

    // Background glow effect when finished
    Rectangle {
        anchors.fill: parent
        radius: 24
        color: "transparent"
        border.width: 0

        Rectangle {
            anchors.fill: parent
            radius: 24
            color: root.finished ? Colors.withAlpha(Colors.tertiary, 0.05) : "transparent"

            Behavior on color { ColorAnimation { duration: 300 } }
        }
    }

    RowLayout {
        anchors.fill:    parent
        anchors.margins: 20
        spacing:         32

        TimerDial {
            Layout.preferredWidth:  200
            Layout.preferredHeight: 200
            Layout.alignment:       Qt.AlignVCenter
            progress:               root.progress
            running:                root.running
            finished:               root.finished
            remainingSeconds:       root.remainingSeconds
            displayText:            root.displayTime(root.remainingSeconds)
        }

        ColumnLayout {
            Layout.fillWidth:  true
            Layout.alignment:  Qt.AlignVCenter
            spacing:           20

            // Timer label with subtle divider
            RowLayout {
                Layout.fillWidth: true

                StyledText {
                    text:               "TIMER"
                    font.pixelSize:     11
                    font.letterSpacing: 6
                    font.weight:        Font.Medium
                    color:              Colors.primary
                }

                Divider {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                }
            }

            // Time input fields
            RowLayout {
                spacing: 8
                enabled: !root.running && !root.finished

                TimerDigitField {
                    id: hoursField
                    label: "HH"
                    maxValue: 99
                    onFilled: minutesField.focusInput()
                }

                StyledText {
                    text:             ":"
                    font.pixelSize:   28
                    font.weight:      Font.Thin
                    color:            Colors.outline
                    Layout.alignment: Qt.AlignVCenter
                    bottomPadding:    14
                }

                TimerDigitField {
                    id: minutesField
                    label: "MM"
                    maxValue: 59
                    onFilled: secondsField.focusInput()
                }

                StyledText {
                    text:             ":"
                    font.pixelSize:   28
                    font.weight:      Font.Thin
                    color:            Colors.outline
                    Layout.alignment: Qt.AlignVCenter
                    bottomPadding:    14
                }

                TimerDigitField {
                    id: secondsField
                    label: "SS"
                    maxValue: 59
                }
            }

            // Notification message section
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true

                    StyledText {
                        text:               "NOTIFICATION"
                        font.pixelSize:     9
                        font.letterSpacing: 2
                        color:              Colors.outline
                    }

                    Divider {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        opacity: 0.5
                    }
                }

                TextField {
                    id:               notifField
                    Layout.fillWidth: true
                    height:           42
                    placeholderText:  "Timer finished!"
                    font.pixelSize:   13
                    color:            Colors.on_surface
                    placeholderTextColor: Colors.outline
                    leftPadding:      14
                    selectByMouse:    true

                    background: Rectangle {
                        radius:       10
                        color:        notifField.activeFocus
                            ? Colors.surface_container_high
                            : Colors.surface_container_low
                        border.color: notifField.activeFocus
                            ? Colors.secondary
                            : Colors.outline_variant
                        border.width: notifField.activeFocus ? 2 : 1

                        Behavior on border.color { ColorAnimation { duration: 100 } }
                        Behavior on color { ColorAnimation { duration: 100 } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed:    (event) => { notifField.forceActiveFocus(); event.accepted = false }
                        cursorShape: Qt.IBeamCursor
                    }
                }
            }

            // Action buttons
            RowLayout {
                Layout.fillWidth: true
                spacing:          12

                ClickableRect {
                    id: primaryBtnRect
                    Layout.fillWidth: true
                    height:  44
                    radius:  12

                    color: primaryBtnRect.hovered || root.running || root.remainingSeconds > 0
                        ? Colors.primary
                        : Colors.primary_container

                    Behavior on color { ColorAnimation { duration: 150 } }

                    StyledText {
                        anchors.centerIn:   parent
                        text: {
                            if (root.finished)             return "FINISHED"
                            if (root.running)              return "PAUSE"
                            if (root.remainingSeconds > 0) return "RESUME"
                            return "START"
                        }
                        font.pixelSize:     13
                        font.weight:        Font.Medium
                        font.letterSpacing: 1.5
                        color: root.running || root.remainingSeconds > 0
                            ? Colors.on_primary
                            : Colors.on_primary_container
                    }

                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.finished) return
                        if (!root.running && root.remainingSeconds === 0) {
                            root.startTimer()
                        } else if (root.running) {
                            root.running = false
                        } else {
                            root.running = true
                        }
                    }
                }

                ClickableRect {
                    id: resetBtnRect
                    width:        90
                    height:       44
                    radius:       12
                    color:        resetBtnRect.hovered
                        ? Colors.surface_container_highest
                        : Colors.surface_container_high
                    border.color: resetBtnRect.hovered
                        ? Colors.outline
                        : Colors.outline_variant
                    border.width: 1

                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    StyledText {
                        anchors.centerIn:   parent
                        text:               "RESET"
                        font.pixelSize:     12
                        font.weight:        Font.Medium
                        font.letterSpacing: 1
                        color:              Colors.on_surface_variant
                    }

                    cursorShape: Qt.PointingHandCursor
                    onClicked:   root.resetTimer()
                }
            }
        }
    }
}

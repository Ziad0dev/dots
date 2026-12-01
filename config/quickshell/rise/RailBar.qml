import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import "modules"

// The rail bar style (Theme.barStyle "rail", after Ryoku's Sumi): a
// monochrome strip down the left edge, ink on paper with no accent colour.
// Top to bottom: launcher, workspaces, (space), tray, sound, the clock
// stacked as hours over minutes, session menu.
PanelWindow {
    id: rail
    required property var root

    color: "transparent"
    anchors { top: true; bottom: true; left: true }
    implicitWidth: 46
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 46
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "dots-rail"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    SystemClock { id: clock; precision: SystemClock.Minutes }
    AudioData { id: audio }

    readonly property color ink: root.ink
    readonly property color faint: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.38)

    function popup(flag) {
        var was = root[flag]
        root.activatePopupScreen(rail.screen)
        root[flag] = !was
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, root.glassMode ? 0.72 : 0.96)
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: rail.faint }
    }

    component RailIcon: IconText {
        property string flag: ""
        signal activated()
        anchors.horizontalCenter: parent.horizontalCenter
        color: ima.containsMouse ? rail.ink : rail.faint
        font.pixelSize: 19
        MouseArea {
            id: ima
            anchors.fill: parent; anchors.margins: -6
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: parent.flag ? rail.popup(parent.flag) : parent.activated()
        }
    }

    Column {
        anchors.top: parent.top
        anchors.topMargin: 12
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 14

        RailIcon { text: "apps"; flag: "appLauncherVisible" }
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 16; height: 1; color: rail.faint }

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6
            Repeater {
                model: Hyprland.workspaces
                delegate: Item {
                    required property var modelData
                    readonly property bool active: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === modelData.id
                    visible: modelData.id > 0
                    width: 26; height: visible ? 26 : 0
                    Rectangle {
                        anchors.fill: parent
                        radius: 4
                        color: parent.active ? rail.ink : "transparent"
                    }
                    Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: parent.modelData.name
                        color: parent.active ? rail.root.paper : (parent.modelData.toplevels && parent.modelData.toplevels.values.length > 0 ? rail.ink : rail.faint)
                        font.family: rail.root.mono
                        font.pixelSize: 12
                        font.bold: parent.active
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: rail.root.gotoWorkspace(parent.modelData.id)
                    }
                }
            }
        }
    }

    Column {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 14

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            Repeater {
                model: SystemTray.items
                delegate: Image {
                    required property var modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 16; height: 16
                    sourceSize.width: 32; sourceSize.height: 32
                    source: modelData.icon
                    opacity: tma.containsMouse ? 1 : 0.7
                    MouseArea {
                        id: tma
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (m) => {
                            var it = parent.modelData
                            if (m.button === Qt.RightButton || it.onlyMenu) {
                                if (it.hasMenu) {
                                    var p = parent.mapToItem(null, parent.width + 8, 0)
                                    it.display(rail, p.x, p.y)
                                }
                            } else {
                                it.activate()
                            }
                        }
                    }
                }
            }
        }

        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 16; height: 1; color: rail.faint }

        // sound: scroll to change, click to mute
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 40
            height: volCol.implicitHeight
            Column {
                id: volCol
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2
                IconText { anchors.horizontalCenter: parent.horizontalCenter; text: audio.muted ? "volume_off" : "volume_up"; color: rail.ink; font.pixelSize: 17 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; textFormat: Text.PlainText; text: audio.volume; color: rail.faint; font.family: rail.root.mono; font.pixelSize: 10 }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (audio.sink && audio.sink.audio) audio.sink.audio.muted = !audio.sink.audio.muted
                onWheel: (w) => {
                    if (!audio.sink || !audio.sink.audio) return
                    audio.sink.audio.volume = Math.max(0, Math.min(1, audio.sink.audio.volume + (w.angleDelta.y > 0 ? 0.05 : -0.05)))
                }
            }
        }

        // the clock, hours over minutes; opens the dashboard
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 40
            height: clkCol.implicitHeight
            Column {
                id: clkCol
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: -2
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: Qt.formatTime(clock.date, rail.root.clock12h ? "h" : "HH")
                    color: rail.ink; font.family: rail.root.mono; font.pixelSize: 16; font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: Qt.formatTime(clock.date, "mm")
                    color: rail.faint; font.family: rail.root.mono; font.pixelSize: 16
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: rail.popup("dashboardVisible")
            }
        }

        RailIcon { text: "power_settings_new"; flag: "sessionVisible" }
    }
}

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import "modules"

// The island bar style (Theme.barStyle "island", after Ryoku's Kairos): one
// pill at the top centre. At rest it carries the workspaces, the clock and,
// while something plays, its cover. Hovered, it opens into the date, sound,
// the tray and buttons for the launcher, dashboard and session menu. Clicking
// the clock opens the dashboard, as on the Rise bar.
PanelWindow {
    id: island
    required property var root

    color: "transparent"
    anchors { top: true; left: true; right: true }
    // room for the opened island; only the resting pill's strip is reserved
    implicitHeight: 150
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 46
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "dots-island"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: pill }

    readonly property bool open: hover.hovered
    SystemClock { id: clock; precision: SystemClock.Seconds }
    MprisSelect { id: sel }
    AudioData { id: audio }

    function popup(flag) {
        var was = root[flag]
        root.activatePopupScreen(island.screen)
        root[flag] = !was
    }

    readonly property color fill: Qt.rgba(root.paper.r, root.paper.g, root.paper.b, root.glassMode ? 0.7 : 0.94)

    Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        y: 6
        width: (island.open ? Math.max(openCol.implicitWidth, restRow.implicitWidth) : restRow.implicitWidth) + 28
        height: island.open ? restRow.height + openCol.implicitHeight + 26 : 36
        radius: island.open ? 22 : 18
        color: island.fill
        border.width: 1
        border.color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.35)
        clip: true
        Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Behavior on radius { NumberAnimation { duration: 260 } }
        PillShadow { theme: island.root; visible: island.root.styleShadow }

        HoverHandler { id: hover }

        // ── resting: workspaces · clock · cover ──
        Row {
            id: restRow
            anchors.horizontalCenter: parent.horizontalCenter
            y: 6
            height: 24
            spacing: 12

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Repeater {
                    model: Hyprland.workspaces
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === modelData.id
                        visible: modelData.id > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: active ? 18 : 7; height: 7; radius: 3.5
                        color: active ? island.root.seal : Qt.rgba(island.root.ink.r, island.root.ink.g, island.root.ink.b, 0.35)
                        Behavior on width { NumberAnimation { duration: 180 } }
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: island.root.gotoWorkspace(parent.modelData.id)
                        }
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: island.root.clock12h ? Qt.formatTime(clock.date, "h:mm AP") : Qt.formatTime(clock.date, "HH:mm")
                color: island.root.ink
                font.family: island.root.mono
                font.pixelSize: 15
                font.bold: true
                MouseArea {
                    anchors.fill: parent; anchors.margins: -4
                    cursorShape: Qt.PointingHandCursor
                    onClicked: island.popup("dashboardVisible")
                }
            }

            Rectangle {
                visible: sel.playing && !!sel.player && !!sel.player.trackArtUrl
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 11
                clip: true
                color: island.root.fillIdle
                Image {
                    anchors.fill: parent
                    source: sel.player && sel.player.trackArtUrl ? sel.player.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 44; sourceSize.height: 44
                    asynchronous: true
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (sel.player && sel.player.canTogglePlaying) sel.player.togglePlaying()
                }
            }
        }

        // ── opened: date · track · sound · tray · buttons ──
        Column {
            id: openCol
            anchors.horizontalCenter: parent.horizontalCenter
            y: restRow.y + restRow.height + 10
            spacing: 10
            opacity: island.open ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 180 } }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: Qt.formatDate(clock.date, "dddd d MMMM")
                color: island.root.sumi
                font.family: island.root.mono
                font.pixelSize: 12
            }
            Text {
                visible: !!sel.player
                width: Math.min(implicitWidth, 320)
                anchors.horizontalCenter: parent.horizontalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: sel.player ? ((sel.player.trackTitle || "") + (sel.player.trackArtist ? "  ·  " + sel.player.trackArtist : "")) : ""
                color: island.root.ink
                font.family: island.root.mono
                font.pixelSize: 12
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 14

                // sound: scroll to change, click to mute
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: volRow.implicitWidth
                    height: volRow.implicitHeight
                    Row {
                        id: volRow
                        spacing: 4
                        IconText { text: audio.muted ? "volume_off" : "volume_up"; color: island.root.seal; font.pixelSize: 16 }
                        Text { textFormat: Text.PlainText; text: audio.volume + "%"; color: island.root.ink; font.family: island.root.mono; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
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

                Repeater {
                    model: SystemTray.items
                    delegate: Image {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: 16; height: 16
                        sourceSize.width: 32; sourceSize.height: 32
                        source: modelData.icon
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (m) => {
                                var it = parent.modelData
                                if (m.button === Qt.RightButton || it.onlyMenu) {
                                    if (it.hasMenu) {
                                        var p = parent.mapToItem(null, 0, parent.height + 6)
                                        it.display(island, p.x, p.y)
                                    }
                                } else {
                                    it.activate()
                                }
                            }
                        }
                    }
                }

                Repeater {
                    model: [
                        { g: "apps", f: "appLauncherVisible" },
                        { g: "space_dashboard", f: "dashboardVisible" },
                        { g: "notifications", f: "notifVisible" },
                        { g: "power_settings_new", f: "sessionVisible" }
                    ]
                    delegate: IconText {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.g
                        color: bma.containsMouse ? island.root.seal : island.root.ink
                        font.pixelSize: 18
                        MouseArea {
                            id: bma
                            anchors.fill: parent; anchors.margins: -4
                            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: island.popup(parent.modelData.f)
                        }
                    }
                }
            }
        }
    }
}

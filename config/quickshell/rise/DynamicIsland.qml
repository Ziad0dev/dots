pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "modules"
import "island"

// Dynamic Island melted into Rise's frame band via FrameCard: active when
// auto-hide (`styleAutoHide`) and `styleDynamicIsland` are on. At rest it tucks
// flush into the frame edge; hover springs it open into a command capsule.
PanelWindow {
    id: dyn
    required property Theme root

    readonly property bool onBottom: dyn.root.barPosition === "bottom"
    readonly property HyprlandMonitor mon: dyn.screen ? Hyprland.monitorFor(dyn.screen) : null
    readonly property bool fullscreen: dyn.mon !== null && dyn.mon.activeWorkspace !== null && dyn.mon.activeWorkspace.hasFullscreen
    readonly property bool shown: dyn.root.styleDynamicIsland && dyn.root.styleAutoHide
        && !dyn.fullscreen && !dyn.root.anyPopupVisible && dyn.root.barStyle !== "island"

    property real reveal: dyn.shown ? 1 : 0
    Behavior on reveal { Anim { kind: "effects" } }

    visible: dyn.reveal > 0.001
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "dots-dynamic-island"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: hoverZone }

    property bool expanded: false
    readonly property bool recording: dyn.root.screenRecording
    readonly property bool dictating: dyn.root.voxState === "recording" || dyn.root.voxState === "transcribing"
    readonly property string mode: dyn.recording ? "record"
        : dyn.dictating ? "dictate"
        : (sel.playing && sel.player !== null ? "media" : "idle")

    Timer {
        id: collapseTimer
        interval: 220
        onTriggered: dyn.expanded = false
    }

    SystemClock { id: clock; precision: SystemClock.Seconds }
    MprisSelect { id: sel }
    AudioData { id: audio }

    function togglePanelTag(tag: string): void {
        dyn.root.activatePopupScreen(dyn.screen)
        dyn.root.togglePanel(tag, "")
    }

    FrameCard {
        root: dyn.root
        card: pill
        reveal: dyn.reveal
        edge: "bar"
        screenName: dyn.screen ? dyn.screen.name : ""
    }

    // Covers both `pill` and the frame-thickness gap so hovering the edge never
    // drops hover when `pill.y` shifts on expand.
    Item {
        id: hoverZone
        x: pill.x
        width: pill.width
        y: dyn.onBottom ? pill.y : 0
        height: dyn.onBottom ? Math.max(0, parent.height - pill.y) : (pill.y + pill.height)

        HoverHandler {
            onHoveredChanged: {
                if (hovered) {
                    collapseTimer.stop()
                    dyn.expanded = true
                } else {
                    collapseTimer.restart()
                }
            }
        }
    }

    Rectangle {
        id: pill
        x: Math.round((parent.width - width) / 2)
        y: dyn.onBottom
            ? parent.height - height - (dyn.root.frameOn ? (dyn.expanded ? dyn.root.frameThickness : 0) : 8)
            : (dyn.root.frameOn ? (dyn.expanded ? dyn.root.frameThickness : 0) : 8)
        width: Math.max(148, (dyn.expanded ? Math.max(expandedBody.implicitWidth, restRow.implicitWidth) : restRow.implicitWidth) + 28)
        height: dyn.expanded ? (restRow.height + expandedBody.implicitHeight + 24) : 24
        radius: dyn.root.frameOn
            ? (dyn.expanded ? dyn.root.panelRadius : 11)
            : (dyn.expanded ? 20 : 12)

        Behavior on width { Anim { kind: "size" } }
        Behavior on height { Anim { kind: "size" } }
        Behavior on y { Anim { kind: "size" } }
        Behavior on radius { Anim { kind: "size" } }

        opacity: dyn.reveal
        color: dyn.root.frameCardBg
        border.width: dyn.root.frameCardBorderW
        border.color: dyn.recording ? dyn.root.warn : dyn.root.pillBorder
        PillShadow { theme: dyn.root; visible: dyn.root.styleShadow && !dyn.root.frameOn }
        clip: true

        Row {
            id: restRow
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2
            height: 20
            spacing: 10

            Rectangle {
                visible: dyn.mode === "record" || dyn.mode === "dictate"
                anchors.verticalCenter: parent.verticalCenter
                width: 8
                height: 8
                radius: 4
                color: dyn.mode === "record" ? dyn.root.warn : dyn.root.seal
            }

            Text {
                visible: dyn.mode === "record" || dyn.mode === "dictate"
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: dyn.mode === "record" ? "REC" : "VOICE"
                color: dyn.mode === "record" ? dyn.root.warn : dyn.root.seal
                font.family: dyn.root.mono
                font.pixelSize: 11
                font.bold: true
            }

            Row {
                visible: dyn.mode === "idle" || dyn.expanded
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: Hyprland.workspaces
                    delegate: Rectangle {
                        id: wsPill
                        required property HyprlandWorkspace modelData
                        readonly property bool focused: Hyprland.focusedWorkspace !== null && Hyprland.focusedWorkspace.id === wsPill.modelData.id
                        visible: wsPill.modelData.id > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: focused ? 16 : 6
                        height: 6
                        radius: 3
                        color: focused ? dyn.root.seal : Qt.rgba(dyn.root.ink.r, dyn.root.ink.g, dyn.root.ink.b, 0.35)
                        Behavior on width { NumberAnimation { duration: 180 } }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dyn.root.gotoWorkspace(wsPill.modelData.id)
                        }
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: dyn.root.clock12h ? Qt.formatTime(clock.date, "h:mm AP") : Qt.formatTime(clock.date, "HH:mm")
                color: dyn.root.ink
                font.family: dyn.root.mono
                font.pixelSize: 12
                font.bold: true
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -4
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dyn.togglePanelTag("dashboard")
                }
            }

            Rectangle {
                visible: sel.playing && sel.player !== null && String(sel.player.trackArtUrl || "") !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                radius: 9
                clip: true
                color: dyn.root.fillIdle
                Image {
                    anchors.fill: parent
                    source: sel.player && sel.player.trackArtUrl ? sel.player.trackArtUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 36
                    sourceSize.height: 36
                }
            }
        }

        IslandExpanded {
            id: expandedBody
            anchors.horizontalCenter: parent.horizontalCenter
            y: restRow.y + restRow.height + 10
            root: dyn.root
            hostWindow: dyn
            sel: sel
            audio: audio
            now: clock.date
            revealed: dyn.expanded
            onPanelRequested: function(tag) { dyn.togglePanelTag(tag) }
        }
    }
}

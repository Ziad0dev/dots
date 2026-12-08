pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell.Services.Mpris
import "../../modules"

// Media tab: the cover in a cookie shape ringed by a live visualiser, the track
// with a wavy seek bar and full controls, and synced lyrics. Behind it all, the
// album art itself, blurred into the dark under a blood wash; a pentagram when
// there is no cover.
Item {
    id: mt
    required property QtObject dash
    readonly property QtObject root: dash.root
    readonly property QtObject player: dash.player
    readonly property bool playing: dash.playing
    property bool shown: true
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    implicitWidth: 1000
    implicitHeight: 320

    // one clock for everything that moves here, at 30 steps a second: the open
    // dashboard is a fullscreen layer, so this caps how often it redraws
    property real phase: 0
    Timer {
        id: tick
        interval: 33; repeat: true
        running: mt.playing && mt.visible
        onTriggered: mt.phase = (mt.phase - 0.12) % (2 * Math.PI)
    }

    readonly property string artUrl: player ? (player.trackArtUrl || "") : ""

    MediaBackdrop {
        anchors.fill: parent
        dash: mt.dash
        root: mt.root
        artUrl: mt.artUrl
    }

    // ── nothing playing ──
    Column {
        anchors.centerIn: parent
        visible: !mt.player
        spacing: 8
        DashShape {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 104; height: 104
            kind: "clam"
            color: mt.dash.primaryContainer
            IconText {
                anchors.centerIn: parent
                text: "queue_music"
                color: mt.dash.inkOnPrimaryContainer
                font.pointSize: 44
            }
        }
        DText {
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: 6
            text: "Nothing playing"
            color: mt.dash.onSurface
            font.pointSize: 28; font.weight: Font.Medium
        }
        DText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Start some music or a video and it shows up here"
            color: mt.dash.onSurfaceVariant
            font.pointSize: 14
        }
    }

    Row {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 28
        visible: !!mt.player

        MediaCoverVis {
            id: coverSection
            width: 300; height: parent.height
            dash: mt.dash
            tabVisible: mt.visible
            playing: mt.playing
            artUrl: mt.artUrl
        }

        // ── details ──
        Column {
            id: details
            width: parent.width - coverSection.width - lyricsSection.width - 2 * parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            DText {
                width: parent.width
                text: mt.player ? (mt.player.trackTitle || "Unknown title") : ""
                color: mt.dash.onSurface
                font.pointSize: 22; font.weight: Font.Medium
            }
            DText {
                width: parent.width
                text: mt.player ? (mt.player.trackArtist || "Unknown artist") : ""
                color: mt.dash.onSurfaceVariant
                font.pointSize: 16; font.weight: Font.Medium
            }
            DText {
                width: parent.width
                text: mt.player ? (mt.player.trackAlbum || "Unknown album") : ""
                color: mt.dash.secondary
                font.pointSize: 16; font.weight: Font.Medium
            }

            // position · wavy seek bar · length
            Row {
                width: parent.width
                topPadding: 28
                spacing: 10
                readonly property real labelW: 46
                DText {
                    width: parent.labelW
                    anchors.verticalCenter: seek.verticalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: mt.dash.clock(seek.dragging ? seek.dragFrac * (mt.player ? mt.player.length : 0) : mt.dash.pos)
                    color: mt.dash.onSurfaceVariant
                    font.pointSize: 11; font.weight: Font.Medium
                }
                WavySeek {
                    id: seek
                    width: parent.width - 2 * parent.labelW - 2 * parent.spacing
                    height: 28
                }
                DText {
                    width: parent.labelW
                    anchors.verticalCenter: seek.verticalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: mt.player && mt.player.length > 0 ? mt.dash.clock(mt.player.length) : "--:--"
                    color: mt.dash.onSurfaceVariant
                    font.pointSize: 11; font.weight: Font.Medium
                }
            }

            Row {
                width: parent.width
                topPadding: 16
                spacing: 4
                DButton {
                    dash: mt.dash; icon: "shuffle"; width: 40; height: 44
                    checked: !!mt.player && mt.player.shuffle
                    active: !!mt.player && mt.player.shuffleSupported
                    onClicked: mt.player.shuffle = !mt.player.shuffle
                }
                DButton {
                    dash: mt.dash; icon: "skip_previous"; height: 44; width: 52; iconSize: 22
                    active: !!mt.player && mt.player.canGoPrevious
                    onClicked: mt.player.previous()
                }
                DButton {
                    dash: mt.dash; height: 44; iconSize: 22
                    width: parent.width - 40 - 52 - 52 - 40 - 4 * parent.spacing
                    icon: mt.playing ? "pause" : "play_arrow"
                    checked: mt.playing
                    active: !!mt.player && mt.player.canTogglePlaying
                    onClicked: mt.player.togglePlaying()
                }
                DButton {
                    dash: mt.dash; icon: "skip_next"; height: 44; width: 52; iconSize: 22
                    active: !!mt.player && mt.player.canGoNext
                    onClicked: mt.player.next()
                }
                DButton {
                    dash: mt.dash; width: 40; height: 44
                    icon: mt.player && mt.player.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                    checked: !!mt.player && mt.player.loopState !== MprisLoopState.None
                    active: !!mt.player && mt.player.loopSupported
                    onClicked: mt.player.loopState = mt.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                                                   : mt.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track
                                                   : MprisLoopState.None
                }
            }
        }

        // ── lyrics ──
        Item {
            id: lyricsSection
            width: 300; height: parent.height
            clip: true
            SyncedLyrics {
                id: lyrics
                anchors.centerIn: parent
                width: parent.width
                root: mt.root
                family: "Google Sans Flex"
                currentColor: mt.dash.primary
                otherColor: mt.dash.onSurfaceVariant
                currentSize: 18
                otherSize: 15
                lineH: 30
                visibleLines: Math.max(3, Math.floor(parent.height / lineH) | 1)
                active: mt.visible && !!mt.player
                title: mt.player ? (mt.player.trackTitle || "") : ""
                artist: mt.player ? (mt.player.trackArtist || "") : ""
                album: mt.player ? (mt.player.trackAlbum || "") : ""
                length: mt.player ? (mt.player.length || 0) : 0
                position: mt.dash.pos
            }
            Column {
                anchors.centerIn: parent
                visible: !lyrics.visible
                spacing: 6
                IconText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "lyrics"
                    color: mt.dash.outline
                    font.pointSize: 30
                }
                DText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "No synced lyrics"
                    color: mt.dash.outline
                }
            }
        }
    }

    // played part as a sine wave (still while paused), the rest a flat track
    component WavySeek: Item {
        id: ws
        property bool dragging: false
        property real dragFrac: 0
        readonly property bool canSeek: !!mt.player && mt.player.canSeek && mt.player.length > 0
        readonly property real frac: dragging ? dragFrac
            : mt.player && mt.player.length > 0 ? Math.min(1, mt.dash.pos / mt.player.length) : 0
        readonly property real hx: frac * width
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: mt.dash.primary
                strokeWidth: 4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathPolyline {
                    path: {
                        var pts = [], w = Math.max(0, ws.hx - 8), cy = ws.height / 2
                        for (var x = 0; x <= w; x += 2)
                            pts.push(Qt.point(x, cy + 3 * Math.sin(x / 40 * 2 * Math.PI + mt.phase * 2)))
                        if (pts.length < 2) pts = [Qt.point(0, cy), Qt.point(0.01, cy)]
                        return pts
                    }
                }
            }
            ShapePath {
                strokeColor: mt.dash.secondaryContainer
                strokeWidth: 4
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                startX: Math.min(ws.width, ws.hx + 8); startY: ws.height / 2
                PathLine { x: ws.width; y: ws.height / 2 }
            }
        }
        Rectangle {
            x: ws.hx - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 4; height: 22; radius: 2
            color: mt.dash.primary
        }
        MouseArea {
            anchors.fill: parent
            anchors.margins: -6
            enabled: ws.canSeek
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            function at(mx) { return Math.max(0, Math.min(1, (mx - 6) / ws.width)) }
            onPressed: function (m) { ws.dragFrac = at(m.x); ws.dragging = true }
            onPositionChanged: function (m) { if (pressed) ws.dragFrac = at(m.x) }
            onReleased: {
                var t = ws.dragFrac * mt.player.length
                mt.player.position = t
                mt.dash.pos = t
                ws.dragging = false
            }
            onCanceled: ws.dragging = false
        }
    }
}

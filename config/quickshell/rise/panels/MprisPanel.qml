pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Mpris
import "../modules"
import "mpris"

PanelWindow {
    id: mprisPanel
    required property QtObject root

    screen: root.activePopupScreen

    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-mpris"

    readonly property int barBottom: 35
    readonly property int gap: 8

    // ── pick a REAL active player ───────────────────────────────────
    // Selection (incl. ghost-filtering) lives in MprisSelect so the bar
    // widget and this panel always agree on the active player.
    MprisSelect { id: sel }
    readonly property QtObject player: sel.player
    readonly property bool active: sel.active
    readonly property bool playing: sel.playing

    readonly property string playerName: {
        if (!player) return ""
        var n = player.identity || player.dbusName || ""
        return n.replace(/^org\.mpris\.MediaPlayer2\./, "")
    }

    // ── live position polling (for the progress bar) ────────────────
    // Quickshell only refreshes `position` sporadically, so we extrapolate
    // locally while playing and resync whenever the player reports a fresh value.
    property real curPos: 0
    property real curLen: 0
    property real _lastRead: -1
    Timer {
        interval: 500; repeat: true
        running: mprisPanel.visible && mprisPanel.active
        triggeredOnStart: true
        onTriggered: {
            if (!mprisPanel.player) return
            var p = mprisPanel.player.position || 0
            mprisPanel.curLen = mprisPanel.player.length || 0
            if (Math.abs(p - mprisPanel._lastRead) > 0.05) {
                mprisPanel.curPos = p
                mprisPanel._lastRead = p
            } else if (mprisPanel.playing) {
                var cap = mprisPanel.curLen > 0 ? mprisPanel.curLen : p + 1e9
                mprisPanel.curPos = Math.min(cap, mprisPanel.curPos + 0.5)
            }
        }
    }
    onPlayingChanged: { _lastRead = -1 }
    function fmtTime(s) {
        if (!s || s < 0) return "0:00"
        var m = Math.floor(s / 60)
        var sec = Math.floor(s % 60)
        return m + ":" + (sec < 10 ? "0" + sec : "" + sec)
    }

    property real reveal: root.isPanelOpen("mpris") ? 1 : 0
    Behavior on reveal {
        Anim { kind: "effects" }
    }
    visible: reveal > 0.001
        || (root.popout.last === "mpris" && root.popout.shown)
    WlrLayershell.keyboardFocus: root.isPanelOpen("mpris") && !root.popout.hoverMode
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        readonly property bool hover: mprisPanel.root.popout.hoverMode
        readonly property int gap: mprisPanel.root.popout.gap
        x: hover ? popClip.x : 0
        y: hover ? popClip.y - (mprisPanel.root.popout.barOnTop ? gap : 0) : 0
        width: hover ? popClip.width : mprisPanel.width
        height: hover ? popClip.height + gap : mprisPanel.height
    }

    MouseArea { anchors.fill: parent; onClicked: mprisPanel.root.closePanel("mpris") }

    PopoutClip {
        id: popClip
        root: mprisPanel.root
        flag: "mpris"
        card: card
        Rectangle {
            id: card
            width: 320
            height: col.implicitHeight + 24
            radius: mprisPanel.reveal > 0.001 ? mprisPanel.root.pillRadius : 0
            color: "transparent"
            border.color: mprisPanel.root.pillBorder
            border.width: 0

            x: popClip.cardX
            y: popClip.cardY
            opacity: mprisPanel.reveal
            focus: mprisPanel.root.isPanelOpen("mpris")

            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Escape) { mprisPanel.root.closePanel("mpris"); event.accepted = true }
                else if (event.key === Qt.Key_Space && mprisPanel.player) {
                    mprisPanel.player.togglePlaying(); event.accepted = true
                }
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            Column {
                id: col
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                // ── header ──
                Item {
                    width: parent.width
                    height: 24
                    UiText {
                        id: hdrTitle
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: "Now Playing"
                        color: mprisPanel.root.ink; font.family: mprisPanel.root.gothic; font.pixelSize: 20
                        font.letterSpacing: 0.5; font.weight: Font.Medium
                    }
                    UiText {
                        anchors.left: hdrTitle.right; anchors.leftMargin: 8
                        anchors.right: closeBtn.left; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        visible: mprisPanel.active && mprisPanel.playerName !== ""
                        text: mprisPanel.playerName
                        color: Qt.rgba(mprisPanel.root.ink.r, mprisPanel.root.ink.g, mprisPanel.root.ink.b, 0.45)
                        font.family: mprisPanel.root.mono; font.pixelSize: 10; font.letterSpacing: 1
                    }
                    UiText {
                        id: closeBtn
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: "✕"; color: closeMa.containsMouse ? mprisPanel.root.seal : mprisPanel.root.sumi; font.pixelSize: 12
                        Behavior on color { CAnim { ms: 120 } }
                        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mprisPanel.root.closePanel("mpris") }
                    }
                }

                GrimRule { root: mprisPanel.root; width: parent.width }

                // ── ACTIVE: art + track info ──
                Row {
                    width: parent.width
                    spacing: 10
                    visible: mprisPanel.active

                    Rectangle {
                        width: 52; height: 52; radius: 5
                        color: mprisPanel.root.fillActive
                        clip: true
                        Image {
                            anchors.fill: parent
                            source: mprisPanel.player ? (mprisPanel.player.trackArtUrl || "") : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: status === Image.Ready
                        }
                        IconText {
                            anchors.centerIn: parent
                            visible: !mprisPanel.player || mprisPanel.player.trackArtUrl === ""
                            text: ""
                            font.pixelSize: 26
                            color: mprisPanel.root.seal
                        }
                    }

                    Column {
                        width: parent.width - 62
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        UiText {
                            width: parent.width
                            text: mprisPanel.player ? (mprisPanel.player.trackTitle || "Unknown") : ""
                            color: mprisPanel.root.ink; font.family: mprisPanel.root.mono; font.pixelSize: 12; font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        UiText {
                            width: parent.width
                            text: mprisPanel.player ? (mprisPanel.player.trackArtist || "") : ""
                            color: mprisPanel.root.sumiHi; font.family: mprisPanel.root.mono; font.pixelSize: 11
                            elide: Text.ElideRight
                            visible: text !== ""
                        }
                        UiText {
                            width: parent.width
                            text: mprisPanel.player ? (mprisPanel.player.trackAlbum || "") : ""
                            color: Qt.rgba(mprisPanel.root.ink.r, mprisPanel.root.ink.g, mprisPanel.root.ink.b, 0.45)
                            font.family: mprisPanel.root.mono; font.pixelSize: 10
                            elide: Text.ElideRight
                            visible: text !== ""
                        }
                    }
                }

                // ── progress bar (only when the player reports a length) ──
                Item {
                    width: parent.width
                    height: 14
                    visible: mprisPanel.active && mprisPanel.curLen > 0
                    Rectangle {
                        id: track
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.top: parent.top
                        height: 4; radius: 2
                        color: mprisPanel.root.fillActive
                        Rectangle {
                            height: parent.height; radius: 2
                            color: mprisPanel.root.seal
                            width: parent.width * (mprisPanel.curLen > 0
                                ? Math.min(1, mprisPanel.curPos / mprisPanel.curLen) : 0)
                            Behavior on width { Anim { kind: "size"; ms: 450 } }
                        }
                    }
                    UiText {
                        anchors.left: parent.left; anchors.top: track.bottom; anchors.topMargin: 2
                        text: mprisPanel.fmtTime(mprisPanel.curPos)
                        color: mprisPanel.root.sumiHi; font.family: mprisPanel.root.mono; font.pixelSize: 9
                    }
                    UiText {
                        anchors.right: parent.right; anchors.top: track.bottom; anchors.topMargin: 2
                        text: mprisPanel.fmtTime(mprisPanel.curLen)
                        color: mprisPanel.root.sumiHi; font.family: mprisPanel.root.mono; font.pixelSize: 9
                    }
                }

                // ── synced lyrics (LRCLIB; fetched only while this panel is open) ──
                SyncedLyrics {
                    width: parent.width
                    root: mprisPanel.root
                    active: mprisPanel.root.isPanelOpen("mpris") && mprisPanel.active
                    title: mprisPanel.player ? (mprisPanel.player.trackTitle || "") : ""
                    artist: mprisPanel.player ? (mprisPanel.player.trackArtist || "") : ""
                    album: mprisPanel.player ? (mprisPanel.player.trackAlbum || "") : ""
                    length: mprisPanel.curLen
                    position: mprisPanel.curPos
                }

                // ── visualizer + no-song message ──
                MprisVisualizer {
                    width: parent.width
                    height: 40
                    root: mprisPanel.root
                    panelVisible: mprisPanel.visible
                    active: mprisPanel.active
                    playing: mprisPanel.playing
                }

                // ── controls ──
                Row {
                    visible: mprisPanel.active
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 18

                    IconText {
                        text: ""
                        font.pixelSize: 20
                        anchors.verticalCenter: parent.verticalCenter
                        color: (mprisPanel.player && mprisPanel.player.canGoPrevious) ? mprisPanel.root.ink : Qt.rgba(mprisPanel.root.ink.r, mprisPanel.root.ink.g, mprisPanel.root.ink.b, 0.25)
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (mprisPanel.player) mprisPanel.player.previous() }
                    }
                    IconText {
                        text: mprisPanel.playing ? "" : ""
                        font.pixelSize: 24
                        anchors.verticalCenter: parent.verticalCenter
                        color: mprisPanel.root.seal
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (mprisPanel.player) mprisPanel.player.togglePlaying() }
                    }
                    IconText {
                        text: ""
                        font.pixelSize: 20
                        anchors.verticalCenter: parent.verticalCenter
                        color: (mprisPanel.player && mprisPanel.player.canGoNext) ? mprisPanel.root.ink : Qt.rgba(mprisPanel.root.ink.r, mprisPanel.root.ink.g, mprisPanel.root.ink.b, 0.25)
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (mprisPanel.player) mprisPanel.player.next() }
                    }
                }

                // ── similar artists (ListenBrainz via music-scout; only while open) ──
                SimilarArtists {
                    width: parent.width
                    root: mprisPanel.root
                    active: mprisPanel.root.isPanelOpen("mpris") && mprisPanel.active
                    artist: mprisPanel.player ? (mprisPanel.player.trackArtist || "") : ""
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../modules"
import "discover"

// Music discovery (SUPER+SHIFT+D): similar artists, ListenBrainz weekly,
// library recommendations, missing Spotify albums, and new releases.
PanelWindow {
    id: dp
    required property Theme root

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-discover"

    readonly property int barBottom: 35
    readonly property int gap: 8

    MprisSelect { id: sel }
    readonly property string artist: sel.player ? (sel.player.trackArtist || "") : ""
    readonly property string track: sel.player
        ? (sel.player.trackTitle || "").replace(/\s*[\(\[].*?[\)\]]/g, "").replace(/\s+-\s+.*$/, "").trim()
        : ""

    function slsk(query: string): void {
        Quickshell.execDetached(["slsk-search", query])
        root.closePanel("discover")
    }

    DiscoverData { id: store }

    property bool open: root.isPanelOpen("discover")
    onOpenChanged: if (open) store.refreshAll()

    property real reveal: root.isPanelOpen("discover") ? 1 : 0
    Behavior on reveal { Anim { kind: dp.root.isPanelOpen("discover") ? "spatial" : "exit" } }
    visible: reveal > 0.001
    WlrLayershell.keyboardFocus: root.isPanelOpen("discover") ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea { anchors.fill: parent; onClicked: dp.root.closePanel("discover") }

    FrameCard { root: dp.root; card: card; reveal: dp.reveal }

    Rectangle {
        id: card
        width: 440
        height: Math.min(col.implicitHeight + 24, parent.height - dp.barBottom - dp.gap * 2)
        radius: dp.root.pillRadius
        color: dp.root.frameCardBg
        border.color: dp.root.pillBorder
        border.width: dp.root.frameCardBorderW

        x: Math.round((parent.width - width) / 2)
        y: dp.root.barPosition === "bottom"
            ? (parent.height - dp.barBottom - dp.gap - height)
            : (dp.barBottom + dp.gap)
        opacity: dp.reveal
        transformOrigin: dp.root.barPosition === "bottom" ? Item.Bottom : Item.Top
        scale: dp.root.motionHover ? (0.92 + 0.08 * dp.reveal) : 1
        focus: dp.root.isPanelOpen("discover")
        clip: true

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Escape) {
                dp.root.closePanel("discover")
                event.accepted = true
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Flickable {
            id: scroller
            anchors.fill: parent
            anchors.margins: 12
            contentWidth: width
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: col
                width: scroller.width
                spacing: 10

                Item {
                    width: parent.width
                    height: 24

                    UiText {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "DISCOVER"
                        color: dp.root.ink
                        font.family: dp.root.mono
                        font.pixelSize: 13
                        font.letterSpacing: 2
                        font.weight: Font.Medium
                    }

                    UiText {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "✕"
                        color: closeMa.containsMouse ? dp.root.seal : dp.root.sumi
                        font.pixelSize: 12
                        Behavior on color { CAnim { ms: 120 } }

                        MouseArea {
                            id: closeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: dp.root.closePanel("discover")
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: dp.root.sep }

                Item {
                    width: parent.width
                    height: 18

                    UiText {
                        anchors.left: parent.left
                        anchors.right: versions.visible ? versions.left : parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: dp.artist !== ""
                            ? "Playing: " + dp.artist + (dp.track !== "" ? " – " + dp.track : "")
                            : "Nothing playing"
                        color: dp.root.sumiHi
                        font.family: dp.root.mono
                        font.pixelSize: 10
                        font.letterSpacing: 1
                    }

                    SlskButton {
                        id: versions
                        root: dp.root
                        onLaunched: dp.root.closePanel("discover")
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: dp.artist !== "" && dp.track !== ""
                        label: "other versions"
                        query: dp.artist + " " + dp.track
                    }
                }

                SimilarArtists {
                    id: similar
                    width: parent.width
                    root: dp.root
                    active: dp.root.isPanelOpen("discover")
                    artist: dp.artist
                    limit: 18
                    onSecondary: (name) => dp.slsk(name)
                }

                UiText {
                    visible: !similar.hasArtists
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: dp.artist === ""
                        ? "Play something to see similar artists."
                        : "No similar artists known for this one."
                    color: dp.root.sumi
                    font.family: dp.root.mono
                    font.pixelSize: 11
                }

                DiscoverWeeklyAndPicks {
                    width: parent.width
                    root: dp.root
                    store: store
                    onCloseRequested: dp.root.closePanel("discover")
                }

                DiscoverMissingAndReleases {
                    width: parent.width
                    root: dp.root
                    store: store
                    onCloseRequested: dp.root.closePanel("discover")
                }
            }
        }
    }
}

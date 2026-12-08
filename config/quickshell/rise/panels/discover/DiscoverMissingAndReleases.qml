pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import "../.."
import "../../modules"

Column {
    id: sec
    required property Theme root
    required property DiscoverData store
    signal closeRequested()

    spacing: 10

    Rectangle {
        visible: sec.store.missingModel.count > 0
        width: parent.width
        height: 1
        color: sec.root.sep
    }

    Item {
        visible: sec.store.missingModel.count > 0
        width: parent.width
        height: 18

        UiText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "FROM SPOTIFY, NOT IN YOUR LIBRARY"
            color: sec.root.sumiHi
            font.family: sec.root.mono
            font.pixelSize: 9
            font.letterSpacing: 1.5
        }

        LinkPill {
            root: sec.root
            onLaunched: sec.closeRequested()
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            label: "buy list"
            command: ["music-scout", "buylist"]
        }
    }

    Repeater {
        model: sec.store.missingModel
        delegate: Rectangle {
            id: miss
            required property string artist
            required property string album
            required property string why
            required property string bandcamp
            required property string qobuz

            width: sec.width
            height: 34
            radius: 5
            color: missMa.containsMouse ? sec.root.fillHover : "transparent"
            Behavior on color { CAnim { ms: 120 } }

            MouseArea { id: missMa; anchors.fill: parent; hoverEnabled: true }

            Column {
                anchors.left: parent.left; anchors.leftMargin: 6
                anchors.right: missLinks.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: miss.album
                    color: sec.root.ink
                    font.family: sec.root.mono
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: miss.artist + " · " + miss.why
                    color: sec.root.sumiHi
                    font.family: sec.root.mono
                    font.pixelSize: 10
                }
            }

            Row {
                id: missLinks
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                LinkPill { root: sec.root; onLaunched: sec.closeRequested(); label: "bandcamp"; url: miss.bandcamp }
                LinkPill { root: sec.root; onLaunched: sec.closeRequested(); label: "qobuz"; url: miss.qobuz }
                SlskButton { root: sec.root; onLaunched: sec.closeRequested(); query: miss.artist + " " + miss.album }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: sec.root.sep }

    Item {
        width: parent.width
        height: 14

        UiText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "NEW FROM YOUR ARTISTS"
            color: sec.root.sumiHi
            font.family: sec.root.mono
            font.pixelSize: 9
            font.letterSpacing: 1.5
        }

        UiText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: sec.store.checking
            text: "checking…"
            color: sec.root.sumi
            font.family: sec.root.mono
            font.pixelSize: 9
        }
    }

    UiText {
        visible: sec.store.releasesModel.count === 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: sec.store.checking
            ? "Asking MusicBrainz about every artist in the library. The first check takes a few minutes."
            : sec.store.loadedOnce ? "Nothing new in the last 90 days."
            : "Couldn't run music-scout."
        color: sec.root.sumi
        font.family: sec.root.mono
        font.pixelSize: 11
    }

    Repeater {
        model: sec.store.releasesModel
        delegate: Rectangle {
            id: row
            required property string artist
            required property string title
            required property string date
            required property string releaseType
            required property string releaseId
            readonly property bool upcoming: date > sec.store.today

            width: sec.width
            height: 34
            radius: 5
            color: rowMa.containsMouse ? sec.root.fillHover : "transparent"
            Behavior on color { CAnim { ms: 120 } }

            MouseArea {
                id: rowMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (sec.store.validId(row.releaseId))
                        Quickshell.execDetached(["xdg-open", "https://musicbrainz.org/release-group/" + row.releaseId])
                }
            }

            UiText {
                id: when
                anchors.left: parent.left; anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 74
                text: row.date
                color: row.upcoming ? sec.root.seal : sec.root.sumi
                font.family: sec.root.mono
                font.pixelSize: 10
            }

            Column {
                anchors.left: when.right; anchors.leftMargin: 6
                anchors.right: kind.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.title
                    color: sec.root.ink
                    font.family: sec.root.mono
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.artist
                    color: sec.root.sumiHi
                    font.family: sec.root.mono
                    font.pixelSize: 10
                }
            }

            UiText {
                id: kind
                anchors.right: rowSlsk.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                text: row.upcoming ? "soon" : row.releaseType
                color: row.upcoming ? sec.root.seal : sec.root.sumi
                font.family: sec.root.mono
                font.pixelSize: 9
                font.letterSpacing: 1
            }

            SlskButton {
                id: rowSlsk
                root: sec.root
                onLaunched: sec.closeRequested()
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                visible: !row.upcoming
                width: visible ? implicitWidth : 0
                query: row.artist.split(";")[0] + " " + row.title
            }
        }
    }
}

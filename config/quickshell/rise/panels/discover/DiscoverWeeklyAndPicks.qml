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
        visible: sec.store.weeklyModel.count > 0
        width: parent.width
        height: 1
        color: sec.root.sep
    }

    UiText {
        visible: sec.store.weeklyModel.count > 0
        width: parent.width
        elide: Text.ElideRight
        text: sec.store.weeklyTitle.toUpperCase()
        color: sec.root.sumiHi
        font.family: sec.root.mono
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }

    Repeater {
        model: sec.store.weeklyModel
        delegate: Rectangle {
            id: wk
            required property string mbid
            required property string title
            required property string artist
            required property bool owned

            width: sec.width
            height: 34
            radius: 5
            color: wkMa.containsMouse ? sec.root.fillHover : "transparent"
            Behavior on color { CAnim { ms: 120 } }

            MouseArea {
                id: wkMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (sec.store.validId(wk.mbid))
                        Quickshell.execDetached(["xdg-open", "https://musicbrainz.org/recording/" + wk.mbid])
                }
            }

            Column {
                anchors.left: parent.left; anchors.leftMargin: 6
                anchors.right: wkSlsk.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: wk.title
                    color: wk.owned ? sec.root.seal : sec.root.ink
                    font.family: sec.root.mono
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: wk.artist
                    color: sec.root.sumiHi
                    font.family: sec.root.mono
                    font.pixelSize: 10
                }
            }

            SlskButton {
                id: wkSlsk
                root: sec.root
                onLaunched: sec.closeRequested()
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                visible: !wk.owned
                query: wk.artist + " " + wk.title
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
            text: "FOR YOU"
            color: sec.root.sumiHi
            font.family: sec.root.mono
            font.pixelSize: 9
            font.letterSpacing: 1.5
        }

        UiText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: sec.store.picking
            text: "checking…"
            color: sec.root.sumi
            font.family: sec.root.mono
            font.pixelSize: 9
        }
    }

    UiText {
        visible: sec.store.picksModel.count === 0
        width: parent.width
        wrapMode: Text.WordWrap
        text: sec.store.picking
            ? "Comparing every artist in the library. The first run takes a few minutes."
            : "No suggestions yet."
        color: sec.root.sumi
        font.family: sec.root.mono
        font.pixelSize: 11
    }

    Repeater {
        model: sec.store.picksModel
        delegate: Rectangle {
            id: pick
            required property string name
            required property string mbid
            required property string becauseText

            width: sec.width
            height: 34
            radius: 5
            color: pickMa.containsMouse ? sec.root.fillHover : "transparent"
            Behavior on color { CAnim { ms: 120 } }

            MouseArea {
                id: pickMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (sec.store.validId(pick.mbid))
                        Quickshell.execDetached(["xdg-open", "https://listenbrainz.org/artist/" + pick.mbid])
                }
            }

            Column {
                anchors.left: parent.left; anchors.leftMargin: 6
                anchors.right: pickSlsk.left; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: pick.name
                    color: sec.root.ink
                    font.family: sec.root.mono
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }

                UiText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: "like " + pick.becauseText
                    color: sec.root.sumiHi
                    font.family: sec.root.mono
                    font.pixelSize: 10
                }
            }

            SlskButton {
                id: pickSlsk
                root: sec.root
                onLaunched: sec.closeRequested()
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                query: pick.name
            }
        }
    }
}

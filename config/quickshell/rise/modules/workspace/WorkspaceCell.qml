pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import ".."
import "../../panels/dash/Occult.js" as Occult

Item {
    id: wsCell
    required property QtObject root
    required property QtObject wsWidget
    required property int modelData
    readonly property int wsId: modelData

    Behavior on scale { Anim { kind: "spatialFast" } }

    readonly property bool isFocused: Hyprland.focusedWorkspace !== null
        && Number(Hyprland.focusedWorkspace.name) === wsId

    readonly property QtObject wsObj: {
        var ws = Hyprland.workspaces.values
        for (var i = 0; i < ws.length; i++)
            if (Number(ws[i].name) === wsId) return ws[i]
        return null
    }
    readonly property bool isOccupied: wsObj !== null && !isFocused

    readonly property bool wantsWindows: root.workspaceStyle === "occupancy" || root.workspaceStyle === "icons"
    readonly property variant wins: wantsWindows && wsObj && wsObj.toplevels ? wsObj.toplevels.values : []
    readonly property int dotCount: Math.max(1, Math.min(wins.length, 4))

    // icons: focused window first, then real apps before dev.dots.* helper terminals
    readonly property variant main: {
        if (root.workspaceStyle !== "icons" || wins.length === 0) return { app: "", icon: "" }
        var rank = function (t) {
            return (t.activated ? 2 : 0) + (wsWidget.appIdOf(t).indexOf("dev.dots.") === 0 ? 0 : 1)
        }
        var order = wins.slice()
        order.sort(function (a, b) { return rank(b) - rank(a) })
        var first = null
        for (var i = 0; i < order.length; i++) {
            var id = wsWidget.appIdOf(order[i])
            var icon = wsWidget.iconFor(id)
            if (icon !== "") return { app: id, icon: icon }
            if (first === null) first = id
        }
        return { app: first || "", icon: "" }
    }
    readonly property string mainApp: main.app
    readonly property string mainIcon: main.icon
    readonly property bool isEmpty: !isFocused && !isOccupied

    onXChanged: if (wsCell.isFocused) wsWidget.aimComet(wsCell.x, wsCell.width)
    onWidthChanged: if (wsCell.isFocused) wsWidget.aimComet(wsCell.x, wsCell.width)
    onIsFocusedChanged: if (wsCell.isFocused) wsWidget.aimComet(wsCell.x, wsCell.width)
    Component.onCompleted: if (wsCell.isFocused) wsWidget.aimComet(wsCell.x, wsCell.width)

    implicitWidth: root.workspaceStyle === "numbers"   ? 22
                 : root.workspaceStyle === "comet"     ? 24
                 : root.workspaceStyle === "magic"     ? (isFocused ? 20 : 18)
                 : root.workspaceStyle === "segments"  ? (isFocused ? 22 : 12)
                 : root.workspaceStyle === "occupancy" ? dotCount * 4 + (dotCount - 1) * 3 + 8
                 : root.workspaceStyle === "icons"     ? 22
                 : root.workspaceStyle === "kanji"     ? Math.max(22, kanjiText.implicitWidth + 8)
                 : root.workspaceStyle === "runes"     ? 20
                 : root.workspaceStyle === "planets"   ? 22
                 : root.workspaceStyle === "roman"     ? Math.max(18, occultText.implicitWidth + 9)
                 : root.workspaceStyle === "lunar"     ? 18
                 : (isFocused ? 32 : 16)
    implicitHeight: 28

    Behavior on implicitWidth { Anim { kind: "size"; ms: 250 } }

    // ── DEFAULT style: glow + dot ──
    Rectangle {
        visible: wsCell.root.workspaceStyle === "default"
        anchors.centerIn: parent
        width: wsCell.isFocused ? 34 : 16; height: 16; radius: 8
        color: wsCell.isFocused
            ? Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.20)
            : wsCell.isOccupied
            ? Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.18)
            : Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.06)
        Behavior on width { Anim { kind: "size"; ms: 250 } }
        Behavior on color { CAnim { ms: 200 } }
    }

    Rectangle {
        id: dot
        visible: wsCell.root.workspaceStyle === "default"
        anchors.centerIn: parent
        width: wsCell.isFocused ? 26 : 8; height: 8; radius: 4
        color: wsCell.isFocused || wsCell.isOccupied
            ? wsCell.root.seal
            : Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.25)
        Behavior on width { Anim { kind: "size"; ms: 250 } }
        Behavior on color { CAnim { ms: 200 } }
    }

    // ── NUMBERS style ──
    Rectangle {
        visible: wsCell.root.workspaceStyle === "numbers"
        anchors.centerIn: parent
        width: 20; height: 20
        radius: wsCell.root.styleRadiusSmall ? 5 : height / 2
        color: wsCell.isFocused  ? Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.30)
             : wsCell.isOccupied ? Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.12)
                                 : Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.04)
        Behavior on color { CAnim { ms: 200 } }
        Text {
            anchors.centerIn: parent
            text: wsCell.wsId
            color: wsCell.isFocused  ? Qt.lighter(wsCell.root.seal, 1.3)
                 : wsCell.isOccupied ? Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.5)
                                     : Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.28)
            font.family: wsCell.root.mono
            font.pixelSize: wsCell.isFocused ? 13 : 12
            font.weight: wsCell.isFocused ? Font.Bold : Font.Normal
        }
    }

    Text {
        visible: wsCell.root.workspaceStyle === "comet"
        anchors.centerIn: parent
        text: wsCell.wsId
        color: wsCell.isFocused  ? Qt.lighter(wsCell.root.seal, 1.35)
             : wsCell.isOccupied ? Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.75)
                                 : Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.3)
        font.family: wsCell.root.mono; font.pixelSize: 12
        font.weight: wsCell.isFocused ? Font.Bold : Font.Normal
        Behavior on color { CAnim { ms: 200 } }
    }

    // ── MAGIC style ──
    Text {
        visible: wsCell.root.workspaceStyle === "magic"
        anchors.centerIn: parent
        anchors.verticalCenterOffset: wsCell.isFocused ? 0 : 1
        text: wsCell.isFocused  ? String.fromCodePoint(0x2726)
             : wsCell.isOccupied ? String.fromCodePoint(0x2727)
                                 : String.fromCodePoint(0x00B7)
        color: wsCell.isFocused  ? wsCell.root.seal
             : wsCell.isOccupied ? Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.7)
                                 : Qt.rgba(wsCell.root.seal.r, wsCell.root.seal.g, wsCell.root.seal.b, 0.3)
        font.family: "Adwaita Mono"; font.pixelSize: wsCell.isFocused ? 22 : 18
        renderType: Text.NativeRendering
        Behavior on color { CAnim { ms: 200 } }
    }

    // ── SEGMENTS style ──
    Rectangle {
        visible: wsCell.root.workspaceStyle === "segments"
        anchors.centerIn: parent
        width: parent.width; height: wsCell.isFocused ? 4 : 3; radius: height / 2
        color: wsCell.isFocused  ? wsCell.root.windowBorder
             : wsCell.isOccupied ? Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.45)
                                 : Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.12)
        Behavior on color { CAnim { ms: 200 } }
    }

    // ── OCCUPANCY style ──
    Row {
        visible: wsCell.root.workspaceStyle === "occupancy"
        anchors.centerIn: parent; spacing: 3
        Repeater {
            model: wsCell.root.workspaceStyle === "occupancy" ? wsCell.dotCount : 0
            delegate: Rectangle {
                width: 4; height: 4; radius: 2
                readonly property color tone: wsCell.isFocused ? wsCell.root.windowBorder : wsCell.root.ink
                color: wsCell.wins.length === 0 ? "transparent"
                     : wsCell.isFocused ? tone : Qt.rgba(tone.r, tone.g, tone.b, 0.55)
                border.width: wsCell.wins.length === 0 ? 1 : 0
                border.color: wsCell.isFocused ? tone : Qt.rgba(tone.r, tone.g, tone.b, 0.25)
                Behavior on color { CAnim { ms: 200 } }
            }
        }
    }

    // ── ICONS style ──
    Image {
        visible: wsCell.root.workspaceStyle === "icons" && wsCell.mainIcon !== ""
        anchors.centerIn: parent; anchors.verticalCenterOffset: -1
        width: 14; height: 14; sourceSize: Qt.size(28, 28)
        source: visible ? wsCell.mainIcon : ""
        asynchronous: true; smooth: true; mipmap: true
        opacity: wsCell.isFocused ? 1.0 : 0.5
        Behavior on opacity { NumberAnimation { duration: 200 } }
    }
    Text {
        visible: wsCell.root.workspaceStyle === "icons" && wsCell.mainIcon === ""
        anchors.centerIn: parent; anchors.verticalCenterOffset: -1
        text: wsCell.mainApp !== "" ? wsCell.mainApp.split(".").pop().charAt(0).toUpperCase()
            : wsCell.wins.length > 0 ? "?" : String.fromCodePoint(0x00B7)
        color: wsCell.isFocused ? wsCell.root.ink
             : Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, wsCell.wins.length > 0 ? 0.55 : 0.3)
        font.family: wsCell.root.mono; font.pixelSize: 12
        font.weight: wsCell.isFocused ? Font.Bold : Font.Normal
    }
    Rectangle {
        visible: wsCell.root.workspaceStyle === "icons"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 8
        width: wsCell.isFocused ? 12 : 0; height: 2; radius: 1
        color: wsCell.root.windowBorder
        Behavior on width { Anim { kind: "size"; ms: 250 } }
    }

    // ── KANJI style ──
    Text {
        id: kanjiText
        visible: wsCell.root.workspaceStyle === "kanji"
        anchors.centerIn: parent
        text: wsCell.wsWidget.kanji(wsCell.wsId)
        color: wsCell.isFocused  ? Qt.lighter(wsCell.root.windowBorder, 1.3)
             : wsCell.isOccupied ? Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.75)
                                 : Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.3)
        font.family: "Noto Sans CJK JP"; font.pixelSize: wsCell.isFocused ? 14 : 13
        font.weight: wsCell.isFocused ? Font.Bold : Font.Normal
        Behavior on color { CAnim { ms: 200 } }
    }

    // ── RUNES / PLANETS / ROMAN ──
    Text {
        id: occultText
        visible: wsCell.wsWidget.occultGlyphs
        anchors.centerIn: parent
        anchors.verticalCenterOffset: wsCell.root.workspaceStyle === "roman" ? -1 : -2
        text: wsCell.root.workspaceStyle === "runes" ? wsCell.wsWidget.rune(wsCell.wsId)
            : wsCell.root.workspaceStyle === "planets" ? wsCell.wsWidget.planet(wsCell.wsId)
            : Occult.roman(wsCell.wsId)
        color: wsCell.isFocused  ? Qt.lighter(wsCell.root.windowBorder, 1.3)
             : wsCell.isOccupied ? Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.78)
                                 : Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.28)
        font.family: wsCell.root.workspaceStyle === "runes" ? "Noto Sans Runic"
                   : wsCell.root.workspaceStyle === "planets" ? "Libertinus Serif Display"
                   : wsCell.root.gothic
        font.pixelSize: wsCell.isFocused ? 17 : 15
        renderType: Text.NativeRendering
        Behavior on color { CAnim { ms: 200 } }
    }
    Rectangle {
        visible: wsCell.wsWidget.occultGlyphs
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 9
        width: wsCell.isFocused ? 4 : 0; height: width; rotation: 45
        color: wsCell.root.windowBorder
        Behavior on width { Anim { kind: "spatialFast" } }
    }

    // ── LUNAR ──
    Item {
        visible: wsCell.root.workspaceStyle === "lunar"
        anchors.centerIn: parent
        width: wsCell.isFocused ? 12 : 10; height: width
        Behavior on width { Anim { kind: "spatialFast" } }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 8; height: width; radius: width / 2
            visible: wsCell.isFocused
            color: Qt.rgba(wsCell.root.windowBorder.r, wsCell.root.windowBorder.g, wsCell.root.windowBorder.b, 0.18)
        }
        Rectangle {
            anchors.fill: parent; radius: width / 2
            color: wsCell.isFocused ? wsCell.root.windowBorder : "transparent"
            border.width: 1
            border.color: wsCell.isFocused ? wsCell.root.windowBorder
                        : Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, wsCell.isOccupied ? 0.7 : 0.3)
            Behavior on color { CAnim { ms: 200 } }
        }
        Item {
            visible: wsCell.isOccupied
            x: parent.width / 2; width: parent.width / 2; height: parent.height; clip: true
            Rectangle {
                x: -parent.width; width: parent.width * 2; height: parent.height; radius: height / 2
                color: Qt.rgba(wsCell.root.ink.r, wsCell.root.ink.g, wsCell.root.ink.b, 0.7)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true
        onClicked: wsCell.root.gotoWorkspace(wsCell.wsId)
        onEntered: wsCell.scale = 1.15
        onExited: wsCell.scale = 1.0
    }
}

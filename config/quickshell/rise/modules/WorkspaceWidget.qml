pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Hyprland
import QtQuick
import "workspace"

Item {
    id: wsWidget
    required property QtObject root
    property string gid: "G2"

    implicitWidth: wsRow.implicitWidth
    implicitHeight: 28

    property real _lastPulse: 0
    readonly property int focusedId: Hyprland.focusedWorkspace ? Number(Hyprland.focusedWorkspace.name) : 0
    onFocusedIdChanged: {
        var now = Date.now()
        if (now - wsWidget._lastPulse < 450) return
        wsWidget._lastPulse = now
        root.barPulse("workspace")
    }

    // The focused workspace's number ONLY when it's a real workspace beyond
    // the persist range — else 0. Keeps Repeater model stable during switches.
    readonly property int extraWs: {
        if (root.workspaceMode === "active") return 0
        var n = root.workspaceMode === "5" ? 5 : 10
        var f = Hyprland.focusedWorkspace
        var fid = f ? Number(f.name) : 0
        return (fid > n) ? fid : 0
    }

    readonly property variant workspaceList: {
        if (root.workspaceMode === "active") {
            var ids = {}
            var ws = Hyprland.workspaces.values
            for (var i = 0; i < ws.length; i++) {
                var k = Number(ws[i].name)
                if (k > 0) ids[k] = true
            }
            if (Hyprland.focusedWorkspace) {
                var fk = Number(Hyprland.focusedWorkspace.name)
                if (fk > 0) ids[fk] = true
            }
            return Object.keys(ids).map(Number).sort(function(a, b) { return a - b })
        }
        var n = root.workspaceMode === "5" ? 5 : 10
        var list = []; for (var j = 1; j <= n; j++) list.push(j)
        if (extraWs > 0) list.push(extraWs)
        return list
    }

    Rectangle {
        x: -wsWidget.root.wsPillPad; anchors.verticalCenter: parent.verticalCenter
        width: Math.round(wsRow.width) + 2 * wsWidget.root.wsPillPad
        height: wsWidget.root.pillH
        radius: wsWidget.root.pillRadius
        color: wsWidget.root.widgetFillColor(wsWidget.gid)
        border.color: wsWidget.root.widgetBorderColor(wsWidget.gid)
        border.width: wsWidget.root.widgetBorderWidth(wsWidget.gid)
        PillShadow { theme: wsWidget.root }
    }

    function stepWorkspace(step) {
        var list = workspaceList
        if (!list || list.length === 0) return
        var i = list.indexOf(focusedId)
        root.gotoWorkspace(list[i < 0 ? 0 : (i + step + list.length) % list.length])
    }

    // right: the workspace panel; middle: the overview; wheel steps through workspaces
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        property real wheelAccum: 0
        onClicked: (e) => {
            if (e.button === Qt.MiddleButton) wsWidget.root.togglePanel("overview", "")
            else wsWidget.root.popout.click("workspace")
        }
        onWheel: (e) => {
            wheelAccum += e.angleDelta.y
            while (Math.abs(wheelAccum) >= 120) {
                var up = wheelAccum > 0
                wheelAccum -= up ? 120 : -120
                wsWidget.stepWorkspace(up ? -1 : 1)
            }
        }
    }

    // kanji numerals: 1-10 一…十, 11-99 十一, 二十, 二十一 …; anything else stays arabic
    readonly property list<string> _kanjiDigits: ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    function kanji(n) {
        if (n <= 0 || n >= 100) return String(n)
        var t = Math.floor(n / 10), o = n % 10
        return (t > 1 ? _kanjiDigits[t] : "") + (t > 0 ? "十" : "") + _kanjiDigits[o]
    }

    function appIdOf(tl) {
        var id = tl.wayland ? tl.wayland.appId : ""
        if (!id && tl.lastIpcObject) id = tl.lastIpcObject.class || ""
        return id || ""
    }

    function iconFor(appId) {
        if (appId === "") return ""
        if (appId.indexOf("dev.dots.") === 0) appId = "com.mitchellh.ghostty"
        var e = DesktopEntries.heuristicLookup(appId)
        return Quickshell.iconPath(e && e.icon ? e.icon : appId.toLowerCase(), true)
    }

    readonly property list<string> _runes: [
        "ᚠ", "ᚢ", "ᚦ", "ᚨ", "ᚱ", "ᚲ", "ᚷ", "ᚹ", "ᚺ", "ᚾ", "ᛁ", "ᛃ",
        "ᛇ", "ᛈ", "ᛉ", "ᛊ", "ᛏ", "ᛒ", "ᛖ", "ᛗ", "ᛚ", "ᛜ", "ᛞ", "ᛟ"
    ]
    readonly property list<string> _planets: ["☉", "☽", "♂", "☿", "♃", "♀", "♄", "♅", "♆", "♇"]
    function rune(n) { return n >= 1 && n <= _runes.length ? _runes[n - 1] : String(n) }
    function planet(n) { return n >= 1 && n <= _planets.length ? _planets[n - 1] : String(n) }
    readonly property bool occultGlyphs: root.workspaceStyle === "runes"
        || root.workspaceStyle === "planets" || root.workspaceStyle === "roman"

    property real cometX: 0
    property real cometW: 0
    property bool cometFwd: true
    function aimComet(nx, nw) {
        if (nx !== wsWidget.cometX) wsWidget.cometFwd = nx > wsWidget.cometX
        wsWidget.cometX = nx
        wsWidget.cometW = nw
    }

    Item {
        id: cometLayer
        visible: wsWidget.root.workspaceStyle === "comet"
        anchors.fill: wsRow

        property real lead: wsWidget.cometX + wsWidget.cometW
        property real tail: wsWidget.cometX
        property real ghostLead: wsWidget.cometX + wsWidget.cometW
        property real ghostTail: wsWidget.cometX

        Behavior on lead      { NumberAnimation { duration: wsWidget.cometFwd ? 190 : 430; easing.type: Easing.OutCubic } }
        Behavior on tail      { NumberAnimation { duration: wsWidget.cometFwd ? 430 : 190; easing.type: Easing.OutCubic } }
        Behavior on ghostLead { NumberAnimation { duration: wsWidget.cometFwd ? 320 : 620; easing.type: Easing.OutCubic } }
        Behavior on ghostTail { NumberAnimation { duration: wsWidget.cometFwd ? 620 : 320; easing.type: Easing.OutCubic } }

        Rectangle {
            x: cometLayer.ghostTail
            width: Math.max(2, cometLayer.ghostLead - cometLayer.ghostTail)
            anchors.verticalCenter: parent.verticalCenter
            height: 20
            radius: wsWidget.root.styleRadiusSmall ? 5 : height / 2
            color: Qt.rgba(wsWidget.root.seal.r, wsWidget.root.seal.g, wsWidget.root.seal.b, 0.10)
        }

        Rectangle {
            x: cometLayer.tail
            width: Math.max(2, cometLayer.lead - cometLayer.tail)
            anchors.verticalCenter: parent.verticalCenter
            height: 20
            radius: wsWidget.root.styleRadiusSmall ? 5 : height / 2
            color: Qt.rgba(wsWidget.root.seal.r, wsWidget.root.seal.g, wsWidget.root.seal.b, 0.26)
            border.color: Qt.rgba(wsWidget.root.seal.r, wsWidget.root.seal.g, wsWidget.root.seal.b, 0.55)
            border.width: 1
        }
    }

    Row {
        id: wsRow
        anchors.centerIn: parent
        spacing: 5

        Repeater {
            model: wsWidget.workspaceList
            delegate: WorkspaceCell {
                root: wsWidget.root
                wsWidget: wsWidget
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "../../modules"
import "../dash"

Item {
    id: tab
    required property Theme root
    required property M3Palette m3

    property string activeCat: "gtk"
    property string query: ""
    property string stateJson: "{}"
    property string listsJson: "{}"
    property string activeSizeKey: ""
    property string activeSizeVal: ""
    property string activeEffective: ""
    property string activeSource: "Default"

    ListModel {
        id: catModel
        ListElement { catId: "gtk"; label: "GTK theme"; icon: "web_asset"; sizeKey: ""; eff: ""; src: "Default" }
        ListElement { catId: "kvantum"; label: "Qt style"; icon: "widgets"; sizeKey: ""; eff: ""; src: "Default" }
        ListElement { catId: "icons"; label: "Icons"; icon: "apps"; sizeKey: ""; eff: ""; src: "Default" }
        ListElement { catId: "cursor"; label: "Cursor"; icon: "arrow_selector_tool"; sizeKey: "cursor_size"; eff: ""; src: "Default" }
        ListElement { catId: "font"; label: "Interface font"; icon: "text_fields"; sizeKey: "font_size"; eff: ""; src: "Default" }
        ListElement { catId: "mono"; label: "Monospace font"; icon: "terminal"; sizeKey: "mono_size"; eff: ""; src: "Default" }
    }

    ListModel { id: itemsModel }
    ListModel { id: sizesModel }

    function parseObj(raw) {
        try {
            var parsed = JSON.parse(raw)
            return parsed ? parsed : ({})
        } catch (e) {
            return ({})
        }
    }

    function sourceFor(st, key) {
        if (st.choice && st.choice[key]) return "Yours"
        if (st.look && st.look[key]) return "Theme"
        return "Default"
    }

    function applyStateJson(raw) {
        stateJson = raw
        var st = parseObj(raw)
        var eff = st.effective ? st.effective : ({})
        for (var i = 0; i < catModel.count; i++) {
            var row = catModel.get(i)
            catModel.setProperty(i, "eff", eff[row.catId] ? String(eff[row.catId]) : "System default")
            catModel.setProperty(i, "src", sourceFor(st, row.catId))
        }
        syncActiveMeta(st)
    }

    function syncActiveMeta(st) {
        var eff = st.effective ? st.effective : ({})
        activeEffective = eff[activeCat] ? String(eff[activeCat]) : ""
        activeSource = sourceFor(st, activeCat)
        activeSizeKey = sizeKeyFor(activeCat)
        activeSizeVal = activeSizeKey !== "" && eff[activeSizeKey] ? String(eff[activeSizeKey]) : ""
        rebuildSizes()
    }

    function sizeKeyFor(cat) {
        if (cat === "cursor") return "cursor_size"
        if (cat === "font") return "font_size"
        if (cat === "mono") return "mono_size"
        return ""
    }

    function rebuildSizes() {
        sizesModel.clear()
        if (activeSizeKey === "") return
        var vals = activeSizeKey === "cursor_size"
            ? ["16", "20", "24", "28", "32", "48"]
            : ["9", "10", "11", "12", "13", "14", "16"]
        for (var i = 0; i < vals.length; i++) sizesModel.append({ val: vals[i] })
    }

    function listKeyFor(cat) {
        if (cat === "cursor") return "cursors"
        if (cat === "font") return "fonts"
        if (cat === "mono") return "monos"
        return cat
    }

    function appendOption(entry, needle) {
        var val = typeof entry === "string" ? entry : String(entry.id)
        var label = typeof entry === "string" ? entry : String(entry.name)
        if (needle !== "" && label.toLowerCase().indexOf(needle) < 0) return
        itemsModel.append({ val: val, label: label })
    }

    function rebuildItems() {
        itemsModel.clear()
        var lists = parseObj(listsJson)
        var arr = lists[listKeyFor(activeCat)]
        if (!Array.isArray(arr)) return
        var needle = query.trim().toLowerCase()
        for (var i = 0; i < arr.length; i++) appendOption(arr[i], needle)
    }

    function selectCategory(cat) {
        activeCat = cat
        query = ""
        searchField.text = ""
        syncActiveMeta(parseObj(stateJson))
        rebuildItems()
    }

    function applyChoice(key, value) {
        Quickshell.execDetached(["dots-appearance", "set", key, value])
        refreshTimer.restart()
    }

    function resetAll() {
        Quickshell.execDetached(["dots-appearance", "reset"])
        refreshTimer.restart()
    }

    Timer {
        id: refreshTimer
        interval: 350
        onTriggered: { stateProc.running = false; stateProc.running = true }
    }

    Process {
        id: stateProc
        stdinEnabled: false
        command: ["dots-appearance", "state"]
        running: true
        stdout: StdioCollector { onStreamFinished: tab.applyStateJson(this.text) }
    }

    Process {
        id: listsProc
        stdinEnabled: false
        command: ["dots-appearance", "lists"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: { tab.listsJson = this.text; tab.rebuildItems() }
        }
    }

    Row {
        anchors.fill: parent
        spacing: 14

        Column {
            id: sideCol
            width: 210
            height: parent.height
            spacing: 6

            Repeater {
                model: catModel
                delegate: Rectangle {
                    id: catItem
                    required property string catId
                    required property string label
                    required property string icon
                    required property string eff
                    required property string src
                    readonly property bool selected: tab.activeCat === catId

                    width: sideCol.width
                    height: 54
                    radius: 14
                    color: selected ? tab.m3.secondaryContainer : catMa.containsMouse ? tab.m3.surfaceContainerHigh : tab.m3.surfaceContainer
                    Behavior on color { CAnim {} }

                    Row {
                        anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                        spacing: 10

                        IconText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: catItem.icon
                            fill: catItem.selected ? 1 : 0
                            font.pointSize: 16
                            color: catItem.selected ? tab.m3.inkOnSecondaryContainer : tab.m3.onSurfaceVariant
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 34
                            spacing: 1
                            DText { width: parent.width; text: catItem.label; color: tab.m3.onSurface; font.pointSize: 11 }
                            DText { width: parent.width; text: catItem.eff + " · " + catItem.src; color: tab.m3.onSurfaceVariant; font.pointSize: 9 }
                        }
                    }

                    MouseArea {
                        id: catMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: tab.selectCategory(catItem.catId)
                    }
                }
            }

            Item { width: 1; height: 6 }

            DButton {
                width: sideCol.width
                height: 36
                dash: tab.m3
                icon: "auto_awesome"
                label: "Match theme"
                onClicked: tab.applyChoice(tab.activeCat, "")
            }
            DButton {
                width: sideCol.width
                height: 36
                dash: tab.m3
                icon: "restart_alt"
                label: "Reset all"
                onClicked: tab.resetAll()
            }
        }

        Column {
            width: parent.width - sideCol.width - 14
            height: parent.height
            spacing: 10

            ToolField {
                id: searchField
                width: parent.width
                height: 32
                root: tab.root
                placeholder: "Filter " + tab.activeCat + " options…"
                onTextChanged: {
                    tab.query = text
                    tab.rebuildItems()
                }
            }

            Row {
                visible: tab.activeSizeKey !== ""
                width: parent.width
                spacing: 6

                DText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Size:"
                    color: tab.m3.onSurfaceVariant
                    font.pointSize: 11
                }
                Repeater {
                    model: sizesModel
                    delegate: DButton {
                        id: szBtn
                        required property string val
                        dash: tab.m3
                        height: 28
                        label: szBtn.val
                        checked: tab.activeSizeVal === szBtn.val
                        onClicked: tab.applyChoice(tab.activeSizeKey, szBtn.val)
                    }
                }
            }

            ListView {
                id: listView
                width: parent.width
                height: parent.height - searchField.height - (tab.activeSizeKey !== "" ? 48 : 10)
                model: itemsModel
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: optRow
                    required property string val
                    required property string label
                    readonly property bool isCurrent: tab.activeEffective === val

                    width: listView.width
                    height: 38
                    radius: 10
                    color: isCurrent ? tab.m3.primaryContainer : optMa.containsMouse ? tab.m3.surfaceContainerHigh : tab.m3.surfaceContainer

                    DText {
                        anchors { left: parent.left; leftMargin: 14; right: checkIcon.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: optRow.label
                        color: optRow.isCurrent ? tab.m3.inkOnPrimaryContainer : tab.m3.onSurface
                        font.pointSize: 11
                    }
                    IconText {
                        id: checkIcon
                        visible: optRow.isCurrent
                        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        text: "check"
                        font.pointSize: 15
                        color: tab.m3.primary
                    }
                    MouseArea {
                        id: optMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: tab.applyChoice(tab.activeCat, optRow.val)
                    }
                }
            }
        }
    }
}

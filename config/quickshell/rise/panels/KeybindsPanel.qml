pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."
import "../modules"
import "dash"
import "keybinds"

PanelWindow {
    id: panel
    required property Theme root
    property bool open: false

    property string activeCategory: "all"
    property string query: ""
    property string bindsJson: "{}"
    property int totalCount: 0

    screen: root.activePopupScreen
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dots-keybinds"
    WlrLayershell.keyboardFocus: panel.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    M3Palette { id: m3; root: panel.root }

    ListModel { id: catModel }
    ListModel { id: filteredModel }

    function parsePayload(raw) {
        try {
            var data = JSON.parse(raw)
            return data && Array.isArray(data.binds) ? data.binds : []
        } catch (e) {
            return []
        }
    }

    function catLabel(cat) {
        if (cat === "all") return "All"
        return cat.charAt(0).toUpperCase() + cat.slice(1)
    }

    function rebuildCategories(binds) {
        catModel.clear()
        catModel.append({ catId: "all", label: "All" })
        var seen = ({})
        for (var i = 0; i < binds.length; i++) {
            var c = String(binds[i].category ? binds[i].category : "other")
            if (seen[c]) continue
            seen[c] = true
            catModel.append({ catId: c, label: catLabel(c) })
        }
    }

    function matchesBind(item, cat, needle) {
        var c = String(item.category ? item.category : "other")
        if (cat !== "all" && c !== cat) return false
        if (needle === "") return true
        var hay = (String(item.keys) + " " + String(item.title) + " " + c).toLowerCase()
        return hay.indexOf(needle) >= 0
    }

    function appendBindRow(item) {
        filteredModel.append({
            keys: String(item.keys ? item.keys : ""),
            title: String(item.title ? item.title : ""),
            category: String(item.category ? item.category : "other"),
            glyph: String(item.glyph ? item.glyph : ""),
            submap: String(item.submap ? item.submap : "")
        })
    }

    function rebuildFiltered() {
        filteredModel.clear()
        var binds = parsePayload(panel.bindsJson)
        panel.totalCount = binds.length
        var needle = panel.query.trim().toLowerCase()
        for (var i = 0; i < binds.length; i++) {
            if (matchesBind(binds[i], panel.activeCategory, needle)) {
                appendBindRow(binds[i])
            }
        }
    }

    function loadBinds() {
        bindsProc.running = false
        bindsProc.running = true
    }

    function closePanel() {
        if (!panel.open) return
        panel.open = false
        panel.root.closePanel("keybinds")
        panel.closed()
    }

    onOpenChanged: {
        if (open) {
            searchField.input.forceActiveFocus()
            if (panel.totalCount === 0) loadBinds()
        }
    }

    Process {
        id: bindsProc
        stdinEnabled: false
        command: ["python3", "-I", Quickshell.shellDir + "/ext/scripts/keybinds.py", "list"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                panel.bindsJson = this.text
                var binds = panel.parsePayload(this.text)
                panel.rebuildCategories(binds)
                panel.rebuildFiltered()
            }
        }
    }

    property real reveal: open ? 1 : 0
    Behavior on reveal {
        Anim { kind: panel.open ? "spatial" : "exit" }
    }
    visible: reveal > 0.001

    MouseArea {
        anchors.fill: parent
        onClicked: panel.closePanel()
    }

    FrameCard { root: panel.root; card: card; reveal: panel.reveal; edge: "bar" }

    Rectangle {
        id: card
        width: Math.min(820, parent.width - 48)
        height: Math.min(600, parent.height - 110)
        x: Math.round((parent.width - width) / 2)
        y: panel.root.barPosition === "bottom" ? parent.height - height - 35 : 35
        radius: panel.reveal > 0.001 ? panel.root.panelRadius : 0
        color: m3.sheet
        border.color: panel.root.pillBorder
        border.width: panel.root.frameCardBorderW
        clip: true
        opacity: panel.reveal
        transform: Translate { y: (panel.root.barPosition === "bottom" ? 1 : -1) * (1 - panel.reveal) * 28 }
        focus: panel.open

        PillShadow { theme: panel.root; visible: panel.root.styleShadow && !panel.root.frameOn }

        Keys.onPressed: function(ev) {
            if (ev.key === Qt.Key_Escape) {
                panel.closePanel()
                ev.accepted = true
            }
        }

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            Item {
                id: headerBar
                width: parent.width
                height: 36

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    DText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Keybinds"
                        color: m3.onSurface
                        font.pointSize: 20
                        font.weight: Font.Medium
                    }
                    UiText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: filteredModel.count + " / " + panel.totalCount
                        color: m3.onSurfaceVariant
                        font.family: panel.root.mono
                        font.pixelSize: 11
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    DButton {
                        dash: m3
                        height: 32
                        icon: "refresh"
                        onClicked: panel.loadBinds()
                    }
                    DButton {
                        dash: m3
                        height: 32
                        icon: "close"
                        onClicked: panel.closePanel()
                    }
                }
            }

            ToolField {
                id: searchField
                width: parent.width
                height: 34
                root: panel.root
                placeholder: "Search shortcuts or actions…"
                onTextChanged: {
                    panel.query = text
                    panel.rebuildFiltered()
                }
                onEscaped: panel.closePanel()
            }

            Flow {
                id: catFlow
                width: parent.width
                spacing: 6

                Repeater {
                    model: catModel
                    delegate: DButton {
                        id: chip
                        required property string catId
                        required property string label
                        dash: m3
                        height: 30
                        label: chip.label
                        checked: panel.activeCategory === chip.catId
                        onClicked: {
                            panel.activeCategory = chip.catId
                            panel.rebuildFiltered()
                        }
                    }
                }
            }

            Rectangle { width: parent.width; height: 1; color: m3.outlineVariant }

            ListView {
                id: bindList
                width: parent.width
                height: Math.max(0, parent.height - headerBar.height - searchField.height - catFlow.height - 42)
                model: filteredModel
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds

                delegate: BindRow {
                    width: bindList.width
                    root: panel.root
                    m3: m3
                }
            }
        }
    }
}

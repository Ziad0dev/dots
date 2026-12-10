pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."
import "../../modules"
import "../dash"

Flickable {
    id: tab
    required property Theme root
    required property M3Palette m3

    contentWidth: width
    contentHeight: col.implicitHeight + 16
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    ListModel { id: monitorModel }

    ListModel {
        id: opacityModel
        ListElement { label: "50%"; val: 0.50 }
        ListElement { label: "70%"; val: 0.70 }
        ListElement { label: "85%"; val: 0.85 }
        ListElement { label: "94%"; val: 0.94 }
        ListElement { label: "100%"; val: 1.00 }
    }

    ListModel {
        id: accentModel
        ListElement { colorId: "color01"; label: "01" }
        ListElement { colorId: "color02"; label: "02" }
        ListElement { colorId: "color03"; label: "03" }
        ListElement { colorId: "color04"; label: "04" }
        ListElement { colorId: "color05"; label: "05" }
        ListElement { colorId: "color06"; label: "06" }
        ListElement { colorId: "color07"; label: "07" }
        ListElement { colorId: "foreground"; label: "FG" }
        ListElement { colorId: "border"; label: "Edge" }
    }

    function rebuildMonitors() {
        monitorModel.clear()
        var screens = Quickshell.screens
        for (var i = 0; i < screens.length; i++) {
            monitorModel.append({ monId: screens[i].name, label: screens[i].name })
        }
        monitorModel.append({ monId: "all", label: "All" })
    }

    function stepOpacity(delta) {
        var next = Math.round((tab.root.barOpacity + delta) * 100) / 100
        tab.root.barOpacity = Math.max(0.2, Math.min(1.0, next))
    }

    Component.onCompleted: rebuildMonitors()

    Column {
        id: col
        width: tab.width
        spacing: 14

        DText { leftPadding: 10; text: "Placement"; color: tab.m3.primary; font.pointSize: 11; font.weight: Font.Medium }

        Rectangle {
            width: col.width
            height: placementCol.implicitHeight
            radius: 18
            color: tab.m3.surfaceContainer
            clip: true

            Column {
                id: placementCol
                width: parent.width

                Item {
                    width: parent.width
                    height: 60

                    Column {
                        anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        DText { text: "Position"; color: tab.m3.onSurface; font.pointSize: 12 }
                        DText { text: "Screen edge where the bar sits"; color: tab.m3.onSurfaceVariant; font.pointSize: 10 }
                    }

                    Row {
                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        DButton { dash: tab.m3; height: 32; label: "Top"; checked: tab.root.barPosition === "top"; onClicked: tab.root.barPosition = "top" }
                        DButton { dash: tab.m3; height: 32; label: "Bottom"; checked: tab.root.barPosition === "bottom"; onClicked: tab.root.barPosition = "bottom" }
                    }
                }

                Rectangle { x: 18; width: parent.width - 36; height: 1; color: tab.m3.outlineVariant }

                Item {
                    width: parent.width
                    height: 60

                    Column {
                        anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        DText { text: "Style"; color: tab.m3.onSurface; font.pointSize: 12 }
                        DText { text: "Full Rise bar or single top-centre Island pill"; color: tab.m3.onSurfaceVariant; font.pointSize: 10 }
                    }

                    Row {
                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        DButton { dash: tab.m3; height: 32; label: "Rise"; checked: tab.root.barStyle === "rise"; onClicked: tab.root.barStyle = "rise" }
                        DButton { dash: tab.m3; height: 32; label: "Island"; checked: tab.root.barStyle === "island"; onClicked: tab.root.barStyle = "island" }
                        DButton { dash: tab.m3; height: 32; label: "Dyn. Island"; checked: tab.root.styleDynamicIsland; onClicked: tab.root.styleDynamicIsland = !tab.root.styleDynamicIsland }
                    }
                }

                Rectangle { x: 18; width: parent.width - 36; height: 1; color: tab.m3.outlineVariant }

                Column {
                    width: parent.width
                    padding: 18
                    spacing: 10
                    DText { text: "Monitor"; color: tab.m3.onSurface; font.pointSize: 12 }
                    Flow {
                        width: parent.width - 36
                        spacing: 8
                        Repeater {
                            model: monitorModel
                            delegate: DButton {
                                id: monBtn
                                required property string monId
                                required property string label
                                dash: tab.m3
                                height: 32
                                label: monBtn.label
                                checked: tab.root.barMonitor === monBtn.monId
                                onClicked: tab.root.barMonitor = monBtn.monId
                            }
                        }
                    }
                }
            }
        }

        DText { leftPadding: 10; text: "Appearance"; color: tab.m3.primary; font.pointSize: 11; font.weight: Font.Medium }

        Rectangle {
            width: col.width
            height: lookCol.implicitHeight
            radius: 18
            color: tab.m3.surfaceContainer
            clip: true

            Column {
                id: lookCol
                width: parent.width

                Column {
                    width: parent.width
                    padding: 18
                    spacing: 10

                    Row {
                        width: parent.width - 36
                        spacing: 8
                        DText { anchors.verticalCenter: parent.verticalCenter; text: "Opacity (" + Math.round(tab.root.barOpacity * 100) + "%)"; color: tab.m3.onSurface; font.pointSize: 12 }
                        DButton { dash: tab.m3; height: 28; label: "-"; onClicked: tab.stepOpacity(-0.05) }
                        DButton { dash: tab.m3; height: 28; label: "+"; onClicked: tab.stepOpacity(0.05) }
                    }

                    Flow {
                        width: parent.width - 36
                        spacing: 8
                        Repeater {
                            model: opacityModel
                            delegate: DButton {
                                id: opBtn
                                required property string label
                                required property real val
                                dash: tab.m3
                                height: 30
                                label: opBtn.label
                                checked: Math.abs(tab.root.barOpacity - opBtn.val) < 0.02
                                onClicked: tab.root.barOpacity = opBtn.val
                            }
                        }
                    }
                }

                Rectangle { x: 18; width: parent.width - 36; height: 1; color: tab.m3.outlineVariant }

                Item {
                    width: parent.width
                    height: 60

                    Column {
                        anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        DText { text: "Corner radius"; color: tab.m3.onSurface; font.pointSize: 12 }
                        DText { text: "Current pill radius: " + tab.root.pillRadius + "px"; color: tab.m3.onSurfaceVariant; font.pointSize: 10 }
                    }

                    Row {
                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        DButton { dash: tab.m3; height: 32; label: "Standard"; checked: !tab.root.styleRadiusSmall; onClicked: tab.root.styleRadiusSmall = false }
                        DButton { dash: tab.m3; height: 32; label: "Small"; checked: tab.root.styleRadiusSmall; onClicked: tab.root.styleRadiusSmall = true }
                    }
                }

                Rectangle { x: 18; width: parent.width - 36; height: 1; color: tab.m3.outlineVariant }

                Column {
                    width: parent.width
                    padding: 18
                    spacing: 10
                    DText { text: "Accent color"; color: tab.m3.onSurface; font.pointSize: 12 }
                    Flow {
                        width: parent.width - 36
                        spacing: 8
                        Repeater {
                            model: accentModel
                            delegate: DButton {
                                id: accBtn
                                required property string colorId
                                required property string label
                                dash: tab.m3
                                height: 30
                                label: accBtn.label
                                checked: tab.root.barColor === accBtn.colorId
                                onClicked: tab.root.barColor = accBtn.colorId
                            }
                        }
                    }
                }
            }
        }

        DText { leftPadding: 10; text: "Layout"; color: tab.m3.primary; font.pointSize: 11; font.weight: Font.Medium }

        Rectangle {
            width: col.width
            height: layoutCol.implicitHeight
            radius: 18
            color: tab.m3.surfaceContainer
            clip: true

            Column {
                id: layoutCol
                width: parent.width

                Item {
                    width: parent.width
                    height: 60

                    Column {
                        anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        DText { text: "Unlock bar layout"; color: tab.m3.onSurface; font.pointSize: 12 }
                        DText { text: "Drag widgets on the bar to reorder them"; color: tab.m3.onSurfaceVariant; font.pointSize: 10 }
                    }

                    DSwitch {
                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                        dash: tab.m3
                        checked: tab.root.barUnlocked
                        onToggled: tab.root.barUnlocked = !tab.root.barUnlocked
                    }
                }

                Rectangle { x: 18; width: parent.width - 36; height: 1; color: tab.m3.outlineVariant }

                Item {
                    width: parent.width
                    height: 58

                    DText {
                        anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                        text: "Reset bar order and splits"
                        color: tab.m3.onSurface
                        font.pointSize: 12
                    }
                    DButton {
                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                        dash: tab.m3
                        height: 32
                        icon: "restart_alt"
                        label: "Reset"
                        onClicked: tab.root.resetAllBarLayouts()
                    }
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound

import QtQuick
import "../../modules"

// Tab bar for DashboardPanel: glyph + label per tab, sliding indicator, hairline.
Item {
    id: tabBar
    required property QtObject dash

    height: 5 + tabRow.height + 5 + 3 + 1
    readonly property real tabW: width / dash.tabs.length

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: function (w) { tabBar.dash.stepTab(w.angleDelta.y < 0 ? 1 : -1) }
    }
    Row {
        id: tabRow
        y: 5
        Repeater {
            id: tabRepeater
            model: tabBar.dash.tabs
            delegate: Item {
                id: tabItem
                required property variant modelData
                required property int index
                readonly property bool current: tabBar.dash.tab === modelData.id
                readonly property real contentW: tabSign.implicitWidth + 8 + tabLabel.implicitWidth
                width: tabBar.tabW
                height: tabLabel.implicitHeight
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: parent.height + 10
                    radius: 2
                    color: tabItem.current ? tabBar.dash.blood : tabBar.dash.onSurface
                    opacity: tabMa.pressed ? 0.14 : tabMa.containsMouse ? 0.08 : 0
                    Behavior on opacity { Anim { ms: 120 } }
                }
                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    Glyph {
                        id: tabSign
                        anchors.verticalCenter: parent.verticalCenter
                        text: tabItem.modelData.sign
                        color: tabItem.current ? tabBar.dash.blood : tabBar.dash.onSurfaceVariant
                        Behavior on color { CAnim {} }
                        font.pointSize: 14
                    }
                    GText {
                        id: tabLabel
                        anchors.verticalCenter: parent.verticalCenter
                        text: tabItem.modelData.label
                        color: tabItem.current ? tabBar.dash.bone : tabBar.dash.onSurfaceVariant
                        Behavior on color { CAnim {} }
                        font.pointSize: 16
                    }
                }
                MouseArea {
                    id: tabMa
                    anchors.fill: parent
                    anchors.margins: -5
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tabBar.dash.tab = tabItem.modelData.id
                }
            }
        }
    }
    Item {
        id: indicator
        readonly property Item cur: tabRepeater.itemAt(tabBar.dash.tabIndex)
        width: cur ? cur.contentW : tabBar.tabW
        x: tabBar.dash.tabIndex * tabBar.tabW + (tabBar.tabW - width) / 2
        y: tabRow.y + tabRow.height + 5
        height: 3
        Behavior on x { Anim { kind: "spatial" } }
        Behavior on width { Anim { kind: "spatial" } }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 1
            color: tabBar.dash.blood
        }
        Rectangle {
            anchors.centerIn: parent
            width: 6; height: 6
            rotation: 45
            color: tabBar.dash.blood
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width; height: 1
        color: tabBar.dash.outlineVariant
    }
}

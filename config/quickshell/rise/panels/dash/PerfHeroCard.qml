pragma ComponentBehavior: Bound

import QtQuick
import "../../modules"

// Hero metric card (CPU or GPU) with background history graph, ring, temperature bar, and usage shape.
Rectangle {
    id: hero
    required property QtObject dash
    property string icon
    property string label
    property string sub
    property string sub2
    property real usage: 0        // percent
    property int temp: -1         // °C, -1 = unknown
    property variant history: []
    property color accent

    height: 160
    radius: 2
    color: dash.surfaceContainer
    border.color: dash.outlineVariant; border.width: 1
    clip: true

    Graph {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: parent.height * 0.55
        values: hero.history
        lineColor: hero.accent
        fillAlpha: 0.14
        lineWidth: 1.5
        opacity: 0.55
    }

    Ring {
        id: heroRing
        x: 16; y: 16
        width: 52; height: 52
        thickness: 4
        value: hero.usage / 100
        color: hero.accent
        trackColor: hero.dash.secondaryContainer
        IconText {
            anchors.centerIn: parent
            text: hero.icon
            color: hero.accent
            font.pointSize: 17
        }
    }
    Column {
        anchors.left: heroRing.right; anchors.leftMargin: 14
        anchors.right: usageShape.left; anchors.rightMargin: 8
        anchors.verticalCenter: heroRing.verticalCenter
        spacing: 2
        GText {
            text: hero.label
            color: hero.accent
            font.pointSize: 18
        }
        DText {
            width: parent.width
            text: hero.sub
            color: hero.dash.onSurfaceVariant
            font.pointSize: 10
        }
        DText {
            width: parent.width
            visible: text !== ""
            text: hero.sub2
            color: hero.dash.onSurfaceVariant
            font.pointSize: 10
        }
    }

    Column {
        x: 20
        anchors.bottom: parent.bottom; anchors.bottomMargin: 20
        spacing: 6
        visible: hero.temp >= 0
        Row {
            spacing: 4
            IconText {
                text: hero.temp > 90 ? "thermometer_alert" : "thermometer"
                color: hero.temp > 90 ? hero.dash.error : hero.accent
                fill: 1
                font.pointSize: 17
            }
            DText {
                anchors.verticalCenter: parent.verticalCenter
                text: hero.temp + "°C"
                color: hero.dash.onSurface
                font.pointSize: 14
            }
        }
        Rectangle {
            width: 170; height: 8; radius: 4
            color: hero.dash.secondaryContainer
            Rectangle {
                height: parent.height; radius: 4
                width: Math.max(height, parent.width * Math.min(1, hero.temp / 100))
                color: hero.accent
                Behavior on width { Anim { kind: "size"; ms: 600 } }
            }
        }
    }

    DashShape {
        id: usageShape
        anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.margins: 12
        width: 100; height: 100
        kind: hero.usage >= 80 ? "burst" : hero.usage >= 40 ? "sunny" : "cookie"
        sides: hero.usage >= 80 ? 0 : hero.usage >= 40 ? 0 : 4
        color: hero.dash.secondaryContainer
        DText {
            anchors.centerIn: parent
            text: Math.round(hero.usage) + "%"
            color: hero.accent
            font.pointSize: 22
            font.variableAxes: { "wdth": 60 }
        }
    }
    DText {
        anchors.bottom: usageShape.top; anchors.bottomMargin: 2
        anchors.horizontalCenter: usageShape.horizontalCenter
        text: "Usage"
        color: hero.dash.onSurfaceVariant
        font.pointSize: 10
    }
}

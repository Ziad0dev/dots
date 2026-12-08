pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// Blurred album-art crossfade backdrop with blood wash; pentagram when no cover.
Item {
    id: backdrop
    required property QtObject dash
    required property QtObject root
    required property string artUrl

    clip: true
    property int artSlot: 0
    onArtUrlChanged: {
        artSlot = 1 - artSlot
        if (artSlot === 0) artA.source = artUrl; else artB.source = artUrl
    }
    Component.onCompleted: artA.source = artUrl

    Repeater {
        model: [artA, artB]
        delegate: MultiEffect {
            id: fx
            required property Item modelData
            required property int index
            anchors.fill: parent
            source: modelData
            visible: modelData.status === Image.Ready
            opacity: backdrop.artSlot === index && modelData.status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
            blurEnabled: true
            blur: 1.0
            blurMax: 48
            saturation: -0.35
            brightness: -0.42
            layer.enabled: true
        }
    }
    Image {
        id: artA
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 640
        asynchronous: true
        visible: false
    }
    Image {
        id: artB
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 640
        asynchronous: true
        visible: false
    }
    // no cover: a pentagram in a circle, barely there
    Shape {
        id: pentagram
        readonly property bool noArt: (backdrop.artSlot === 0 ? artA : artB).status !== Image.Ready
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.92; height: width
        opacity: noArt ? 0.16 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 600 } }
        preferredRendererType: Shape.CurveRenderer
        readonly property real r: width / 2
        function star() {
            var pts = []
            for (var k = 0; k <= 5; k++) {
                var a = (-90 + k * 144) * Math.PI / 180
                pts.push(Qt.point(r + r * 0.92 * Math.cos(a), r + r * 0.92 * Math.sin(a)))
            }
            return pts
        }
        ShapePath {
            strokeColor: backdrop.dash.blood
            strokeWidth: 1.5
            fillColor: "transparent"
            joinStyle: ShapePath.MiterJoin
            PathPolyline { path: pentagram.star() }
        }
        ShapePath {
            strokeColor: backdrop.dash.blood
            strokeWidth: 1.5
            fillColor: "transparent"
            PathAngleArc {
                centerX: pentagram.r; centerY: pentagram.r
                radiusX: pentagram.r - 1; radiusY: pentagram.r - 1
                startAngle: 0; sweepAngle: 360
            }
        }
    }
    // a blood wash and a dark fall-off to the right, under the text
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(backdrop.dash.blood.r, backdrop.dash.blood.g, backdrop.dash.blood.b, 0.10)
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(backdrop.root.paper.r, backdrop.root.paper.g, backdrop.root.paper.b, 0.15) }
            GradientStop { position: 0.55; color: Qt.rgba(backdrop.root.paper.r, backdrop.root.paper.g, backdrop.root.paper.b, 0.45) }
            GradientStop { position: 1.0; color: Qt.rgba(backdrop.root.paper.r, backdrop.root.paper.g, backdrop.root.paper.b, 0.7) }
        }
    }
}

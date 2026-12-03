pragma ComponentBehavior: Bound
// After lucid's clock widget (github.com/Sn3akyy1/lucid, MIT), written for rise.
import QtQuick
import QtQuick.Shapes
import qs.ext.colors

// The expressive clock: a scalloped dial (a Material 3 "cookie") on a tonal
// card, round-ended hands, a dot for each hour, and the day on a chip.
// Pure GPU-native Shape + Rectangles (no Canvas texture uploads on minute ticks).
Item {
    id: root

    property date now: new Date()
    readonly property color plate: Colors.withAlpha(Qt.tint(Colors.surface_container_high, Colors.withAlpha(Colors.primary, 0.12)), 0.94)
    readonly property color dial: Qt.tint(Colors.surface_container_highest, Colors.withAlpha(Colors.primary, 0.28))
    readonly property real minutes: now.getHours() * 60 + now.getMinutes()
    readonly property real m: minutes % 60
    readonly property real h12: (minutes / 60) % 12

    implicitWidth: 210
    implicitHeight: 210

    Rectangle {
        anchors.fill: parent
        radius: 36
        color: root.plate
    }

    Item {
        id: face
        anchors.fill: parent
        anchors.margins: 14
        readonly property real c: width / 2
        readonly property real dialR: c - 2

        // The cookie: twelve soft scallops around the rim (computed once)
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillColor: root.dial

                PathPolyline {
                    path: {
                        const c = face.c, R = face.dialR;
                        const pts = [];
                        for (let i = 0; i <= 180; i++) {
                            const a = i * 2 * Math.PI / 180;
                            const r = R * (0.93 + 0.07 * Math.cos(12 * a));
                            pts.push(Qt.point(c + r * Math.cos(a), c + r * Math.sin(a)));
                        }
                        return pts;
                    }
                }
            }
        }

        // A dot per hour, the quarters larger
        Repeater {
            model: 12

            Rectangle {
                required property int index
                readonly property real a: index * Math.PI / 6 - Math.PI / 2
                readonly property real dist: face.dialR * 0.74
                readonly property real dotR: index % 3 === 0 ? 4 : 2.5

                x: face.c + dist * Math.cos(a) - dotR
                y: face.c + dist * Math.sin(a) - dotR
                width: dotR * 2
                height: dotR * 2
                radius: dotR
                color: Colors.withAlpha(Colors.on_surface, index % 3 === 0 ? 0.85 : 0.4)
            }
        }

        // Hour hand
        Rectangle {
            readonly property real len: face.dialR * 0.42
            width: 9
            height: len + 4.5
            radius: 4.5
            x: face.c - width / 2
            y: face.c - len
            color: Colors.on_surface
            transform: Rotation {
                origin.x: 4.5
                origin.y: parent.len
                angle: root.h12 * 30
            }
            antialiasing: true
        }

        // Minute hand
        Rectangle {
            readonly property real len: face.dialR * 0.62
            width: 6
            height: len + 3
            radius: 3
            x: face.c - width / 2
            y: face.c - len
            color: Colors.primary
            transform: Rotation {
                origin.x: 3
                origin.y: parent.len
                angle: root.m * 6
            }
            antialiasing: true
        }

        // Center cap
        Rectangle {
            anchors.centerIn: parent
            width: 12
            height: 12
            radius: 6
            color: Colors.primary
        }
    }

    // the day, on an accent chip under the centre
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 46
        width: day.implicitWidth + 16
        height: 22
        radius: 11
        color: Colors.primary

        Text {
            id: day
            anchors.centerIn: parent
            text: root.now.toLocaleDateString(Qt.locale(), "ddd d")
            font.family: "Google Sans Flex"
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: Colors.on_primary
        }
    }
}

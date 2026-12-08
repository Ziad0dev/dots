pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.services as Services
import qs.ext.components
import qs.ext.colors

Item {
    id: handlesRoot
    anchors.fill: parent

    required property Item editRoot
    required property Item editBox
    required property color resolvedAccent

    // Bezier baseline control points, shown while the curve is on.
    // They sit at 0, 1/3, 2/3, 1 across the widget (screen order —
    // the shader places the curve before applying flip) and drag
    // along the growth axis only. Value = distance from the edge
    // the bars grow from, as a fraction of the bar extent (-1..1).
    // The x follows the shader's skew so each puck sits on the curve.
    Repeater {
        model: Services.CavaWidget.bezierEnabled ? 4 : 0

        Rectangle {
            id: puck
            required property int index

            readonly property int orient: Services.CavaWidget.orientation
            readonly property bool vertical: puck.orient === 2 || puck.orient === 3
            readonly property real t: puck.index / 3
            readonly property real value: [Services.CavaWidget.bezierY0, Services.CavaWidget.bezierY1,
                Services.CavaWidget.bezierY2, Services.CavaWidget.bezierY3][puck.index]
            readonly property real extent: puck.vertical ? handlesRoot.editBox.width : handlesRoot.editBox.height
            readonly property real along: puck.value * puck.extent
            readonly property real centerY: puck.vertical ? puck.t * handlesRoot.editBox.height
                : (puck.orient === 1 ? puck.along : handlesRoot.editBox.height - puck.along)
            readonly property real centerX: (puck.vertical
                ? (puck.orient === 2 ? puck.along : handlesRoot.editBox.width - puck.along)
                : puck.t * handlesRoot.editBox.width) + Services.CavaWidget.skew * puck.centerY

            width: 14
            height: 14
            radius: 7
            x: puck.centerX - width / 2
            y: puck.centerY - height / 2
            color: Colors.background
            border.color: handlesRoot.resolvedAccent
            border.width: 2

            MouseArea {
                id: puckArea
                anchors.fill: parent
                anchors.margins: -4
                cursorShape: puck.vertical ? Qt.SizeHorCursor : Qt.SizeVerCursor
                property real grab: 0
                property real startValue: 0
                // Pointer position along the growth axis, in box space
                // (so it stays correct under the box's rotation).
                function axisPos(mouse) {
                    var p = puckArea.mapToItem(handlesRoot.editBox, mouse.x, mouse.y);
                    return puck.vertical ? p.x : p.y;
                }
                onPressed: mouse => {
                    puckArea.grab = puckArea.axisPos(mouse);
                    puckArea.startValue = puck.value;
                }
                onPositionChanged: mouse => {
                    // Top/left grow along +axis; bottom/right grow against it.
                    var sign = (puck.orient === 1 || puck.orient === 2) ? 1 : -1;
                    var d = (puckArea.axisPos(mouse) - puckArea.grab) / Math.max(1, puck.extent);
                    Services.CavaWidget.setBezierPoint(puck.index, puckArea.startValue + sign * d);
                }
                onReleased: Services.CavaWidget.save()
            }
        }
    }

    // Resize (bottom-right)
    Rectangle {
        width: 18
        height: 18
        radius: 4
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        color: handlesRoot.resolvedAccent
        MouseArea {
            id: resizeArea
            anchors.fill: parent
            cursorShape: Qt.SizeFDiagCursor
            property real grabX: 0
            property real grabY: 0
            property real startW: 0
            property real startH: 0
            onPressed: mouse => {
                var p = resizeArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                resizeArea.grabX = p.x;
                resizeArea.grabY = p.y;
                resizeArea.startW = Services.CavaWidget.boxWidth;
                resizeArea.startH = Services.CavaWidget.boxHeight;
            }
            onPositionChanged: mouse => {
                var p = resizeArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                Services.CavaWidget.boxWidth = Math.max(60, Math.round(resizeArea.startW + (p.x - resizeArea.grabX)));
                Services.CavaWidget.boxHeight = Math.max(30, Math.round(resizeArea.startH + (p.y - resizeArea.grabY)));
            }
            onReleased: Services.CavaWidget.save()
        }
    }

    // Skew (top-right, drag horizontally)
    Rectangle {
        width: 18
        height: 18
        radius: 9
        anchors.right: parent.right
        anchors.top: parent.top
        color: Colors.tertiary
        MouseArea {
            id: skewArea
            anchors.fill: parent
            cursorShape: Qt.SizeHorCursor
            property real grabX: 0
            property real startSkew: 0
            onPressed: mouse => {
                var p = skewArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                skewArea.grabX = p.x;
                skewArea.startSkew = Services.CavaWidget.skew;
            }
            onPositionChanged: mouse => {
                var p = skewArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                var d = (p.x - skewArea.grabX) / Math.max(1, Services.CavaWidget.boxHeight);
                Services.CavaWidget.skew = Math.max(-0.8, Math.min(0.8, skewArea.startSkew + d));
            }
            onReleased: Services.CavaWidget.save()
        }
    }

    // Rotate (bottom-left, drag around the box centre)
    Rectangle {
        width: 18
        height: 18
        radius: 9
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        color: Colors.secondary

        StyledText {
            anchors.centerIn: parent
            text: "↻"
            color: Colors.background
            font.pixelSize: 12
        }

        MouseArea {
            id: rotateArea
            anchors.fill: parent
            cursorShape: Qt.CrossCursor
            property real startPointerAngle: 0
            property real startRotation: 0
            // Box centre is rotation-invariant: it stays put in
            // editRoot space no matter the current angle.
            function pointerAngle(mouse) {
                var p = rotateArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                var cx = Services.CavaWidget.posX + Services.CavaWidget.boxWidth / 2;
                var cy = Services.CavaWidget.posY + Services.CavaWidget.boxHeight / 2;
                return Math.atan2(p.y - cy, p.x - cx) * 180 / Math.PI;
            }
            onPressed: mouse => {
                rotateArea.startPointerAngle = rotateArea.pointerAngle(mouse);
                rotateArea.startRotation = Services.CavaWidget.rotation;
            }
            onPositionChanged: mouse => {
                var delta = rotateArea.pointerAngle(mouse) - rotateArea.startPointerAngle;
                var a = rotateArea.startRotation + delta;
                // Normalise to (-180, 180]; snap near 15° steps for tidy angles.
                a = ((a % 360) + 540) % 360 - 180;
                var snapped = Math.round(a / 15) * 15;
                if (Math.abs(a - snapped) < 3)
                    a = snapped;
                Services.CavaWidget.rotation = Math.round(a);
            }
            onReleased: Services.CavaWidget.save()
        }
    }

    // 3D tilt (top-left): drag horizontally to yaw (turn like a
    // door), vertically to pitch. mapToItem→editRoot gives the true
    // pointer position, so it's stable under the box's own tilt.
    Rectangle {
        width: 18
        height: 18
        radius: 4
        anchors.left: parent.left
        anchors.top: parent.top
        color: Colors.primary

        StyledText {
            anchors.centerIn: parent
            text: "◈"
            color: Colors.background
            font.pixelSize: 11
        }

        MouseArea {
            id: tiltArea
            anchors.fill: parent
            cursorShape: Qt.SizeAllCursor
            property real grabX: 0
            property real grabY: 0
            property real startTiltX: 0
            property real startTiltY: 0
            onPressed: mouse => {
                var p = tiltArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                tiltArea.grabX = p.x;
                tiltArea.grabY = p.y;
                tiltArea.startTiltX = Services.CavaWidget.tiltX;
                tiltArea.startTiltY = Services.CavaWidget.tiltY;
            }
            onPositionChanged: mouse => {
                var p = tiltArea.mapToItem(handlesRoot.editRoot, mouse.x, mouse.y);
                var yaw = tiltArea.startTiltY + (p.x - tiltArea.grabX) * 0.6;
                var pitch = tiltArea.startTiltX - (p.y - tiltArea.grabY) * 0.6;
                Services.CavaWidget.tiltY = Math.round(Math.max(-180, Math.min(180, yaw)));
                Services.CavaWidget.tiltX = Math.round(Math.max(-180, Math.min(180, pitch)));
            }
            onReleased: Services.CavaWidget.save()
        }
    }
}

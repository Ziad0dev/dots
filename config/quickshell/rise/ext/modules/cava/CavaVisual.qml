pragma ComponentBehavior: Bound
import QtQuick
import qs.ext.services as Services
import qs.ext.components

// Just the skewed spectrum, no interaction. Used by both display and edit windows.
// Rotation is applied by the caller so it never double-applies.
Item {
    id: visRoot

    required property color accentColor

    CavaShader {
        anchors.fill: parent
        accentColor: visRoot.accentColor
        orientation: Services.CavaWidget.orientation
        style: Services.CavaWidget.style
        flip: Services.CavaWidget.flip
        bezierEnabled: Services.CavaWidget.bezierEnabled
        bezierFit: Services.CavaWidget.bezierFit
        bezierY0: Services.CavaWidget.bezierY0
        bezierY1: Services.CavaWidget.bezierY1
        bezierY2: Services.CavaWidget.bezierY2
        bezierY3: Services.CavaWidget.bezierY3
        transform: Matrix4x4 {
            matrix: Qt.matrix4x4(1, Services.CavaWidget.skew, 0, 0,
                                 0, 1, 0, 0,
                                 0, 0, 1, 0,
                                 0, 0, 0, 1)
        }
    }
}

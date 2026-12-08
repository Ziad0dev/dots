pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/components/Popout.qml), GPL-3.0-or-later.
import QtQuick
import qs.ext.colors

Item {
    id: root

    property int alignment: 0
    property int radius: 50
    property color color: Colors.background

    default property alias content: contentWrapper.data

    // Keeps the content inside the bubble while it grows/shrinks. This used to
    // be a 16x MSAA layer (twice, nested with BubbleShape's), which reallocated
    // two multisampled offscreen buffers on every frame of an open/close
    // animation. A clip is just a scissor rect; the shape antialiases itself.
    clip: true

    readonly property real _halfW: root.width * 0.5
    readonly property real _halfH: root.height * 0.5
    readonly property real _thirdH: root.height / 3
    readonly property real _r: root.radius
    readonly property real _r2: root.radius * 2
    readonly property real _clampedRW: Math.min(root._r, root._halfW)
    readonly property real _clampedRH: Math.min(root._r, root._halfH)
    readonly property real _clampedRH3: Math.min(root._r, root._thirdH)

    PopoutEdgeShapes {
        id: edgeShapes
        host: root
    }

    PopoutCornerShapes {
        id: cornerShapes
        host: root
    }

    Loader {
        anchors.fill: parent
        asynchronous: true

        sourceComponent: {
            const shapes = [
                edgeShapes.attachedTop,
                cornerShapes.attachedTopRight,
                edgeShapes.attachedRight,
                cornerShapes.attachedBottomRight,
                edgeShapes.attachedBottom,
                cornerShapes.attachedBottomLeft,
                edgeShapes.attachedLeft,
                cornerShapes.attachedTopLeft,
            ];
            return root.alignment >= 0 && root.alignment < 8 ? shapes[root.alignment] : null;
        }
    }

    Item {
        id: contentWrapper
        anchors.fill: parent
        anchors.margins: root.radius
    }
}

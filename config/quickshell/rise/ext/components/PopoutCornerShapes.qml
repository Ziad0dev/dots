pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

QtObject {
    id: shapes

    required property Popout host

    readonly property Component attachedTopRight: Component {
        PopoutBubbleShape {
            id: topRightShape
            fillColor: shapes.host.color
            PathMove {
                x: 0
                y: 0
            }
            PathArc {
                x: shapes.host._r
                y: shapes.host._clampedRH3
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
            }
            PathLine {
                x: shapes.host._r
                y: Math.max(topRightShape.height - shapes.host._r2, shapes.host._thirdH)
            }
            PathArc {
                x: shapes.host._r2
                y: Math.max(topRightShape.height - shapes.host._r, 2 * shapes.host._thirdH)
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: topRightShape.width - shapes.host._r
                y: Math.max(topRightShape.height - shapes.host._r, 2 * shapes.host._thirdH)
            }
            PathArc {
                x: topRightShape.width
                y: topRightShape.height
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
            }
            PathLine {
                x: topRightShape.width
                y: 0
            }
            PathLine {
                x: 0
                y: 0
            }
        }
    }

    readonly property Component attachedBottomRight: Component {
        PopoutBubbleShape {
            id: bottomRightShape
            fillColor: shapes.host.color
            PathMove {
                x: 0
                y: bottomRightShape.height
            }
            PathArc {
                x: shapes.host._r
                y: Math.max(bottomRightShape.height - shapes.host._r, 2 * shapes.host._thirdH)
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: shapes.host._r
                y: shapes.host._r2
            }
            PathArc {
                x: shapes.host._r2
                y: shapes.host._r
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
            }
            PathLine {
                x: bottomRightShape.width - shapes.host._r
                y: shapes.host._r
            }
            PathArc {
                x: bottomRightShape.width
                y: 0
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: bottomRightShape.width
                y: bottomRightShape.height
            }
            PathLine {
                x: 0
                y: bottomRightShape.height
            }
        }
    }

    readonly property Component attachedBottomLeft: Component {
        PopoutBubbleShape {
            id: bottomLeftShape
            fillColor: shapes.host.color
            PathMove {
                x: bottomLeftShape.width
                y: bottomLeftShape.height
            }
            PathArc {
                x: bottomLeftShape.width - shapes.host._r
                y: Math.max(bottomLeftShape.height - shapes.host._r, 2 * shapes.host._thirdH)
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
            }
            PathLine {
                x: bottomLeftShape.width - shapes.host._r
                y: shapes.host._r2
            }
            PathArc {
                x: bottomLeftShape.width - shapes.host._r2
                y: shapes.host._r
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: shapes.host._r
                y: shapes.host._r
            }
            PathArc {
                x: 0
                y: 0
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
            }
            PathLine {
                x: 0
                y: bottomLeftShape.height
            }
            PathLine {
                x: bottomLeftShape.width
                y: bottomLeftShape.height
            }
        }
    }

    readonly property Component attachedTopLeft: Component {
        PopoutBubbleShape {
            id: topLeftShape
            fillColor: shapes.host.color
            PathMove {
                x: topLeftShape.width
                y: 0
            }
            PathArc {
                x: topLeftShape.width - shapes.host._r
                y: shapes.host._clampedRH3
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: topLeftShape.width - shapes.host._r
                y: Math.max(topLeftShape.height - shapes.host._r2, shapes.host._thirdH)
            }
            PathArc {
                x: topLeftShape.width - shapes.host._r2
                y: Math.max(topLeftShape.height - shapes.host._r, 2 * shapes.host._thirdH)
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
            }
            PathLine {
                x: shapes.host._r
                y: Math.max(topLeftShape.height - shapes.host._r, 2 * shapes.host._thirdH)
            }
            PathArc {
                x: 0
                y: topLeftShape.height
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH3
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: 0
                y: 0
            }
            PathLine {
                x: topLeftShape.width
                y: 0
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

QtObject {
    id: shapes

    required property Popout host

    readonly property Component attachedTop: Component {
        PopoutBubbleShape {
            id: topShape
            fillColor: shapes.host.color
            PathMove {
                x: 0
                y: 0
            }
            PathArc {
                x: shapes.host._r
                y: shapes.host._clampedRH
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
            }
            PathLine {
                x: shapes.host._r
                y: Math.max(topShape.height - shapes.host._r, shapes.host._halfH)
            }
            PathArc {
                x: shapes.host._r2
                y: topShape.height
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: topShape.width - shapes.host._r2
                y: topShape.height
            }
            PathArc {
                x: topShape.width - shapes.host._r
                y: Math.max(topShape.height - shapes.host._r, shapes.host._halfH)
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: topShape.width - shapes.host._r
                y: shapes.host._clampedRH
            }
            PathArc {
                x: topShape.width
                y: 0
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
            }
            PathLine {
                x: 0
                y: 0
            }
        }
    }

    readonly property Component attachedRight: Component {
        PopoutBubbleShape {
            id: rightShape
            fillColor: shapes.host.color
            PathMove {
                x: rightShape.width
                y: rightShape.height
            }
            PathArc {
                x: Math.max(rightShape.width - shapes.host._r, shapes.host._halfW)
                y: rightShape.height - shapes.host._r
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: shapes.host._clampedRW
                y: rightShape.height - shapes.host._r
            }
            PathArc {
                x: 0
                y: rightShape.height - shapes.host._r2
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
            }
            PathLine {
                x: 0
                y: shapes.host._r2
            }
            PathArc {
                x: shapes.host._clampedRW
                y: shapes.host._r
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
            }
            PathLine {
                x: Math.max(rightShape.width - shapes.host._r, shapes.host._halfW)
                y: shapes.host._r
            }
            PathArc {
                x: rightShape.width
                y: 0
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: rightShape.width
                y: rightShape.height
            }
        }
    }

    readonly property Component attachedBottom: Component {
        PopoutBubbleShape {
            id: bottomShape
            fillColor: shapes.host.color
            PathMove {
                x: 0
                y: bottomShape.height
            }
            PathArc {
                x: shapes.host._r
                y: Math.max(bottomShape.height - shapes.host._r, shapes.host._halfH)
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: shapes.host._r
                y: shapes.host._clampedRH
            }
            PathArc {
                x: shapes.host._r2
                y: 0
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
            }
            PathLine {
                x: bottomShape.width - shapes.host._r2
                y: 0
            }
            PathArc {
                x: bottomShape.width - shapes.host._r
                y: shapes.host._clampedRH
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
            }
            PathLine {
                x: bottomShape.width - shapes.host._r
                y: Math.max(bottomShape.height - shapes.host._r, shapes.host._halfH)
            }
            PathArc {
                x: bottomShape.width
                y: bottomShape.height
                radiusX: shapes.host._r
                radiusY: shapes.host._clampedRH
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: 0
                y: bottomShape.height
            }
        }
    }

    readonly property Component attachedLeft: Component {
        PopoutBubbleShape {
            id: leftShape
            fillColor: shapes.host.color
            PathMove {
                x: 0
                y: 0
            }
            PathArc {
                x: shapes.host._clampedRW
                y: shapes.host._r
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: Math.max(leftShape.width - shapes.host._r, shapes.host._halfW)
                y: shapes.host._r
            }
            PathArc {
                x: leftShape.width
                y: shapes.host._r2
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
            }
            PathLine {
                x: leftShape.width
                y: leftShape.height - shapes.host._r2
            }
            PathArc {
                x: Math.max(leftShape.width - shapes.host._r, shapes.host._halfW)
                y: leftShape.height - shapes.host._r
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
            }
            PathLine {
                x: shapes.host._clampedRW
                y: leftShape.height - shapes.host._r
            }
            PathArc {
                x: 0
                y: leftShape.height
                radiusX: shapes.host._clampedRW
                radiusY: shapes.host._r
                direction: PathArc.Counterclockwise
            }
            PathLine {
                x: 0
                y: 0
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.ext.colors

Shape {
    id: shapeRoot
    anchors.fill: parent
    // The curve renderer antialiases edges in its shader, so no MSAA
    // layer is needed for smooth corners.
    preferredRendererType: Shape.CurveRenderer

    property color fillColor: Colors.background
    default property alias pathElements: shapePath.pathElements

    ShapePath {
        id: shapePath
        fillColor: shapeRoot.fillColor
        // This outline thing still isn't ready yet.. [very unstable like rendering issues].
        strokeColor: Colors.background
        strokeWidth: -1
        joinStyle: ShapePath.RoundJoin
        capStyle: ShapePath.RoundCap
    }
}

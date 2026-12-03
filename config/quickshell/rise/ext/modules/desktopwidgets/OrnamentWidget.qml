pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.ext.colors
import qs.ext.services as Services

// A small moving ornament for the desktop (after Ryoku's decors, drawn here
// rather than shipped as pictures): an orbit, a Newton's cradle, a turning
// wireframe cube or a wave, in the desktop theme's accent and ink. No frame.
// Right-click for the next one; the choice is kept in
// ~/.local/state/dots/shell/ornament. Rendered with GPU-native Shapes and
// Rectangles (no Canvas texture uploads) and paused while windows cover the
// desktop.
Item {
    id: root

    readonly property var kinds: ["orbit", "cradle", "cube", "wave"]
    property string kind: "orbit"
    property string themeId: Services.DesktopTheme.enabled ? Services.DesktopTheme.theme : ""
    // in the widgets panel's live layout (WidgetPreview): animate regardless
    property bool preview: false
    // on the desktop: WidgetWindow unmaps while windows cover it, but this
    // item stays `visible`, so the timer follows the same test
    readonly property bool shown: visible && (preview || !Services.Hyprland.covered(Services.DesktopWidgets.screen))
    readonly property color accent: WidgetStyle.accent(themeId)
    readonly property color ink: WidgetStyle.ink(themeId)
    property real t: 0

    implicitWidth: 180
    implicitHeight: 180

    FileView {
        id: state
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/dots/shell/ornament"
        printErrors: false
        onLoaded: {
            const k = text().trim();
            if (root.kinds.indexOf(k) >= 0)
                root.kind = k;
        }
    }

    Timer {
        interval: 33
        running: root.shown
        repeat: true
        onTriggered: root.t += 0.033
    }

    // Only instantiate the active ornament so the other three cost zero scene-graph items.
    Loader {
        anchors.fill: parent
        sourceComponent: root.kind === "orbit" ? orbitComp
                       : root.kind === "cradle" ? cradleComp
                       : root.kind === "cube" ? cubeComp
                       : waveComp
    }

    Component {
        id: orbitComp

        Item {
            anchors.fill: parent

            // Core
            Rectangle {
                anchors.centerIn: parent
                width: 18
                height: 18
                radius: 9
                color: root.accent
            }

            // Three tilted rings, each with its orbiting moon
            Repeater {
                model: 3

                Item {
                    id: ring
                    required property int index
                    readonly property real rx: 70 - index * 12
                    readonly property real ry: 22 + index * 6
                    readonly property real ang: root.t * (0.9 + index * 0.35) + index * 2
                    readonly property real moonR: 4 - index * 0.6

                    anchors.centerIn: parent
                    width: rx * 2
                    height: ry * 2
                    rotation: index * 60

                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer

                        ShapePath {
                            strokeWidth: 1
                            strokeColor: Colors.withAlpha(root.ink, 0.35)
                            fillColor: "transparent"

                            PathAngleArc {
                                centerX: ring.rx
                                centerY: ring.ry
                                radiusX: ring.rx
                                radiusY: ring.ry
                                startAngle: 0
                                sweepAngle: 360
                            }
                        }
                    }

                    Rectangle {
                        width: ring.moonR * 2
                        height: ring.moonR * 2
                        radius: ring.moonR
                        x: ring.rx + Math.cos(ring.ang) * ring.rx - ring.moonR
                        y: ring.ry + Math.sin(ring.ang) * ring.ry - ring.moonR
                        color: ring.index === 0 ? root.accent : root.ink
                    }
                }
            }
        }
    }

    Component {
        id: cradleComp

        Item {
            id: cradle
            anchors.fill: parent

            readonly property int n: 5
            readonly property real r: 11
            readonly property real len: 90
            readonly property real topY: 28
            readonly property real gap: r * 2
            readonly property real x0: width / 2 - (n - 1) * gap / 2
            readonly property real s: Math.sin(root.t * 3.2)
            readonly property real swing: 0.55 * Math.abs(s)

            // Top bar
            Rectangle {
                x: cradle.x0 - 24
                y: cradle.topY - 1
                width: (cradle.n - 1) * cradle.gap + 48
                height: 2
                radius: 1
                color: Colors.withAlpha(root.ink, 0.5)
            }

            // Five pendulums
            Repeater {
                model: cradle.n

                Item {
                    id: pend
                    required property int index
                    readonly property real ang: (index === 0 && cradle.s < 0) ? -cradle.swing
                                              : (index === cradle.n - 1 && cradle.s > 0) ? cradle.swing
                                              : 0
                    readonly property real px: cradle.x0 + index * cradle.gap
                    readonly property real bx: px + Math.sin(ang) * cradle.len
                    readonly property real by: cradle.topY + Math.cos(ang) * cradle.len

                    // String rotated around pivot
                    Rectangle {
                        x: pend.px - 0.5
                        y: cradle.topY
                        width: 1
                        height: cradle.len
                        color: Colors.withAlpha(root.ink, 0.4)
                        transformOrigin: Item.Top
                        rotation: -pend.ang * 180 / Math.PI
                    }

                    // Ball
                    Rectangle {
                        x: pend.bx - cradle.r
                        y: pend.by - cradle.r
                        width: cradle.r * 2
                        height: cradle.r * 2
                        radius: cradle.r
                        color: (pend.index === 0 || pend.index === cradle.n - 1) ? root.accent : root.ink
                    }
                }
            }
        }
    }

    Component {
        id: cubeComp

        Item {
            id: cube
            anchors.fill: parent

            readonly property var edges: [
                [0, 1], [1, 3], [3, 2], [2, 0],
                [4, 5], [5, 7], [7, 6], [6, 4],
                [0, 4], [1, 5], [2, 6], [3, 7]
            ]
            readonly property var pts: {
                const cx = width / 2, cy = height / 2;
                const ay = root.t * 0.7, ax = root.t * 0.45, s = 38;
                const cay = Math.cos(ay), say = Math.sin(ay);
                const cax = Math.cos(ax), sax = Math.sin(ax);
                const out = [];
                for (let i = 0; i < 8; i++) {
                    const vx = (i & 1) ? 1 : -1;
                    const vy = (i & 2) ? 1 : -1;
                    const vz = (i & 4) ? 1 : -1;
                    const x = vx * cay - vz * say;
                    const z0 = vx * say + vz * cay;
                    const y = vy * cax - z0 * sax;
                    const z = vy * sax + z0 * cax;
                    const k = 4.5 / (4.5 + z);
                    out.push([cx + x * s * k, cy + y * s * k, z]);
                }
                return out;
            }

            Repeater {
                model: cube.edges.length

                Rectangle {
                    required property int index
                    readonly property var e: cube.edges[index]
                    readonly property var a: cube.pts[e[0]]
                    readonly property var b: cube.pts[e[1]]
                    readonly property real dx: b[0] - a[0]
                    readonly property real dy: b[1] - a[1]
                    readonly property bool near: (a[2] + b[2]) < 0
                    readonly property real thickness: near ? 2 : 1

                    x: a[0]
                    y: a[1] - thickness / 2
                    width: Math.hypot(dx, dy)
                    height: thickness
                    radius: thickness / 2
                    color: near ? root.accent : Colors.withAlpha(root.ink, 0.35)
                    transformOrigin: Item.Left
                    rotation: Math.atan2(dy, dx) * 180 / Math.PI
                    antialiasing: true
                }
            }
        }
    }

    Component {
        id: waveComp

        Item {
            id: wave
            anchors.fill: parent
            readonly property int cols: 15

            Repeater {
                model: wave.cols * 3

                Rectangle {
                    required property int index
                    readonly property int i: Math.floor(index / 3)
                    readonly property int j: index % 3
                    readonly property real phase: i * 0.55 - root.t * 2.4 + j * 0.9
                    readonly property real s: Math.sin(phase)
                    readonly property real crest: 0.5 + 0.5 * s
                    readonly property real r: 2.5 + crest * 1.5
                    readonly property real cx: 14 + i * (wave.width - 28) / (wave.cols - 1)
                    readonly property real cy: wave.height / 2 + s * (26 - j * 6) + (j - 1) * 22

                    x: cx - r
                    y: cy - r
                    width: r * 2
                    height: r * 2
                    radius: r
                    color: j === 1 ? root.accent : root.ink
                    opacity: j === 1 ? (0.4 + 0.6 * crest) : (0.2 + 0.4 * crest)
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: {
            root.kind = root.kinds[(root.kinds.indexOf(root.kind) + 1) % root.kinds.length];
            state.setText(root.kind + "\n");
        }
    }
}

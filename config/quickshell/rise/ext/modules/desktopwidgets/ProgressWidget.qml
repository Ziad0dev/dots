pragma ComponentBehavior: Bound
// After lucid's progress widget (github.com/Sn3akyy1/lucid, MIT), written for rise.
import QtQuick
import QtQuick.Shapes
import qs.ext.colors
import qs.ext.services as Services

// How much of the day, the week, the month and the year has gone, as rings.
// Worked out once a minute while on screen: nothing on it moves faster than that.
WidgetFrame {
    id: root

    property date now: new Date()
    readonly property int firstDay: Qt.locale().firstDayOfWeek % 7
    readonly property bool shown: visible && !Services.Hyprland.covered(Services.DesktopWidgets.screen)
    readonly property var values: {
        const n = now;
        const day = (n.getHours() * 3600 + n.getMinutes() * 60 + n.getSeconds()) / 86400;
        const week = (((n.getDay() - firstDay + 7) % 7) + day) / 7;
        const inMonth = new Date(n.getFullYear(), n.getMonth() + 1, 0).getDate();
        const month = (n.getDate() - 1 + day) / inMonth;
        const start = new Date(n.getFullYear(), 0, 1);
        const inYear = (new Date(n.getFullYear() + 1, 0, 1) - start) / 86400000;
        const year = ((n - start) / 86400000) / inYear;
        return { Day: day, Week: week, Month: month, Year: year };
    }

    themeId: Services.DesktopTheme.enabled ? Services.DesktopTheme.theme : ""
    title: WidgetStyle.word("progress", themeId)
    seal: "時"

    function wavePoints(c, r, value) {
        const end = 2 * Math.PI * Math.max(0.005, value);
        const pts = [];
        for (let t = 0; t <= end; t += 0.04) {
            const rr = r + 1.8 * Math.sin(t * 14);
            const a = t - Math.PI / 2;
            pts.push(Qt.point(c + rr * Math.cos(a), c + rr * Math.sin(a)));
        }
        const rrEnd = r + 1.8 * Math.sin(end * 14);
        const aEnd = end - Math.PI / 2;
        pts.push(Qt.point(c + rrEnd * Math.cos(aEnd), c + rrEnd * Math.sin(aEnd)));
        return pts;
    }

    Timer {
        interval: 60 * 1000
        running: root.shown
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    // Static 4-item model so ring delegates are built once instead of recreated every minute.
    Row {
        spacing: 14

        Repeater {
            model: ["Day", "Week", "Month", "Year"]

            Column {
                id: ring
                required property string modelData
                readonly property real value: root.values[modelData] ?? 0
                spacing: 4

                Item {
                    width: 62
                    height: 62

                    Shape {
                        id: arc
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        asynchronous: true
                        readonly property real c: width / 2
                        readonly property real r: c - 5
                        readonly property bool wavy: root.st.frame === "tonal"

                        // Background track
                        ShapePath {
                            strokeWidth: 6
                            strokeColor: Colors.withAlpha(root.ink, 0.12)
                            fillColor: "transparent"

                            PathAngleArc {
                                centerX: arc.c
                                centerY: arc.c
                                radiusX: arc.r
                                radiusY: arc.r
                                startAngle: 0
                                sweepAngle: 360
                            }
                        }

                        // Standard smooth progress arc
                        ShapePath {
                            strokeWidth: arc.wavy ? -1 : 6
                            strokeColor: arc.wavy ? "transparent" : root.accent
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap

                            PathAngleArc {
                                centerX: arc.c
                                centerY: arc.c
                                radiusX: arc.r
                                radiusY: arc.r
                                startAngle: -90
                                sweepAngle: 360 * Math.max(0.005, ring.value)
                            }
                        }

                        // Expressive tonal look: the elapsed part as a wave
                        ShapePath {
                            strokeWidth: arc.wavy ? 6 : -1
                            strokeColor: arc.wavy ? root.accent : "transparent"
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin

                            PathPolyline {
                                path: arc.wavy ? root.wavePoints(arc.c, arc.r, ring.value) : []
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: Math.floor(ring.value * 100) + "%"
                        font.family: root.st.mono
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: root.ink
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: WidgetStyle.label(ring.modelData, root.st)
                    font.family: root.st.font
                    font.pixelSize: 12
                    font.capitalization: WidgetStyle.caps(root.st)
                    color: Colors.withAlpha(root.ink, 0.7)
                }
            }
        }
    }
}

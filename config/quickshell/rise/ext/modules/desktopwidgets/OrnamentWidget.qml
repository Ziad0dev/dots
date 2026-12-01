pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.ext.services as Services

// A small moving ornament for the desktop (after Ryoku's decors, drawn here
// rather than shipped as pictures): an orbit, a Newton's cradle, a turning
// wireframe cube or a wave, in the desktop theme's accent and ink. No frame.
// Right-click for the next one; the choice is kept in
// ~/.local/state/dots/shell/ornament. It draws only while it's on screen
// (not while windows cover the desktop), at 30 frames a second.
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
        onTriggered: {
            root.t += 0.033;
            canvas.requestPaint();
        }
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        function rgba(c, a) {
            return Qt.rgba(c.r, c.g, c.b, a);
        }

        onPaint: {
            const ctx = getContext("2d");
            const w = width, h = height, cx = w / 2, cy = h / 2, t = root.t;
            ctx.reset();
            ctx.lineCap = "round";

            if (root.kind === "orbit") {
                // three tilted rings round a core, each with its moon
                ctx.fillStyle = root.accent;
                ctx.beginPath(); ctx.arc(cx, cy, 9, 0, Math.PI * 2); ctx.fill();
                for (let i = 0; i < 3; i++) {
                    const tilt = i * Math.PI / 3, rx = 70 - i * 12, ry = 22 + i * 6;
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(tilt);
                    ctx.strokeStyle = canvas.rgba(root.ink, 0.35);
                    ctx.lineWidth = 1;
                    ctx.beginPath(); ctx.ellipse(-rx, -ry, rx * 2, ry * 2); ctx.stroke();
                    const a = t * (0.9 + i * 0.35) + i * 2;
                    ctx.fillStyle = i === 0 ? root.accent : root.ink;
                    ctx.beginPath(); ctx.arc(Math.cos(a) * rx, Math.sin(a) * ry, 4 - i * 0.6, 0, Math.PI * 2); ctx.fill();
                    ctx.restore();
                }
            } else if (root.kind === "cradle") {
                // five balls; the end ones take turns swinging out
                const n = 5, r = 11, len = 90, top = 28, gap = r * 2;
                const x0 = cx - (n - 1) * gap / 2;
                const s = Math.sin(t * 3.2), swing = 0.55 * Math.abs(s);
                ctx.strokeStyle = canvas.rgba(root.ink, 0.5);
                ctx.lineWidth = 2;
                ctx.beginPath(); ctx.moveTo(x0 - 24, top); ctx.lineTo(x0 + (n - 1) * gap + 24, top); ctx.stroke();
                for (let i = 0; i < n; i++) {
                    let ang = 0;
                    if (i === 0 && s < 0) ang = -swing;
                    if (i === n - 1 && s > 0) ang = swing;
                    const px = x0 + i * gap, bx = px + Math.sin(ang) * len, by = top + Math.cos(ang) * len;
                    ctx.strokeStyle = canvas.rgba(root.ink, 0.4);
                    ctx.lineWidth = 1;
                    ctx.beginPath(); ctx.moveTo(px, top); ctx.lineTo(bx, by); ctx.stroke();
                    ctx.fillStyle = (i === 0 || i === n - 1) ? root.accent : root.ink;
                    ctx.beginPath(); ctx.arc(bx, by, r, 0, Math.PI * 2); ctx.fill();
                }
            } else if (root.kind === "cube") {
                // a wireframe cube turning on two axes
                const v = [];
                for (let i = 0; i < 8; i++)
                    v.push([(i & 1) ? 1 : -1, (i & 2) ? 1 : -1, (i & 4) ? 1 : -1]);
                const ay = t * 0.7, ax = t * 0.45, s = 38;
                const p = v.map(q => {
                    let x = q[0] * Math.cos(ay) - q[2] * Math.sin(ay);
                    let z = q[0] * Math.sin(ay) + q[2] * Math.cos(ay);
                    let y = q[1] * Math.cos(ax) - z * Math.sin(ax);
                    z = q[1] * Math.sin(ax) + z * Math.cos(ax);
                    const k = 4.5 / (4.5 + z);
                    return [cx + x * s * k, cy + y * s * k, z];
                });
                const edges = [[0, 1], [1, 3], [3, 2], [2, 0], [4, 5], [5, 7], [7, 6], [6, 4], [0, 4], [1, 5], [2, 6], [3, 7]];
                for (const e of edges) {
                    const near = (p[e[0]][2] + p[e[1]][2]) < 0;
                    ctx.strokeStyle = near ? root.accent : canvas.rgba(root.ink, 0.35);
                    ctx.lineWidth = near ? 2 : 1;
                    ctx.beginPath(); ctx.moveTo(p[e[0]][0], p[e[0]][1]); ctx.lineTo(p[e[1]][0], p[e[1]][1]); ctx.stroke();
                }
            } else {
                // a travelling wave of dots, brighter at the crests
                const cols = 15;
                for (let i = 0; i < cols; i++) {
                    const x = 14 + i * (w - 28) / (cols - 1);
                    for (let j = 0; j < 3; j++) {
                        const y = cy + Math.sin(i * 0.55 - t * 2.4 + j * 0.9) * (26 - j * 6) + (j - 1) * 22;
                        const crest = 0.5 + 0.5 * Math.sin(i * 0.55 - t * 2.4 + j * 0.9);
                        ctx.fillStyle = j === 1 ? canvas.rgba(root.accent, 0.4 + 0.6 * crest) : canvas.rgba(root.ink, 0.2 + 0.4 * crest);
                        ctx.beginPath(); ctx.arc(x, y, 2.5 + crest * 1.5, 0, Math.PI * 2); ctx.fill();
                    }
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
            canvas.requestPaint();
        }
    }
}

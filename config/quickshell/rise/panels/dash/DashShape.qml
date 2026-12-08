pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import "../../modules"

Shape {
    id: s
    property string kind: "circle"
    property int sides: 0
    property real spin: 0
    property color color: "white"
    Behavior on color { CAnim {} }

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: -1
        strokeColor: "transparent"
        fillColor: s.color
        PathPolyline { path: s.outline(s.kind, s.sides, s.width, s.height, s.spin) }
    }

    function _lobedPts(kind: string, n: int, rot: real): var {
        const defLobes = { cookie: 9, sunny: 8, burst: 12 }
        const defDepth = { cookie: 0.07, sunny: 0.11, burst: 0.17 }
        const lobes = n > 0 ? n : (defLobes[kind] || 0)
        const depth = defDepth[kind] || 0
        const pts = []
        for (let i = 0; i < 180; i++) {
            const t = i / 180 * 2 * Math.PI
            const r = 1 - depth * (1 - Math.cos(lobes * t)) / 2
            pts.push({ x: r * Math.cos(t + rot), y: r * Math.sin(t + rot) })
        }
        return pts
    }

    function _pillPts(rot: real): var {
        const hw = 0.5, hr = 0.31, a = -Math.PI / 4 + rot
        const pts = []
        for (let i = 0; i <= 24; i++) {
            const t = -Math.PI / 2 + i / 24 * Math.PI
            pts.push({ x: hw - hr + hr * Math.cos(t), y: hr * Math.sin(t) })
        }
        for (let j = 0; j <= 24; j++) {
            const t = Math.PI / 2 + j / 24 * Math.PI
            pts.push({ x: -hw + hr + hr * Math.cos(t), y: hr * Math.sin(t) })
        }
        return pts.map(p => ({ x: p.x * Math.cos(a) - p.y * Math.sin(a), y: p.x * Math.sin(a) + p.y * Math.cos(a) }))
    }

    function _polyPts(kind: string, rot: real): var {
        const specs = { gem: [6, 0.34, 0], clam: [8, 0.42, 22.5], diamond: [4, 0.32, 0], pentagon: [5, 0.30, 0] }
        const spec = specs[kind] || [4, 0.3, 45]
        const k = spec[0], half = Math.PI / k
        const rc = spec[1] * Math.cos(half), toCenter = 1 - rc / Math.cos(half)
        const pts = []
        for (let i = 0; i < k; i++) {
            const va = -Math.PI / 2 + spec[2] * Math.PI / 180 + rot + i * 2 * half
            const cx = toCenter * Math.cos(va), cy = toCenter * Math.sin(va)
            for (let j = 0; j <= 10; j++) {
                const phi = va - half + j / 10 * 2 * half
                pts.push({ x: cx + rc * Math.cos(phi), y: cy + rc * Math.sin(phi) })
            }
        }
        return pts
    }

    function _fitPts(pts: var, w: real, h: real): var {
        let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9
        for (let i = 0; i < pts.length; i++) {
            minX = Math.min(minX, pts[i].x); maxX = Math.max(maxX, pts[i].x)
            minY = Math.min(minY, pts[i].y); maxY = Math.max(maxY, pts[i].y)
        }
        const sx = w / (maxX - minX), sy = h / (maxY - minY)
        const out = []
        for (let i = 0; i < pts.length; i++)
            out.push(Qt.point((pts[i].x - minX) * sx, (pts[i].y - minY) * sy))
        out.push(out[0])
        return out
    }

    function outline(kind: string, n: int, w: real, h: real, spin: real): var {
        if (w <= 0 || h <= 0) return []
        const rot = spin * Math.PI / 180
        const pts = ["circle", "cookie", "sunny", "burst"].indexOf(kind) >= 0 ? _lobedPts(kind, n, rot)
            : kind === "pill" ? _pillPts(rot) : _polyPts(kind, rot)
        return _fitPts(pts, w, h)
    }
}

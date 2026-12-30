// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// Crop frame over the viewer while cropping. `rect` is in the shown image's pixels
// ({x, y, width, height}); the viewer's contentX/Y and zoom map it to the screen.
Item {
    id: root
    required property Item view
    property var rect: ({ x: 0, y: 0, width: 1, height: 1 })
    // width / height, or 0 for free.
    property real aspect: 0
    readonly property bool dragging: body.pressed || handles.anyPressed
    // Straightening: the picture is turned `tilt` degrees under the frame, and the crop is
    // kept inside it, clear of the empty corners.
    property real tilt: 0
    property bool tilting: false
    // The crop asked for, before straightening made it smaller: turning back brings it back.
    property var wanted: rect
    readonly property real tiltCos: Math.cos(tilt * Math.PI / 180)
    readonly property real tiltSin: Math.sin(tilt * Math.PI / 180)

    readonly property real zm: view.zoom
    readonly property real fw: view.fullW
    readonly property real fh: view.fullH
    // Screen rect
    readonly property real sx: view.contentX + rect.x * zm
    readonly property real sy: view.contentY + rect.y * zm
    readonly property real sw: rect.width * zm
    readonly property real sh: rect.height * zm
    readonly property real minSide: Math.max(8, 40 / Math.max(zm, 0.001))

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

    // The crop in whole pixels, as it is applied.
    readonly property var pixels: {
        const r = rect
        let x = Math.round(r.x), y = Math.round(r.y), w = Math.round(r.width), h = Math.round(r.height)
        if (tilt !== 0) {
            // Without rounding into the empty corners.
            x = Math.ceil(r.x - 0.01); y = Math.ceil(r.y - 0.01)
            w = Math.min(w, Math.floor(r.x + r.width + 0.01) - x)
            h = Math.min(h, Math.floor(r.y + r.height + 0.01) - y)
        }
        return { x: x, y: y, width: Math.max(1, Math.min(w, fw - x)), height: Math.max(1, Math.min(h, fh - y)) }
    }

    // How much of the room towards the picture's edges a crop uses, measured from the middle
    // along the picture's own axes and the frame's; 1 touches an edge.
    function reach(r) {
        const cx = r.x + r.width / 2 - fw / 2, cy = r.y + r.height / 2 - fh / 2
        const hw = r.width / 2, hh = r.height / 2
        const c = tiltCos, s = tiltSin, as = Math.abs(s)
        const frame = Math.max((Math.abs(cx) + hw) / (fw / 2), (Math.abs(cy) + hh) / (fh / 2))
        if (tilt === 0) return frame
        // A pixel in from the edge, which is blended with nothing.
        const w = Math.max(1, fw / 2 - 1), h = Math.max(1, fh / 2 - 1)
        return Math.max(frame, (Math.abs(cx * c + cy * s) + hw * c + hh * as) / w,
                               (Math.abs(cy * c - cx * s) + hw * as + hh * c) / h)
    }
    function fits(r) { return reach(r) <= 1 + 1e-6 }
    // Drawn in towards the middle until it fits; keeps its shape.
    function shrunk(r) {
        const f = reach(r)
        if (f <= 1) return r
        const mx = fw / 2, my = fh / 2
        return { x: mx + (r.x - mx) / f, y: my + (r.y - my) / f, width: r.width / f, height: r.height / f }
    }
    // As far from `a`, which fits, towards `b` as the picture allows.
    function towards(a, b) {
        if (fits(b)) return b
        const at = (t) => ({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t,
                             width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t })
        let lo = 0, hi = 1
        for (let i = 0; i < 24; ++i) { const m = (lo + hi) / 2; if (fits(at(m))) lo = m; else hi = m }
        return at(lo)
    }
    // A change made by hand. Across and down are tried apart, so the frame slides along a
    // slanted edge instead of sticking to it.
    function place(r, together) {
        if (tilt !== 0 && !fits(r)) {
            if (together) r = towards(rect, r)
            else {
                let c = rect
                for (let i = 0; i < 2; ++i) {
                    c = towards(c, { x: r.x, y: c.y, width: r.width, height: c.height })
                    c = towards(c, { x: c.x, y: r.y, width: c.width, height: r.height })
                }
                r = c
            }
        }
        rect = r
        wanted = r
    }
    function setTilt(t) {
        tilt = Math.max(-30, Math.min(30, Math.round(t * 10) / 10))
        rect = shrunk(wanted)
    }
    // An exact size in pixels, about the same middle; the other side follows a fixed ratio.
    function setSize(w, h) {
        if (!(w >= 1) || !(h >= 1)) return
        w = Math.min(w, fw); h = Math.min(h, fh)
        const cx = rect.x + rect.width / 2, cy = rect.y + rect.height / 2
        const r = { x: Math.round(clamp(cx - w / 2, 0, fw - w)), y: Math.round(clamp(cy - h / 2, 0, fh - h)), width: w, height: h }
        if (fits(r)) { rect = r; wanted = r; return }
        // No room there: nearer the middle, and smaller only if that isn't enough.
        const mid = { x: Math.round((fw - w) / 2), y: Math.round((fh - h) / 2), width: w, height: h }
        rect = fits(mid) ? towards(mid, r) : shrunk(mid)
        wanted = rect
    }

    // Largest rect of `a` (w/h) centred on the image; whole image for a = 0.
    function fitAspect(a) {
        if (!(a > 0))
            return { x: 0, y: 0, width: fw, height: fh }
        let w = fw, h = fw / a
        if (h > fh) { h = fh; w = fh * a }
        return { x: (fw - w) / 2, y: (fh - h) / 2, width: w, height: h }
    }
    function reset(initial, degrees) {
        tilt = degrees || 0
        // `want` is what the crop was before straightening made it smaller.
        wanted = initial ? initial.want || initial : fitAspect(aspect)
        rect = shrunk(wanted)
    }
    function setAspect(a) {
        aspect = a
        if (a > 0) {
            // Keep the centre and the area roughly, fit inside the image.
            const cx = rect.x + rect.width / 2, cy = rect.y + rect.height / 2
            let w = Math.sqrt(rect.width * rect.height * a), h = w / a
            const s = Math.min(1, fw / w, fh / h)
            w *= s; h *= s
            wanted = { x: clamp(cx - w / 2, 0, fw - w), y: clamp(cy - h / 2, 0, fh - h), width: w, height: h }
            rect = shrunk(wanted)
        }
    }

    // Dim everything outside the frame.
    component Shade: Rectangle { color: Theme.bgDark; opacity: 0.72 }
    Shade { x: 0; y: 0; width: parent.width; height: Math.max(0, root.sy) }
    Shade { x: 0; y: root.sy + root.sh; width: parent.width; height: Math.max(0, parent.height - y) }
    Shade { x: 0; y: root.sy; width: Math.max(0, root.sx); height: root.sh }
    Shade { x: root.sx + root.sw; y: root.sy; width: Math.max(0, parent.width - x); height: root.sh }

    // Frame, thirds grid, size label
    Rectangle {
        x: root.sx; y: root.sy; width: root.sw; height: root.sh
        color: "transparent"
        border.color: Theme.text
        border.width: 2

        Repeater {
            // Thirds, or a finer grid to line a horizon up with.
            id: grid
            readonly property int parts: root.tilting ? 9 : 3
            model: 2 * (parts - 1)
            delegate: Rectangle {
                required property int index
                readonly property bool vertical: index < grid.parts - 1
                x: vertical ? Math.round(parent.width * (index + 1) / grid.parts) : 0
                y: vertical ? 0 : Math.round(parent.height * (index - grid.parts + 2) / grid.parts)
                width: vertical ? 1 : parent.width
                height: vertical ? parent.height : 1
                color: Theme.text
                opacity: root.dragging ? 0.55 : root.tilting ? 0.4 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.bottom
            anchors.topMargin: 10
            width: sizeText.implicitWidth + 20
            height: 26
            radius: 13
            color: Theme.surfaceHighest
            opacity: root.dragging ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            Text {
                id: sizeText
                anchors.centerIn: parent
                text: root.pixels.width + " × " + root.pixels.height
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
        }
    }

    // Drag inside to move
    MouseArea {
        id: body
        x: root.sx; y: root.sy; width: root.sw; height: root.sh
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point start
        property var startRect
        onPressed: (m) => { start = mapToItem(root, m.x, m.y); startRect = root.rect }
        onPositionChanged: (m) => {
            const p = mapToItem(root, m.x, m.y)
            const dx = (p.x - start.x) / root.zm, dy = (p.y - start.y) / root.zm
            const r = startRect
            root.place({ x: root.clamp(r.x + dx, 0, root.fw - r.width), y: root.clamp(r.y + dy, 0, root.fh - r.height),
                         width: r.width, height: r.height }, false)
        }
    }

    // Handles: corners (hx, hy = 0 or 1) and edge midpoints (one of them 0.5).
    Item {
        id: handles
        anchors.fill: parent
        property int pressedCount: 0
        readonly property bool anyPressed: pressedCount > 0

        Repeater {
            model: [[0, 0], [1, 0], [0, 1], [1, 1], [0.5, 0], [0.5, 1], [0, 0.5], [1, 0.5]]
            delegate: Item {
                id: handle
                required property var modelData
                readonly property real hx: modelData[0]
                readonly property real hy: modelData[1]
                readonly property bool corner: hx !== 0.5 && hy !== 0.5
                width: 40; height: 40
                x: root.sx + root.sw * hx - width / 2
                y: root.sy + root.sh * hy - height / 2

                // Corners are round dots, edges short pills; both grow while held.
                Rectangle {
                    anchors.centerIn: parent
                    readonly property real grow: hm.pressed ? 1.3 : hm.containsMouse ? 1.15 : 1
                    width: (handle.corner ? 18 : handle.hy === 0.5 ? 8 : 30) * grow
                    height: (handle.corner ? 18 : handle.hx === 0.5 ? 8 : 30) * grow
                    radius: Math.min(width, height) / 2
                    color: hm.pressed ? Theme.primary : Theme.text
                    border.color: Theme.bgDark
                    border.width: 2
                    Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                    Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                }

                MouseArea {
                    id: hm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: handle.corner ? ((handle.hx === handle.hy) ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor)
                                               : handle.hx === 0.5 ? Qt.SizeVerCursor : Qt.SizeHorCursor
                    property var startRect
                    onPressed: { startRect = root.rect; handles.pressedCount++ }
                    onReleased: handles.pressedCount = Math.max(0, handles.pressedCount - 1)
                    onCanceled: handles.pressedCount = Math.max(0, handles.pressedCount - 1)
                    onPositionChanged: (m) => {
                        if (!pressed)
                            return
                        const p = mapToItem(root, m.x, m.y)
                        // Pointer in image pixels, kept on the image.
                        const ix = root.clamp((p.x - root.view.contentX) / root.zm, 0, root.fw)
                        const iy = root.clamp((p.y - root.view.contentY) / root.zm, 0, root.fh)
                        root.place(handle.corner ? root.dragCorner(startRect, handle.hx, handle.hy, ix, iy)
                                                 : root.dragEdge(startRect, handle.hx, handle.hy, ix, iy), root.aspect > 0)
                    }
                }
            }
        }
    }

    function dragCorner(r, hx, hy, ix, iy) {
        // The opposite corner stays put.
        const ox = hx ? r.x : r.x + r.width
        const oy = hy ? r.y : r.y + r.height
        const maxW = hx ? fw - ox : ox
        const maxH = hy ? fh - oy : oy
        let w = clamp(hx ? ix - ox : ox - ix, minSide, maxW)
        let h = clamp(hy ? iy - oy : oy - iy, minSide, maxH)
        if (aspect > 0) {
            if (w / h > aspect) w = h * aspect; else h = w / aspect
            if (w > maxW) { w = maxW; h = w / aspect }
            if (h > maxH) { h = maxH; w = h * aspect }
        }
        return { x: hx ? ox : ox - w, y: hy ? oy : oy - h, width: w, height: h }
    }

    function dragEdge(r, hx, hy, ix, iy) {
        let x = r.x, y = r.y, w = r.width, h = r.height
        if (hx !== 0.5) {
            const left = r.x, right = r.x + r.width
            if (hx === 1) w = clamp(ix - left, minSide, fw - left)
            else { w = clamp(right - ix, minSide, right); x = right - w }
            if (aspect > 0) {
                h = w / aspect
                if (h > fh) { h = fh; w = h * aspect; if (hx === 0) x = right - w }
                y = clamp(r.y + r.height / 2 - h / 2, 0, fh - h)
            }
        } else {
            const top = r.y, bottom = r.y + r.height
            if (hy === 1) h = clamp(iy - top, minSide, fh - top)
            else { h = clamp(bottom - iy, minSide, bottom); y = bottom - h }
            if (aspect > 0) {
                w = h * aspect
                if (w > fw) { w = fw; h = w / aspect; if (hy === 0) y = bottom - h }
                x = clamp(r.x + r.width / 2 - w / 2, 0, fw - w)
            }
        }
        return { x: x, y: y, width: w, height: h }
    }
}

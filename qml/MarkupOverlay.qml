// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Markup over the viewer: draws the marks of the current edit (blur and pixelate are part
// of the picture, in Viewer.qml), and while `active` turns drags into new marks. With the
// select tool a mark can be picked, moved, resized and changed. Marks are in the rotated,
// uncropped image's pixels; see src/markup.h for the list and src/markup.cpp for the matching code used when saving.
Item {
    id: root
    required property Item view
    property bool active: false
    // "select", or the type of mark to draw
    property string tool: "pen"
    property string color: "#f7768e"
    // 0, 1 or 2: small, medium, large
    property int sizeId: 1
    // Inside of new boxes and ellipses ("", "soft" or "solid"), and whether spotlights are round.
    property string fill: ""
    property bool round: false
    signal added(var mark)
    signal typingFinished()
    // The whole list with something moved, changed or removed. `begin`: a new undo step.
    signal changed(var marks, bool begin)
    signal toolRequested(string tool)

    readonly property var marks: view.shownMarks || []
    readonly property bool hasAnnotations: marks.some(m => !isRedaction(m))
    readonly property bool typing: editor.visible
    function isLine(m) { return m.x1 !== undefined }
    function isRedaction(m) { return m.type === "blur" || m.type === "pixelate" }

    // ---- Selection ----
    property int picked: -1
    readonly property var pickedMark: tool === "select" && picked >= 0 && picked < marks.length ? marks[picked] : null
    // What colours and sizes apply to: the picked mark, or the next one drawn.
    readonly property bool canColor: pickedMark ? pickedMark.color !== undefined : tool !== "select" && !isRedaction({ type: tool }) && tool !== "spotlight"
    readonly property string kind: pickedMark ? pickedMark.type : tool
    readonly property bool canSize: canColor || kind === "spotlight"
    readonly property string pickedColor: pickedMark && pickedMark.color ? pickedMark.color : ""
    readonly property int pickedSize: {
        const m = pickedMark
        if (!m || isRedaction(m)) return -1
        const all = sizesFor(m.type), v = m[sizeKey(m)]
        for (let i = 0; i < 3; ++i) if (Math.abs(all[i] - v) < (m.dim !== undefined ? 0.01 : 0.51)) return i
        return -1
    }
    onToolChanged: { commitText(); picked = -1 }
    function deselect() { picked = -1 }

    // One undo step per drag, and per run of key presses or clicks on the same thing.
    property string gesture: ""
    Timer { id: gestureEnd; interval: 900; onTriggered: root.gesture = "" }
    function replace(i, m, gestureId) {
        const list = marks.slice()
        list[i] = m
        const begin = gesture !== gestureId
        gesture = gestureId
        gestureEnd.restart()
        changed(list, begin)
    }
    function recolor(c) { if (pickedMark && canColor) replace(picked, Object.assign({}, pickedMark, { color: c }), "color" + picked) }
    function resize(id) {
        const m = pickedMark
        if (!m || !canSize) return
        replace(picked, Object.assign({}, m, { [sizeKey(m)]: sizesFor(m.type)[id] }), "size" + picked)
    }
    function sizeKey(m) { return m.size !== undefined ? "size" : m.dim !== undefined ? "dim" : "width" }
    // Any other property of the picked mark, such as its fill.
    function restyle(key, value) {
        if (pickedMark && pickedMark[key] !== value) replace(picked, Object.assign({}, pickedMark, { [key]: value }), key + picked)
    }
    function remove() {
        if (!pickedMark) return
        const list = marks.slice()
        list.splice(picked, 1)
        picked = -1
        gesture = ""
        changed(list, true)
    }
    function duplicate() {
        if (!pickedMark) return
        const d = 14 / zm
        const copy = moved(pickedMark, d, d)
        const n = marks.length
        gesture = ""
        changed(marks.concat([copy]), true)
        picked = n
    }
    // Arrow keys: one screen pixel, or ten.
    function nudge(dx, dy, far) {
        if (!pickedMark) return
        const step = Math.max(1, (far ? 10 : 1) / zm)
        replace(picked, moved(pickedMark, dx * step, dy * step), "nudge" + picked)
    }

    function sizesFor(type) {
        const b = base
        switch (type) {
        case "highlighter": return [5 * b, 9 * b, 15 * b]
        case "text": return [10, 16, 26].map(v => Math.round(b * v))
        case "step": return [16, 24, 38].map(v => Math.round(b * v))
        case "spotlight": return [0.45, 0.6, 0.78]  // how dark the rest gets
        default: return [b, 2 * b, 4 * b]
        }
    }
    function textWidth(m) { return metrics.advanceWidth(m.text) * m.size / 100 }
    function bounds(m) {
        if (m.points) {
            let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
            for (let i = 0; i < m.points.length; i += 2) {
                x0 = Math.min(x0, m.points[i]); x1 = Math.max(x1, m.points[i])
                y0 = Math.min(y0, m.points[i + 1]); y1 = Math.max(y1, m.points[i + 1])
            }
            return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
        }
        if (isLine(m)) return { x: Math.min(m.x1, m.x2), y: Math.min(m.y1, m.y2), w: Math.abs(m.x2 - m.x1), h: Math.abs(m.y2 - m.y1) }
        if (m.type === "text") return { x: m.x, y: m.y, w: textWidth(m), h: metrics.height * m.size / 100 }
        if (m.type === "step") return { x: m.x - m.size / 2, y: m.y - m.size / 2, w: m.size, h: m.size }
        return { x: m.x, y: m.y, w: m.w, h: m.h }
    }
    function toSegment(px, py, ax, ay, bx, by) {
        const dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy
        const t = l > 0 ? clamp(((px - ax) * dx + (py - ay) * dy) / l, 0, 1) : 0
        return Math.hypot(px - ax - t * dx, py - ay - t * dy)
    }
    // Whether a point is on a mark. `loose` also counts the inside of a box's outline.
    function hits(m, p, loose) {
        const tol = 7 / zm
        if (m.points) {
            const reach = m.width / 2 + tol, q = m.points
            if (q.length === 2) return Math.hypot(p.x - q[0], p.y - q[1]) <= reach
            for (let i = 0; i + 3 < q.length; i += 2)
                if (toSegment(p.x, p.y, q[i], q[i + 1], q[i + 2], q[i + 3]) <= reach) return true
            return false
        }
        if (isLine(m)) return toSegment(p.x, p.y, m.x1, m.y1, m.x2, m.y2) <= m.width * (m.type === "arrow" ? 1.5 : 0.5) + tol
        if (m.type === "step") return Math.hypot(p.x - m.x, p.y - m.y) <= m.size / 2 + tol
        const b = bounds(m)
        const outlined = (m.type === "box" || m.type === "ellipse" || m.type === "spotlight") && !m.fill
        const reach = m.width !== undefined ? m.width / 2 + tol : m.type === "spotlight" ? tol : tol / 2
        if (m.type === "ellipse" || (m.type === "spotlight" && m.round)) {
            const rx = Math.max(0.5, b.w / 2), ry = Math.max(0.5, b.h / 2)
            const d = (Math.hypot((p.x - b.x - rx) / rx, (p.y - b.y - ry) / ry) - 1) * Math.min(rx, ry)
            return d <= reach && (!outlined || loose || d >= -reach)
        }
        if (p.x < b.x - reach || p.y < b.y - reach || p.x > b.x + b.w + reach || p.y > b.y + b.h + reach) return false
        if (!outlined || loose) return true
        return p.x < b.x + reach || p.y < b.y + reach || p.x > b.x + b.w - reach || p.y > b.y + b.h - reach
    }
    // The topmost mark at a point, or -1. What is inside an outlined box goes before the
    // box, and blurred areas, which are part of the picture, come last.
    function markAt(p) {
        for (const pass of [0, 1, 2])
            for (let i = marks.length - 1; i >= 0; --i)
                if (isRedaction(marks[i]) === (pass === 1) && hits(marks[i], p, pass === 2)) return i
        return -1
    }
    // Keeps blurred areas inside the picture, and at least the middle of anything else.
    function moved(m, dx, dy) {
        const b = bounds(m)
        const px = isRedaction(m) ? 0 : b.w / 2, py = isRedaction(m) ? 0 : b.h / 2
        dx = clamp(dx, -b.x - px, fw - b.x - b.w + px)
        dy = clamp(dy, -b.y - py, fh - b.y - b.h + py)
        const n = Object.assign({}, m)
        if (m.points) n.points = m.points.map((v, i) => v + (i % 2 ? dy : dx))
        else if (isLine(m)) { n.x1 += dx; n.x2 += dx; n.y1 += dy; n.y2 += dy }
        else { n.x += dx; n.y += dy }
        if (isRedaction(m)) { n.x = Math.round(n.x); n.y = Math.round(n.y) }
        return n
    }
    // Handles of a mark, in image pixels.
    function handlesOf(m) {
        if (!m) return []
        if (isLine(m)) return [{ id: "start", x: m.x1, y: m.y1 }, { id: "end", x: m.x2, y: m.y2 }]
        const b = bounds(m), r = b.x + b.w, d = b.y + b.h, cx = b.x + b.w / 2, cy = b.y + b.h / 2
        if (m.type === "text" || m.type === "step") return [{ id: "se", x: r, y: d }]
        const corners = [{ id: "nw", x: b.x, y: b.y }, { id: "ne", x: r, y: b.y }, { id: "sw", x: b.x, y: d }, { id: "se", x: r, y: d }]
        return m.points ? corners
            : corners.concat([{ id: "n", x: cx, y: b.y }, { id: "s", x: cx, y: d }, { id: "w", x: b.x, y: cy }, { id: "e", x: r, y: cy }])
    }
    // `m` with one handle dragged to `p`.
    function reshaped(m, id, p) {
        const n = Object.assign({}, m)
        if (isLine(m)) {
            if (id === "start") { n.x1 = p.x; n.y1 = p.y } else { n.x2 = p.x; n.y2 = p.y }
            return n
        }
        const b = bounds(m)
        if (m.type === "text") {
            // By whichever direction was dragged further.
            const f = Math.max((p.y - b.y) / b.h, (p.x - b.x) / Math.max(1, b.w))
            n.size = Math.round(clamp(m.size * f, 5 * base, 200 * base))
            return n
        }
        if (m.type === "step") {
            n.size = Math.round(clamp(2 * Math.max(p.x - m.x, p.y - m.y), 10 * base, 200 * base))
            return n
        }
        let x0 = b.x, y0 = b.y, x1 = b.x + b.w, y1 = b.y + b.h
        if (m.points) {
            // Stretched away from the opposite corner.
            const ax = id.indexOf("w") >= 0 ? x1 : x0, ay = id.indexOf("n") >= 0 ? y1 : y0
            const hx = x0 + x1 - ax, hy = y0 + y1 - ay
            const sx = Math.abs(hx - ax) < 1 ? 1 : (p.x - ax) / (hx - ax), sy = Math.abs(hy - ay) < 1 ? 1 : (p.y - ay) / (hy - ay)
            n.points = m.points.map((v, i) => i % 2 ? ay + (v - ay) * sy : ax + (v - ax) * sx)
            return n
        }
        if (id.indexOf("w") >= 0) x0 = p.x
        if (id.indexOf("e") >= 0) x1 = p.x
        if (id.indexOf("n") >= 0) y0 = p.y
        if (id.indexOf("s") >= 0) y1 = p.y
        n.x = Math.min(x0, x1); n.y = Math.min(y0, y1)
        n.w = Math.abs(x1 - x0); n.h = Math.abs(y1 - y0)
        if (isRedaction(m)) {
            n.x = Math.floor(n.x); n.y = Math.floor(n.y)
            n.w = Math.max(2, Math.ceil(n.w)); n.h = Math.max(2, Math.ceil(n.h))
        }
        return n
    }

    // Image pixels → screen
    readonly property real zm: view.zoom
    readonly property var crop: view.shownCrop
    readonly property real ox: view.contentX - (crop ? crop.x : 0) * zm
    readonly property real oy: view.contentY - (crop ? crop.y : 0) * zm
    readonly property real fw: view.fullW
    readonly property real fh: view.fullH
    // Sizes follow the picture, so markup looks the same on a small or a huge image.
    readonly property real base: Math.max(2, Math.max(fw, fh) / 600)
    readonly property int block: Math.max(4, Math.round(Math.max(fw, fh) / 90))

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
    function toImage(x, y) { return { x: clamp((x - ox) / zm, 0, fw), y: clamp((y - oy) / zm, 0, fh) } }

    // The mark being drawn
    property var draft: null

    // Text: the editor opens where you click; Enter (or clicking elsewhere) places it.
    // With `index` the text already there is changed instead.
    function openEditor(p, index) {
        const old = index !== undefined ? marks[index] : null
        editor.index = old ? index : -1
        editor.at = old ? { x: old.x, y: old.y } : p
        editor.size = old ? old.size : sizesFor("text")[sizeId]
        editor.markColor = old ? old.color : color
        editor.text = old ? old.text : ""
        editor.visible = true
        editor.forceActiveFocus()
    }
    function commitText() {
        if (!editor.visible)
            return
        const t = editor.text.trim(), i = editor.index
        editor.visible = false
        editor.index = -1
        if (i >= 0 && i < marks.length) {
            const list = marks.slice()
            if (t === "") { list.splice(i, 1); picked = -1 } else list[i] = Object.assign({}, list[i], { text: t })
            if (t !== marks[i].text) changed(list, true)
        } else if (t !== "")
            added({ type: "text", color: editor.markColor, size: editor.size, x: editor.at.x, y: editor.at.y, text: t })
        typingFinished()
    }
    function cancelText() {
        if (!editor.visible)
            return
        editor.visible = false
        editor.index = -1
        typingFinished()
    }
    onActiveChanged: if (!active) { commitText(); draft = null; picked = -1; canvas.requestPaint() }

    // Canvas needs an installed family (the saver's QFont falls back the same way).
    readonly property string fontFamily: Qt.fontFamilies().indexOf(Theme.font) >= 0 ? Theme.font : "sans-serif"
    // Ascent for text placement (the saver puts the baseline at y + ascent).
    FontMetrics { id: metrics; font.family: root.fontFamily; font.pixelSize: 100; font.weight: Font.Bold }

    TextMetrics { id: digit; font: metrics.font; text: "0" }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: root.hasAnnotations || root.draft !== null

        // Not fillText(): it leaves holes where the shapes of a glyph overlap, as in the
        // 4 of Google Sans.
        function glyphs(ctx, text, x, y) {
            ctx.beginPath()
            ctx.text(text, x, y)
            ctx.fillRule = Qt.WindingFill
            ctx.fill()
        }
        function penPath(ctx, pts) {
            const n = pts.length / 2
            ctx.beginPath()
            ctx.moveTo(pts[0], pts[1])
            if (n === 1) { ctx.lineTo(pts[0] + 0.01, pts[1]); return }
            for (let i = 1; i < n - 1; ++i)
                ctx.quadraticCurveTo(pts[2 * i], pts[2 * i + 1], (pts[2 * i] + pts[2 * i + 2]) / 2, (pts[2 * i + 1] + pts[2 * i + 3]) / 2)
            ctx.lineTo(pts[2 * n - 2], pts[2 * n - 1])
        }
        function drawMark(ctx, m, number) {
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            if (m.type === "pen") {
                ctx.strokeStyle = m.color
                ctx.lineWidth = m.width
                penPath(ctx, m.points)
                ctx.stroke()
            } else if (m.type === "highlighter") {
                const c = Qt.color(m.color)
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.4)
                ctx.lineWidth = m.width
                ctx.lineCap = "butt"
                penPath(ctx, m.points)
                ctx.stroke()
            } else if (m.type === "step") {
                const light = Qt.color(m.color).hslLightness > 0.5
                const t = String(number)
                ctx.beginPath()
                ctx.arc(m.x, m.y, m.size * 0.535, 0, 2 * Math.PI)
                ctx.strokeStyle = light ? "rgba(22, 22, 30, 0.55)" : "rgba(255, 255, 255, 0.55)"
                ctx.lineWidth = m.size * 0.07
                ctx.stroke()
                ctx.beginPath()
                ctx.arc(m.x, m.y, m.size / 2, 0, 2 * Math.PI)
                ctx.fillStyle = m.color
                ctx.fill()
                const k = m.size * (t.length > 1 ? 0.5 : 0.62) / 100
                ctx.save()
                ctx.translate(m.x, m.y)
                ctx.scale(k, k)
                ctx.font = "bold 100px '" + root.fontFamily + "'"
                ctx.textBaseline = "alphabetic"
                ctx.fillStyle = light ? "#16161e" : "#ffffff"
                glyphs(ctx, t, -metrics.advanceWidth(t) / 2, digit.tightBoundingRect.height / 2)
                ctx.restore()
            } else if (m.type === "line") {
                ctx.strokeStyle = m.color
                ctx.lineWidth = m.width
                ctx.beginPath()
                ctx.moveTo(m.x1, m.y1)
                ctx.lineTo(m.x2, m.y2)
                ctx.stroke()
            } else if (m.type === "arrow") {
                const dx = m.x2 - m.x1, dy = m.y2 - m.y1
                const len = Math.hypot(dx, dy)
                if (len < 0.5) return
                const ux = dx / len, uy = dy / len, nx = -uy, ny = ux
                const head = Math.min(m.width * 4.5, len * 0.6), half = head * 0.58
                const bx = m.x2 - ux * head, by = m.y2 - uy * head
                ctx.strokeStyle = m.color
                ctx.lineWidth = m.width
                ctx.beginPath()
                ctx.moveTo(m.x1, m.y1)
                ctx.lineTo(m.x2 - ux * head * 0.8, m.y2 - uy * head * 0.8)
                ctx.stroke()
                ctx.beginPath()
                ctx.moveTo(m.x2, m.y2)
                ctx.lineTo(bx + nx * half, by + ny * half)
                ctx.lineTo(bx - nx * half, by - ny * half)
                ctx.closePath()
                ctx.fillStyle = m.color
                ctx.lineWidth = m.width * 0.6
                ctx.fill()
                ctx.stroke()
            } else if (m.type === "box" || m.type === "ellipse") {
                const x = Math.min(m.x, m.x + m.w), y = Math.min(m.y, m.y + m.h)
                ctx.strokeStyle = m.color
                ctx.lineWidth = m.width
                ctx.beginPath()
                if (m.type === "ellipse") ctx.ellipse(x, y, Math.abs(m.w), Math.abs(m.h))
                else ctx.roundedRect(x, y, Math.abs(m.w), Math.abs(m.h), m.width * 1.5, m.width * 1.5)
                if (m.fill === "soft" || m.fill === "solid") {
                    const c = Qt.color(m.color)
                    ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, m.fill === "soft" ? 0.3 : 1)
                    ctx.fill()
                }
                ctx.stroke()
            } else if (m.type === "text") {
                ctx.font = "bold " + m.size + "px '" + root.fontFamily + "'"
                ctx.textBaseline = "alphabetic"
                const by = m.y + metrics.ascent * m.size / 100
                const c = Qt.color(m.color)
                const light = c.hslLightness > 0.5
                ctx.strokeStyle = light ? "rgba(22, 22, 30, 0.55)" : "rgba(255, 255, 255, 0.55)"
                ctx.lineWidth = m.size * 0.14
                ctx.strokeText(m.text, m.x, by)
                ctx.fillStyle = m.color
                glyphs(ctx, m.text, m.x, by)
            }
        }
        // Everything outside the spotlights gets darker. Painted first, so the holes cut into
        // it take nothing else away.
        function drawSpotlights(ctx, list) {
            const dim = list.reduce((d, m) => Math.max(d, m.dim), 0)
            if (dim <= 0) return
            ctx.fillStyle = Qt.rgba(0, 0, 0, dim)
            ctx.fillRect(-root.ox / root.zm, -root.oy / root.zm, width / root.zm, height / root.zm)
            ctx.globalCompositeOperation = "destination-out"
            ctx.fillStyle = "#000000"
            for (const m of list) {
                const x = Math.min(m.x, m.x + m.w), y = Math.min(m.y, m.y + m.h), w = Math.abs(m.w), h = Math.abs(m.h)
                const corner = Math.min(w, h) * 0.08
                ctx.beginPath()
                if (m.round) ctx.ellipse(x, y, w, h)
                else ctx.roundedRect(x, y, w, h, corner, corner)
                ctx.fill()
            }
            ctx.globalCompositeOperation = "source-over"
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            ctx.save()
            ctx.beginPath()
            ctx.rect(root.view.contentX, root.view.contentY, root.view.contentW, root.view.contentH)
            ctx.clip()
            ctx.translate(root.ox, root.oy)
            ctx.scale(root.zm, root.zm)
            drawSpotlights(ctx, root.marks.concat(root.draft ? [root.draft] : []).filter(m => m.type === "spotlight"))
            let step = 0
            for (let i = 0; i < root.marks.length; ++i) {
                const m = root.marks[i]
                if (m.type === "step") ++step
                // (Text being changed is shown by the editor.)
                if (!root.isRedaction(m) && !(root.typing && i === editor.index)) drawMark(ctx, m, step)
            }
            const d = root.draft
            if (d) {
                if (d.type === "blur" || d.type === "pixelate") {
                    ctx.strokeStyle = Theme.text
                    ctx.lineWidth = 2 / root.zm
                    ctx.setLineDash([4, 4])
                    ctx.strokeRect(Math.min(d.x, d.x + d.w), Math.min(d.y, d.y + d.h), Math.abs(d.w), Math.abs(d.h))
                } else {
                    drawMark(ctx, d, step + 1)
                }
            }
            ctx.restore()
        }
    }
    function repaint() { if (canvas.visible) canvas.requestPaint() }
    onMarksChanged: { if (picked >= marks.length) picked = -1; canvas.requestPaint() }
    onTypingChanged: canvas.requestPaint()
    onOxChanged: repaint()
    onOyChanged: repaint()
    onZmChanged: repaint()
    onWidthChanged: repaint()
    onHeightChanged: repaint()
    Connections {
        target: root.view
        function onContentWChanged() { root.repaint() }
        function onContentHChanged() { root.repaint() }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.active
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: root.tool === "select"
        property string over: ""  // "", "mark" or a handle's id
        cursorShape: root.tool === "text" ? Qt.IBeamCursor
                   : root.tool !== "select" ? Qt.CrossCursor
                   : over === "" ? Qt.ArrowCursor
                   : over === "mark" ? (drag ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                   : over === "nw" || over === "se" ? Qt.SizeFDiagCursor
                   : over === "ne" || over === "sw" ? Qt.SizeBDiagCursor
                   : over === "n" || over === "s" ? Qt.SizeVerCursor
                   : over === "w" || over === "e" ? Qt.SizeHorCursor : Qt.PointingHandCursor
        preventStealing: true
        property real lastX: 0
        property real lastY: 0
        // What is being dragged: { handle ("" for the whole mark), mark, x, y, begun }
        property var drag: null

        function handleAt(x, y) {
            let best = "", d = 13
            for (const h of root.handlesOf(root.pickedMark)) {
                const e = Math.hypot(root.ox + h.x * root.zm - x, root.oy + h.y * root.zm - y)
                if (e < d) { d = e; best = h.id }
            }
            return best
        }
        // Unlike toImage(), not held inside the picture: for the distance moved.
        function free(e) { return { x: (e.x - root.ox) / root.zm, y: (e.y - root.oy) / root.zm } }
        // Shift: straight lines and arrows in steps of 15°, squares and circles.
        function straight(d, p, shift) {
            if (!shift || d.type === "blur" || d.type === "pixelate") return p
            const ax = d.points ? d.points[0] : root.isLine(d) ? d.x1 : d.x, ay = d.points ? d.points[1] : root.isLine(d) ? d.y1 : d.y
            const dx = p.x - ax, dy = p.y - ay
            if (d.w !== undefined) {
                const s = Math.min(Math.max(Math.abs(dx), Math.abs(dy)), dx < 0 ? ax : root.fw - ax, dy < 0 ? ay : root.fh - ay)
                return { x: ax + (dx < 0 ? -s : s), y: ay + (dy < 0 ? -s : s) }
            }
            const step = Math.PI / 12, a = Math.round(Math.atan2(dy, dx) / step) * step
            const l = dx * Math.cos(a) + dy * Math.sin(a)
            return { x: ax + l * Math.cos(a), y: ay + l * Math.sin(a) }
        }

        onPressed: (e) => {
            if (root.typing) { root.commitText(); return }
            const p = root.toImage(e.x, e.y)
            lastX = e.x; lastY = e.y
            if (e.button === Qt.RightButton) {
                // Picks a mark whatever the tool.
                const i = root.markAt(free(e))
                if (i >= 0) { root.toolRequested("select"); root.picked = i }
                return
            }
            if (root.tool === "select") {
                const f = free(e)
                const h = handleAt(e.x, e.y)
                const i = h !== "" ? root.picked : root.markAt(f)
                root.picked = i
                // Next to every mark the drag goes to the viewer below, which pans.
                if (i < 0) { e.accepted = false; return }
                over = h !== "" ? h : "mark"
                drag = { handle: h, mark: root.marks[i], x: f.x, y: f.y, begun: false }
                return
            }
            if (root.tool === "text") {
                const i = root.markAt(free(e))
                if (i >= 0 && root.marks[i].type === "text") root.openEditor(p, i)
                else root.openEditor(p)
                return
            }
            const width = root.sizesFor(root.tool)[root.sizeId]
            if (root.tool === "pen" || root.tool === "highlighter")
                root.draft = { type: root.tool, color: root.color, width: width, points: [p.x, p.y] }
            else if (root.tool === "arrow" || root.tool === "line")
                root.draft = { type: root.tool, color: root.color, width: width, x1: p.x, y1: p.y, x2: p.x, y2: p.y }
            else if (root.tool === "box" || root.tool === "ellipse")
                root.draft = { type: root.tool, color: root.color, width: width, fill: root.fill, x: p.x, y: p.y, w: 0, h: 0 }
            else if (root.tool === "spotlight")
                root.draft = { type: "spotlight", dim: width, round: root.round, x: p.x, y: p.y, w: 0, h: 0 }
            else if (root.tool === "step")
                root.draft = { type: "step", color: root.color, size: width, x: p.x, y: p.y }
            else
                root.draft = { type: root.tool, block: root.block, x: p.x, y: p.y, w: 0, h: 0 }
            canvas.requestPaint()
        }
        onPositionChanged: (e) => {
            if (drag) {
                const f = free(e)
                if (!drag.begun && Math.hypot(e.x - lastX, e.y - lastY) < 3) return
                if (!drag.begun) { root.gesture = ""; drag.begun = true }
                const m = drag.handle === "" ? root.moved(drag.mark, f.x - drag.x, f.y - drag.y)
                                             : root.reshaped(drag.mark, drag.handle, root.toImage(e.x, e.y))
                root.replace(root.picked, m, "drag")
                return
            }
            if (root.tool === "select") {
                const h = handleAt(e.x, e.y)
                over = h !== "" ? h : root.markAt(free(e)) >= 0 ? "mark" : ""
                return
            }
            const d = root.draft
            if (!d || !pressed) return
            const shift = e.modifiers & Qt.ShiftModifier
            const p = straight(d, root.toImage(e.x, e.y), shift)
            if (d.points) {
                if (Math.hypot(e.x - lastX, e.y - lastY) < 1.5) return
                if (shift) d.points = [d.points[0], d.points[1], p.x, p.y]
                else d.points.push(p.x, p.y)
            } else if (root.isLine(d)) {
                d.x2 = p.x; d.y2 = p.y
            } else if (d.type === "step") {
                d.x = p.x; d.y = p.y
            } else {
                d.w = p.x - d.x; d.h = p.y - d.y
            }
            lastX = e.x; lastY = e.y
            canvas.requestPaint()
        }
        onReleased: {
            if (drag) { drag = null; root.gesture = ""; return }
            const d = root.draft
            root.draft = null
            if (!d) return
            const minSide = 4 / root.zm
            let ok = true
            if (root.isLine(d))
                ok = Math.hypot(d.x2 - d.x1, d.y2 - d.y1) >= 2 * minSide
            else if (d.type === "highlighter")
                ok = d.points.length > 2
            else if (d.type !== "pen" && d.type !== "step") {
                // Rects are stored with a positive size, in whole pixels for blur and pixelate.
                const x = Math.min(d.x, d.x + d.w), y = Math.min(d.y, d.y + d.h)
                d.x = x; d.y = y; d.w = Math.abs(d.w); d.h = Math.abs(d.h)
                if (root.isRedaction(d)) {
                    d.x = Math.floor(d.x); d.y = Math.floor(d.y)
                    d.w = Math.ceil(d.w); d.h = Math.ceil(d.h)
                }
                ok = d.w >= minSide && d.h >= minSide
            }
            if (ok) root.added(d)
            canvas.requestPaint()
        }
        onCanceled: { drag = null; root.gesture = ""; root.draft = null; canvas.requestPaint() }
        onDoubleClicked: (e) => {
            if (root.pickedMark && root.pickedMark.type === "text") root.openEditor(null, root.picked)
            else if (root.tool === "select") e.accepted = false
        }
    }

    // Frame and handles of the picked mark.
    Item {
        anchors.fill: parent
        visible: root.active && root.pickedMark !== null && !root.typing
        readonly property var b: root.pickedMark ? root.bounds(root.pickedMark) : ({ x: 0, y: 0, w: 0, h: 0 })
        Rectangle {
            // Lines have a width of their own around their points.
            readonly property real pad: root.pickedMark && root.pickedMark.points ? root.pickedMark.width / 2 * root.zm + 2 : 0
            visible: root.pickedMark !== null && !root.isLine(root.pickedMark)
            x: root.ox + parent.b.x * root.zm - pad
            y: root.oy + parent.b.y * root.zm - pad
            width: parent.b.w * root.zm + 2 * pad
            height: parent.b.h * root.zm + 2 * pad
            color: "transparent"
            border.color: Theme.primary
            border.width: 1.5
            radius: root.pickedMark && root.pickedMark.type === "step" ? width / 2 : 3
        }
        Repeater {
            readonly property var list: root.handlesOf(root.pickedMark)
            id: knobs
            model: list.length
            delegate: Rectangle {
                required property int index
                readonly property var h: knobs.list[index] || ({ id: "", x: 0, y: 0 })
                readonly property bool hot: area.over === h.id && h.id !== ""
                width: 14; height: 14
                x: root.ox + h.x * root.zm - 7
                y: root.oy + h.y * root.zm - 7
                radius: 7
                scale: hot ? 1.3 : 1
                color: Theme.primary
                border.color: "#ffffff"
                border.width: 2
                Behavior on scale { NumberAnimation { duration: Theme.fast } }
            }
        }
    }

    // Text being typed, at its final size and place.
    TextInput {
        id: editor
        property var at: ({ x: 0, y: 0 })
        property int index: -1  // of the text being changed
        property real size: 40
        property string markColor: "#f7768e"
        visible: false
        x: root.ox + at.x * root.zm
        y: root.oy + at.y * root.zm
        font.family: root.fontFamily
        font.pixelSize: Math.max(1, size * root.zm)
        font.weight: Font.Bold
        color: markColor
        selectionColor: Theme.primaryContainer
        cursorDelegate: Rectangle { width: 2; color: Theme.text }
        Keys.onReturnPressed: root.commitText()
        Keys.onEnterPressed: root.commitText()
        Keys.onEscapePressed: root.cancelText()
        onActiveFocusChanged: if (!activeFocus && visible) root.commitText()
        // Frame around the text, with room to see where it goes before typing.
        Rectangle {
            x: -8; y: -6
            z: -1
            width: Math.max(editor.contentWidth, editor.font.pixelSize) + 16
            height: editor.height + 12
            radius: 8
            color: "transparent"
            border.color: Theme.text
            border.width: 1
            opacity: 0.6
        }
    }
}

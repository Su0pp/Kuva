// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Markup over the viewer: draws the pens, arrows, boxes and text of the current edit
// (blur and pixelate are part of the picture, in Viewer.qml), and while `active` turns
// drags into new marks. Marks are in the rotated, uncropped image's pixels; see
// src/markup.h for the list and src/markup.cpp for the matching code used when saving.
Item {
    id: root
    required property Item view
    property bool active: false
    // "pen", "arrow", "box", "text", "blur" or "pixelate"
    property string tool: "pen"
    property string color: "#f7768e"
    // 0, 1 or 2: small, medium, large
    property int sizeId: 1
    signal added(var mark)
    signal typingFinished()

    readonly property var marks: view.edit.marks || []
    readonly property bool hasAnnotations: marks.some(m => m.type !== "blur" && m.type !== "pixelate")
    readonly property bool typing: editor.visible
    readonly property bool redacting: tool === "blur" || tool === "pixelate"

    // Image pixels → screen
    readonly property real zm: view.zoom
    readonly property var crop: view.shownCrop
    readonly property real ox: view.contentX - (crop ? crop.x : 0) * zm
    readonly property real oy: view.contentY - (crop ? crop.y : 0) * zm
    readonly property real fw: view.fullW
    readonly property real fh: view.fullH
    // Sizes follow the picture, so markup looks the same on a small or a huge image.
    readonly property real base: Math.max(2, Math.max(fw, fh) / 600)
    readonly property real strokeWidth: base * [1, 2, 4][sizeId]
    readonly property real textSize: Math.round(base * [10, 16, 26][sizeId])
    readonly property int block: Math.max(4, Math.round(Math.max(fw, fh) / 90))

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
    function toImage(x, y) { return { x: clamp((x - ox) / zm, 0, fw), y: clamp((y - oy) / zm, 0, fh) } }

    // The mark being drawn
    property var draft: null

    // Text: the editor opens where you click; Enter (or clicking elsewhere) places it.
    function openEditor(p) {
        editor.at = p
        editor.size = textSize
        editor.markColor = color
        editor.text = ""
        editor.visible = true
        editor.forceActiveFocus()
    }
    function commitText() {
        if (!editor.visible)
            return
        const t = editor.text.trim()
        editor.visible = false
        if (t !== "")
            added({ type: "text", color: editor.markColor, size: editor.size, x: editor.at.x, y: editor.at.y, text: t })
        typingFinished()
    }
    function cancelText() {
        if (!editor.visible)
            return
        editor.visible = false
        typingFinished()
    }
    onActiveChanged: if (!active) { commitText(); draft = null; canvas.requestPaint() }

    // Canvas needs an installed family (the saver's QFont falls back the same way).
    readonly property string fontFamily: Qt.fontFamilies().indexOf(Theme.font) >= 0 ? Theme.font : "sans-serif"
    // Ascent for text placement (the saver puts the baseline at y + ascent).
    FontMetrics { id: metrics; font.family: root.fontFamily; font.pixelSize: 100; font.weight: Font.Bold }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: root.hasAnnotations || root.draft !== null

        function penPath(ctx, pts) {
            const n = pts.length / 2
            ctx.beginPath()
            ctx.moveTo(pts[0], pts[1])
            if (n === 1) { ctx.lineTo(pts[0] + 0.01, pts[1]); return }
            for (let i = 1; i < n - 1; ++i)
                ctx.quadraticCurveTo(pts[2 * i], pts[2 * i + 1], (pts[2 * i] + pts[2 * i + 2]) / 2, (pts[2 * i + 1] + pts[2 * i + 3]) / 2)
            ctx.lineTo(pts[2 * n - 2], pts[2 * n - 1])
        }
        function drawMark(ctx, m) {
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            if (m.type === "pen") {
                ctx.strokeStyle = m.color
                ctx.lineWidth = m.width
                penPath(ctx, m.points)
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
            } else if (m.type === "box") {
                const x = Math.min(m.x, m.x + m.w), y = Math.min(m.y, m.y + m.h)
                ctx.strokeStyle = m.color
                ctx.lineWidth = m.width
                ctx.beginPath()
                ctx.roundedRect(x, y, Math.abs(m.w), Math.abs(m.h), m.width * 1.5, m.width * 1.5)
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
                ctx.fillText(m.text, m.x, by)
            }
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
            for (const m of root.marks)
                if (m.type !== "blur" && m.type !== "pixelate")
                    drawMark(ctx, m)
            const d = root.draft
            if (d) {
                if (d.type === "blur" || d.type === "pixelate") {
                    ctx.strokeStyle = Theme.text
                    ctx.lineWidth = 2 / root.zm
                    ctx.setLineDash([4, 4])
                    ctx.strokeRect(Math.min(d.x, d.x + d.w), Math.min(d.y, d.y + d.h), Math.abs(d.w), Math.abs(d.h))
                } else {
                    drawMark(ctx, d)
                }
            }
            ctx.restore()
        }
    }
    function repaint() { if (canvas.visible) canvas.requestPaint() }
    onMarksChanged: canvas.requestPaint()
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
        anchors.fill: parent
        enabled: root.active
        cursorShape: root.tool === "text" ? Qt.IBeamCursor : Qt.CrossCursor
        preventStealing: true
        property real lastX: 0
        property real lastY: 0
        onPressed: (e) => {
            if (root.typing) { root.commitText(); return }
            const p = root.toImage(e.x, e.y)
            lastX = e.x; lastY = e.y
            if (root.tool === "text") { root.openEditor(p); return }
            if (root.tool === "pen")
                root.draft = { type: "pen", color: root.color, width: root.strokeWidth, points: [p.x, p.y] }
            else if (root.tool === "arrow")
                root.draft = { type: "arrow", color: root.color, width: root.strokeWidth, x1: p.x, y1: p.y, x2: p.x, y2: p.y }
            else if (root.tool === "box")
                root.draft = { type: "box", color: root.color, width: root.strokeWidth, x: p.x, y: p.y, w: 0, h: 0 }
            else
                root.draft = { type: root.tool, block: root.block, x: p.x, y: p.y, w: 0, h: 0 }
            canvas.requestPaint()
        }
        onPositionChanged: (e) => {
            const d = root.draft
            if (!d || !pressed) return
            const p = root.toImage(e.x, e.y)
            if (d.type === "pen") {
                if (Math.hypot(e.x - lastX, e.y - lastY) < 1.5) return
                d.points.push(p.x, p.y)
            } else if (d.type === "arrow") {
                d.x2 = p.x; d.y2 = p.y
            } else {
                d.w = p.x - d.x; d.h = p.y - d.y
            }
            lastX = e.x; lastY = e.y
            canvas.requestPaint()
        }
        onReleased: {
            const d = root.draft
            root.draft = null
            if (!d) return
            const minSide = 4 / root.zm
            let ok = true
            if (d.type === "arrow")
                ok = Math.hypot(d.x2 - d.x1, d.y2 - d.y1) >= 2 * minSide
            else if (d.type !== "pen") {
                // Rects are stored with a positive size, in whole pixels for blur and pixelate.
                const x = Math.min(d.x, d.x + d.w), y = Math.min(d.y, d.y + d.h)
                d.x = x; d.y = y; d.w = Math.abs(d.w); d.h = Math.abs(d.h)
                if (d.type !== "box") {
                    d.x = Math.floor(d.x); d.y = Math.floor(d.y)
                    d.w = Math.ceil(d.w); d.h = Math.ceil(d.h)
                }
                ok = d.w >= minSide && d.h >= minSide
            }
            if (ok) root.added(d)
            canvas.requestPaint()
        }
        onCanceled: { root.draft = null; canvas.requestPaint() }
    }

    // Text being typed, at its final size and place.
    TextInput {
        id: editor
        property var at: ({ x: 0, y: 0 })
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

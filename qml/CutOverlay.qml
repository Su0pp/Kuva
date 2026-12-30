// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// Over the viewer while choosing what to keep of a picture: draws the loop around it, and
// turns drags into brush strokes, both in the picture's own pixels.
Item {
    id: root
    required property Item view
    property bool active: false
    property string tool: "loop"    // or "keep" or "erase"
    // Of the brush, in the picture's pixels.
    property real brushWidth: 40
    // The loop stays up while something is made of it.
    property bool working: false
    // `more`: Shift was held, to add to what is there.
    signal outlined(var points, bool more)
    signal stroked(var mark)

    property var loop: []           // on screen
    property bool drawing: false
    onWorkingChanged: if (!working && !drawing) clear()
    onActiveChanged: if (!active) { clear(); view.stroke = null }
    function clear() { loop = []; canvas.requestPaint() }

    Canvas {
        id: canvas
        anchors.fill: parent
        visible: root.active && root.loop.length > 0
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const p = root.loop
            if (p.length < 2) return
            const line = () => {
                ctx.beginPath()
                ctx.moveTo(p[0].x, p[0].y)
                for (let i = 1; i < p.length - 1; ++i)
                    ctx.quadraticCurveTo(p[i].x, p[i].y, (p[i].x + p[i + 1].x) / 2, (p[i].y + p[i + 1].y) / 2)
                ctx.lineTo(p[p.length - 1].x, p[p.length - 1].y)
                if (!root.drawing) ctx.closePath()
            }
            ctx.lineJoin = "round"
            ctx.lineCap = "round"
            line()
            ctx.fillStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.14)
            ctx.fill()
            ctx.strokeStyle = "rgba(22, 22, 30, 0.6)"
            ctx.lineWidth = 5
            ctx.stroke()
            ctx.strokeStyle = Theme.primary
            ctx.lineWidth = 2.5
            ctx.stroke()
            if (root.drawing) {
                // How it will close.
                ctx.beginPath()
                ctx.moveTo(p[p.length - 1].x, p[p.length - 1].y)
                ctx.lineTo(p[0].x, p[0].y)
                ctx.setLineDash([4, 4])
                ctx.lineWidth = 1.5
                ctx.stroke()
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.active && !root.working
        hoverEnabled: root.tool !== "loop"
        preventStealing: true
        cursorShape: root.tool === "loop" ? Qt.CrossCursor : Qt.BlankCursor
        property var points: []
        property real lastX: 0
        property real lastY: 0

        function add(e) {
            const p = root.view.current.toOwn(e.x, e.y)
            points.push(p.x, p.y)
            lastX = e.x; lastY = e.y
        }
        function show() {
            if (root.tool === "loop") canvas.requestPaint()
            else root.view.stroke = { type: root.tool, width: root.brushWidth, points: points.slice() }
        }
        onPressed: (e) => {
            points = []
            add(e)
            root.drawing = true
            if (root.tool === "loop") root.loop = [Qt.point(e.x, e.y)]
            show()
        }
        onPositionChanged: (e) => {
            if (!root.drawing || Math.hypot(e.x - lastX, e.y - lastY) < 2.5) return
            add(e)
            if (root.tool === "loop") root.loop.push(Qt.point(e.x, e.y))
            show()
        }
        onReleased: (e) => {
            if (!root.drawing) return
            root.drawing = false
            if (root.tool !== "loop") {
                const m = { type: root.tool, width: root.brushWidth, points: points }
                root.view.stroke = null
                root.stroked(m)
                return
            }
            const xs = root.loop.map(p => p.x), ys = root.loop.map(p => p.y)
            // A click, or a scribble too small to mean anything.
            if (root.loop.length < 6 || Math.max(...xs) - Math.min(...xs) < 14 || Math.max(...ys) - Math.min(...ys) < 14) { root.clear(); return }
            canvas.requestPaint()
            root.outlined(points, (e.modifiers & Qt.ShiftModifier) !== 0)
            if (!root.working) root.clear()
        }
        onCanceled: { root.drawing = false; root.view.stroke = null; root.clear() }
    }

    // The brush, at its size
    Rectangle {
        readonly property real d: Math.max(4, root.brushWidth * root.view.current.k)
        visible: root.active && !root.working && root.tool !== "loop" && area.containsMouse
        x: area.mouseX - d / 2
        y: area.mouseY - d / 2
        width: d; height: d
        radius: d / 2
        color: "transparent"
        border.color: root.tool === "keep" ? Theme.green : Theme.red
        border.width: 2
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.color: Qt.rgba(0, 0, 0, 0.5); border.width: 1 }
    }
}

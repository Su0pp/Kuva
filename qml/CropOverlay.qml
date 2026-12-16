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

    // Largest rect of `a` (w/h) centred on the image; whole image for a = 0.
    function fitAspect(a) {
        if (!(a > 0))
            return { x: 0, y: 0, width: fw, height: fh }
        let w = fw, h = fw / a
        if (h > fh) { h = fh; w = fh * a }
        return { x: (fw - w) / 2, y: (fh - h) / 2, width: w, height: h }
    }
    function reset(initial) {
        rect = initial ? initial : fitAspect(aspect)
    }
    function setAspect(a) {
        aspect = a
        if (a > 0) {
            // Keep the centre and the area roughly, fit inside the image.
            const cx = rect.x + rect.width / 2, cy = rect.y + rect.height / 2
            let w = Math.sqrt(rect.width * rect.height * a), h = w / a
            const s = Math.min(1, fw / w, fh / h)
            w *= s; h *= s
            rect = { x: clamp(cx - w / 2, 0, fw - w), y: clamp(cy - h / 2, 0, fh - h), width: w, height: h }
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
            model: 4
            delegate: Rectangle {
                required property int index
                readonly property bool vertical: index < 2
                x: vertical ? parent.width * (index + 1) / 3 : 0
                y: vertical ? 0 : parent.height * (index - 1) / 3
                width: vertical ? 1 : parent.width
                height: vertical ? parent.height : 1
                color: Theme.text
                opacity: root.dragging ? 0.55 : 0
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
                text: Math.round(root.rect.width) + " × " + Math.round(root.rect.height)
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
            root.rect = { x: root.clamp(r.x + dx, 0, root.fw - r.width), y: root.clamp(r.y + dy, 0, root.fh - r.height),
                          width: r.width, height: r.height }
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
                        root.rect = handle.corner ? root.dragCorner(startRect, handle.hx, handle.hy, ix, iy)
                                                  : root.dragEdge(startRect, handle.hx, handle.hy, ix, iy)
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

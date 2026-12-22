// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Colour picker over the viewer: a magnifier follows the pointer with the pixels around
// it and the colour in the middle; a click picks it. Dragging and the wheel still go to
// the viewer below.
Item {
    id: root
    required property Item view
    property bool active: false
    property bool covered: false  // the pointer is on something above
    signal picked(color colour)

    visible: active
    readonly property int cells: 11
    readonly property real cell: 12

    // The pointer as fractions of the picture
    readonly property real fx: (hover.point.position.x - view.contentX) / Math.max(1, view.contentW)
    readonly property real fy: (hover.point.position.y - view.contentY) / Math.max(1, view.contentH)
    readonly property bool inside: hover.hovered && !covered && ColourPicker.ready && fx >= 0 && fy >= 0 && fx < 1 && fy < 1
    property color current: "transparent"
    property var pixels: []
    function look() {
        if (!inside) return
        current = ColourPicker.at(fx, fy)
        pixels = ColourPicker.around(fx, fy, cells)
        lens.requestPaint()
    }
    onFxChanged: look()
    onFyChanged: look()
    onInsideChanged: look()

    HoverHandler { id: hover; enabled: root.active; cursorShape: root.inside ? Qt.CrossCursor : Qt.ArrowCursor }
    TapHandler {
        enabled: root.active
        onTapped: if (root.inside) root.picked(root.current)
    }

    Item {
        id: loupe
        readonly property real side: root.cells * root.cell
        visible: root.inside
        width: side + 12
        height: side + 12 + 34
        // Beside the pointer, on whichever side there is room.
        x: { const p = hover.point.position.x; return Math.round(p + 24 + width > root.width - 8 ? p - 24 - width : p + 24) }
        y: { const p = hover.point.position.y; return Math.round(p - 24 - height < 8 ? p + 24 : p - 24 - height) }
        Rectangle {
            anchors.fill: parent
            radius: 20
            color: Theme.surfaceHigh
            border.color: Theme.outline
            border.width: 1
        }
        Canvas {
            id: lens
            x: 6; y: 6
            width: loupe.side; height: loupe.side
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.beginPath()
                ctx.roundedRect(0, 0, width, height, 15, 15)
                ctx.clip()
                ctx.fillStyle = Theme.bgDark
                ctx.fillRect(0, 0, width, height)
                const n = root.cells, s = root.cell
                for (let i = 0; i < root.pixels.length; ++i) {
                    ctx.fillStyle = root.pixels[i]
                    ctx.fillRect((i % n) * s, Math.floor(i / n) * s, s, s)
                }
                // The pixel that counts, visible on light and dark.
                const m = Math.floor(n / 2) * s
                ctx.lineWidth = 4
                ctx.strokeStyle = "rgba(0, 0, 0, 0.7)"
                ctx.strokeRect(m, m, s, s)
                ctx.lineWidth = 2
                ctx.strokeStyle = "#ffffff"
                ctx.strokeRect(m, m, s, s)
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 9
            spacing: 8
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 16; height: 16; radius: 5
                color: root.current
                border.color: Theme.outline
                border.width: 1
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                // The long forms are in the bar; here is only room for this one.
                text: ColourPicker.text(root.current, "hex")
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
                font.weight: Font.Medium
            }
        }
    }
}

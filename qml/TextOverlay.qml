// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// "Copy text": while reading, a light sweeps down the picture; then every word found is
// highlighted and can be selected like text — drag across words, double-click for a
// line, or select everything. Word boxes come from Ocr (picture pixels, as shown).
Item {
    id: root
    required property Item view
    property bool active: false
    property bool busy: false
    property var words: []
    // Selected range in reading order (inclusive), or -1 for none.
    property int selStart: -1
    property int selEnd: -1
    readonly property bool hasSelection: selStart >= 0
    readonly property int selCount: hasSelection ? selEnd - selStart + 1 : 0

    function tint(a) { return Qt.rgba(Theme.blue.r, Theme.blue.g, Theme.blue.b, a) }
    function selectAll() { if (words.length) { selStart = 0; selEnd = words.length - 1 } }
    function clearSelection() { selStart = -1; selEnd = -1 }
    function selectedWords() { return hasSelection ? words.slice(selStart, selEnd + 1) : [] }
    onWordsChanged: clearSelection()

    // Picture pixels → screen
    readonly property real zm: view.zoom
    readonly property real ox: view.contentX
    readonly property real oy: view.contentY

    function nearest(sx, sy, limit) {
        const px = (sx - ox) / zm, py = (sy - oy) / zm
        let best = -1, bestD = Infinity
        for (let i = 0; i < words.length; ++i) {
            const w = words[i]
            const dx = Math.max(w.x - px, 0, px - (w.x + w.w))
            const dy = Math.max(w.y - py, 0, py - (w.y + w.h))
            // Being level with a word counts for more than being beside it.
            const d = Math.hypot(dx, dy * 2)
            if (d < bestD) { bestD = d; best = i }
            if (d === 0) break
        }
        return bestD * zm <= limit ? best : -1
    }

    visible: active
    opacity: active ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.medium } }

    // Everything sits inside the picture's rect on screen.
    Item {
        id: area
        x: Math.max(0, root.view.contentX)
        y: Math.max(0, root.view.contentY)
        width: Math.min(root.width, root.view.contentX + root.view.contentW) - x
        height: Math.min(root.height, root.view.contentY + root.view.contentH) - y
        clip: true

        // Dim the picture a little so the words stand out.
        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.busy ? 0.12 : root.words.length ? 0.3 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.slow } }
        }

        // Reading: a soft band of light sweeps down.
        Rectangle {
            id: sweep
            visible: root.busy
            width: parent.width
            height: Math.max(80, parent.height * 0.35)
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.75; color: root.tint(0.22) }
                GradientStop { position: 0.98; color: root.tint(0.55) }
                GradientStop { position: 1; color: "transparent" }
            }
            NumberAnimation on y {
                running: root.busy && root.visible
                from: -sweep.height
                to: area.height
                duration: 1600
                loops: Animation.Infinite
                easing.type: Easing.InOutSine
            }
        }

        Repeater {
            model: root.busy ? [] : root.words
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property bool selected: index >= root.selStart && index <= root.selEnd
                readonly property real pad: Math.max(2, modelData.h * root.zm * 0.12)
                x: root.ox - area.x + modelData.x * root.zm - pad
                y: root.oy - area.y + modelData.y * root.zm - pad
                width: modelData.w * root.zm + 2 * pad
                height: modelData.h * root.zm + 2 * pad
                radius: Math.min(8, height / 3)
                color: selected ? root.tint(0.45) : root.tint(0.14)
                border.width: 1
                border.color: root.tint(selected ? 0.9 : 0.35)
                Behavior on color { ColorAnimation { duration: Theme.fast } }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.active && !root.busy && root.words.length > 0
        cursorShape: root.nearest(mouseX, mouseY, 12) >= 0 ? Qt.IBeamCursor : Qt.ArrowCursor
        hoverEnabled: true
        preventStealing: true
        property int anchorIndex: -1
        onPressed: (e) => {
            anchorIndex = root.nearest(e.x, e.y, 12)
            if (anchorIndex < 0) { root.clearSelection(); return }
            root.selStart = anchorIndex
            root.selEnd = anchorIndex
        }
        onPositionChanged: (e) => {
            if (!pressed || anchorIndex < 0) return
            const i = root.nearest(e.x, e.y, Infinity)
            if (i < 0) return
            root.selStart = Math.min(anchorIndex, i)
            root.selEnd = Math.max(anchorIndex, i)
        }
        onDoubleClicked: (e) => {
            const i = root.nearest(e.x, e.y, 12)
            if (i < 0) return
            const line = root.words[i].line
            let a = i, b = i
            while (a > 0 && root.words[a - 1].line === line) --a
            while (b < root.words.length - 1 && root.words[b + 1].line === line) ++b
            root.selStart = a
            root.selEnd = b
        }
    }
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Window

// Small label next to its parent after a short hover. The bubble itself belongs to the
// window, above everything: inside its parent, whatever is drawn later (thumbnails, the
// next card) would cover it, and lists would cut it off.
Item {
    id: root
    property string text
    property bool shown: false
    property bool below: false
    anchors.fill: parent

    property bool open: false
    // Made the first time it is needed: there are a hundred of these, and few are ever seen.
    property var bubble: null
    Component.onDestruction: if (bubble) bubble.destroy()
    Timer {
        interval: 600
        running: root.shown && root.visible
        onTriggered: {
            if (!root.bubble) root.bubble = maker.createObject(root.Window.contentItem)
            root.bubble.place()
            root.open = true
        }
    }
    onShownChanged: if (!shown) open = false
    onVisibleChanged: if (!visible) open = false

    Component {
        id: maker
        Rectangle {
            id: bubble
            z: 1000
            property bool under: false
            function place() {
                if (!parent) return
                const p = root.mapToItem(parent, 0, 0)
                const over = p.y - height - 10, beneath = p.y + root.height + 10
                // The other side if there's no room, and never past the window's edge.
                under = root.below ? beneath + height <= parent.height - 4 : over < 4
                x = Math.round(Math.max(8, Math.min(parent.width - width - 8, p.x + (root.width - width) / 2)))
                y = Math.round(under ? beneath : over)
            }
            onWidthChanged: if (root.open) place()
            width: label.width + 20
            height: label.height + 10
            radius: Theme.radiusSmall
            color: Theme.surfaceHighest
            border.color: Theme.outline
            border.width: 1
            visible: opacity > 0
            opacity: root.open ? 1 : 0
            scale: root.open ? 1 : 0.85
            transformOrigin: under ? Item.Top : Item.Bottom
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

            Text {
                id: label
                anchors.centerIn: parent
                width: Math.min(implicitWidth, bubble.parent ? bubble.parent.width - 60 : implicitWidth)
                elide: Text.ElideMiddle
                text: root.text
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
        }
    }
}

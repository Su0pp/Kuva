// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// Small label that appears above its parent after a short hover.
Item {
    id: root
    property string text
    property bool shown: false
    property bool below: false

    x: (parent.width - width) / 2
    y: below ? parent.height + 10 : -height - 10
    width: bubble.width
    height: bubble.height
    z: 100

    property bool open: false
    Timer {
        interval: 600
        running: root.shown
        onTriggered: root.open = true
    }
    onShownChanged: if (!shown) open = false

    Rectangle {
        id: bubble
        width: label.implicitWidth + 20
        height: label.implicitHeight + 10
        radius: Theme.radiusSmall
        color: Theme.surfaceHighest
        border.color: Theme.outline
        border.width: 1
        opacity: root.open ? 1 : 0
        scale: root.open ? 1 : 0.85
        transformOrigin: root.below ? Item.Top : Item.Bottom
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

        Text {
            id: label
            anchors.centerIn: parent
            text: root.text
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textSmall
        }
    }
}

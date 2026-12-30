// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// M3 Expressive slider: a thick rounded track split around a tall, thin handle, with a
// small gap on each side of it. The handle narrows while dragged and a value bubble
// shows above it. `centered` fills from the middle (for adjustments that go both ways).
Item {
    id: root
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property real value: 0
    property bool centered: false
    property real wheelStep: Math.max(stepSize, (to - from) / 100)
    property bool resettable: false   // double-click goes back to 0
    property string valueText: Math.round(value).toString()
    signal moved(real value)
    signal released()

    implicitWidth: 240
    implicitHeight: 44

    readonly property real pos: to > from ? (value - from) / (to - from) : 0
    readonly property real zeroPos: centered ? (0 - from) / (to - from) : 0
    readonly property bool dragging: mouse.pressed
    readonly property real gap: 6
    readonly property real handleW: dragging ? 3 : 4
    readonly property real hx: pos * width

    // Track: [start, active, end] segments around the handle. Centred sliders keep the
    // active part between the centre and the handle.
    readonly property real zx: zeroPos * width
    readonly property bool handleRight: !centered || hx >= zx
    readonly property var segs: centered
        ? (handleRight ? [[0, zx - 2, false], [zx, hx - gap, true], [hx + gap, width, false]]
                 : [[0, hx - gap, false], [hx + gap, zx, true], [zx + 2, width, false]])
        : [[0, hx - gap, true], [hx + gap, width, false]]
    Repeater {
        model: root.segs
        delegate: Rectangle {
            required property var modelData
            x: modelData[0]
            width: Math.max(0, modelData[1] - modelData[0])
            visible: width > 0.5
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            height: 16
            radius: Math.min(8, width / 2)
            color: modelData[2] ? Theme.primary : Theme.secondaryContainer
        }
    }
    // Centre mark for centred sliders
    Rectangle {
        visible: root.centered
        x: root.zeroPos * root.width - 2
        width: 4; height: 4; radius: 2
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.primaryText
        opacity: 0.6
    }
    // Handle
    Rectangle {
        x: root.hx - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: root.handleW
        height: 44
        radius: width / 2
        color: Theme.primary
        Behavior on width { NumberAnimation { duration: Theme.fast } }
    }
    // Value bubble
    Rectangle {
        x: Math.max(0, Math.min(root.width - width, root.hx - width / 2))
        y: -height - 4
        width: bubbleText.implicitWidth + 20
        height: 30
        radius: 15
        color: Theme.text
        opacity: root.dragging ? 1 : 0
        scale: root.dragging ? 1 : 0.7
        transformOrigin: Item.Bottom
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        Text {
            id: bubbleText
            anchors.centerIn: parent
            text: root.valueText
            color: Theme.bgDark
            font.family: Theme.font
            font.pixelSize: Theme.textSmall + 1
            font.weight: Font.Medium
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.topMargin: -6
        anchors.bottomMargin: -6
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        function setFrom(x) {
            let v = root.from + Math.max(0, Math.min(1, x / root.width)) * (root.to - root.from)
            if (root.stepSize > 0)
                v = Math.round(v / root.stepSize) * root.stepSize
            v = Math.max(root.from, Math.min(root.to, v))
            if (v !== root.value)
                root.moved(v)
        }
        onPressed: (m) => setFrom(m.x)
        onPositionChanged: (m) => { if (pressed) setFrom(m.x) }
        onReleased: root.released()
        onDoubleClicked: if (root.resettable) root.moved(0)
        onWheel: (w) => {
            const d = (w.angleDelta.y > 0 ? 1 : -1) * root.wheelStep
            root.moved(Math.max(root.from, Math.min(root.to, root.value + d)))
        }
    }
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// Any colour, for markup: a square of shades, a strip of hues, a hex field, and the colours
// last taken with the colour picker. Changes show at once.
Item {
    id: root
    property bool open: false
    // Bottom middle of the card, in this item's coordinates.
    property point anchorPoint: Qt.point(0, 0)
    property var recent: []
    readonly property bool typing: hex.focused
    signal picked(string colour)
    signal closed()

    property real hue: 0
    property real sat: 1
    property real val: 1
    readonly property color colour: Qt.hsva(hue, sat, val, 1)

    // Greys have no hue of their own: the strip stays where it was.
    function take(c) {
        if (c.hsvHue >= 0) hue = c.hsvHue
        sat = c.hsvSaturation
        val = c.hsvValue
    }
    function show(p, c) { anchorPoint = p; take(Qt.color(c)); hex.text = c; open = true }
    function close() { if (!open) return; open = false; closed() }
    function changed() { hex.text = colour.toString(); picked(colour.toString()) }
    // While typing only the full six digits count, or "00f" would never become "00ffcc".
    function typed(done) {
        const t = hex.text.trim().replace(/^#?/, "#")
        if (!/^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(t)) return false
        if (!done && t.length < 7) return false
        const c = Qt.color(t)
        take(c)
        picked(c.toString())
        return true
    }

    visible: card.opacity > 0
    MouseArea {
        anchors.fill: parent
        enabled: root.open
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
        onWheel: root.close()
    }

    component Knob: Rectangle {
        property bool held: false
        width: held ? 26 : 22
        height: width
        radius: width / 2
        border.color: "#ffffff"
        border.width: 3
        Behavior on width { NumberAnimation { duration: Theme.fast } }
        Rectangle { anchors.fill: parent; anchors.margins: -1; radius: width / 2; color: "transparent"; border.color: Qt.rgba(0, 0, 0, 0.45); border.width: 1 }
    }

    Rectangle {
        id: card
        width: 268
        height: content.implicitHeight + 32
        x: Math.max(8, Math.min(root.width - width - 8, root.anchorPoint.x - width / 2))
        y: Math.max(8, root.anchorPoint.y - height)
        radius: Theme.radiusXL - 6
        color: Theme.surfaceHigh
        border.color: Theme.outlineDim
        border.width: 1
        transformOrigin: Item.Bottom
        opacity: root.open ? 1 : 0
        scale: root.open ? 1 : 0.8
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Column {
            id: content
            x: 16; y: 16
            width: parent.width - 32
            spacing: 14

            Item {
                width: parent.width
                height: 160
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radiusMedium
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#ffffff" }
                        GradientStop { position: 1; color: Qt.hsva(root.hue, 1, 1, 1) }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radiusMedium
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#00000000" }
                        GradientStop { position: 1; color: "#ff000000" }
                    }
                }
                Knob {
                    held: shades.pressed
                    x: root.sat * parent.width - width / 2
                    y: (1 - root.val) * parent.height - height / 2
                    color: root.colour
                }
                MouseArea {
                    id: shades
                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: Qt.CrossCursor
                    function at(m) {
                        root.sat = Math.max(0, Math.min(1, m.x / width))
                        root.val = 1 - Math.max(0, Math.min(1, m.y / height))
                        root.changed()
                    }
                    onPressed: (m) => at(m)
                    onPositionChanged: (m) => at(m)
                }
            }

            Item {
                width: parent.width
                height: 22
                Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: 3
                    anchors.bottomMargin: 3
                    radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0 / 6; color: "#ff0000" }
                        GradientStop { position: 1 / 6; color: "#ffff00" }
                        GradientStop { position: 2 / 6; color: "#00ff00" }
                        GradientStop { position: 3 / 6; color: "#00ffff" }
                        GradientStop { position: 4 / 6; color: "#0000ff" }
                        GradientStop { position: 5 / 6; color: "#ff00ff" }
                        GradientStop { position: 6 / 6; color: "#ff0000" }
                    }
                }
                Knob {
                    held: hues.pressed
                    x: root.hue * parent.width - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Qt.hsva(root.hue, 1, 1, 1)
                }
                MouseArea {
                    id: hues
                    anchors.fill: parent
                    anchors.topMargin: -4
                    anchors.bottomMargin: -4
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    function at(m) { root.hue = Math.max(0, Math.min(0.9999, m.x / width)); root.changed() }
                    onPressed: (m) => at(m)
                    onPositionChanged: (m) => at(m)
                }
            }

            Row {
                spacing: 10
                Rectangle {
                    width: 44; height: 44
                    radius: Theme.radiusMedium
                    color: root.colour
                    border.color: Theme.outline
                    border.width: 1
                }
                TextField {
                    id: hex
                    width: content.width - 54
                    placeholder: "#7aa2f7"
                    onEdited: root.typed(false)
                    onAccepted: if (root.typed(true)) root.close()
                }
            }

            Column {
                visible: root.recent.length > 0
                width: parent.width
                spacing: 8
                Text {
                    text: qsTr("From the colour picker")
                    color: Theme.textMuted
                    font.family: Theme.font
                    font.pixelSize: Theme.textSmall
                    font.weight: Font.Medium
                }
                Row {
                    spacing: 6
                    Repeater {
                        model: root.recent
                        delegate: Rectangle {
                            id: dot
                            required property string modelData
                            // (Picked colours may be see-through; markup is not.)
                            readonly property color solid: { const c = Qt.color(modelData); return Qt.rgba(c.r, c.g, c.b, 1) }
                            width: 22; height: 22
                            radius: dotMouse.pressed ? 6 : 11
                            color: solid
                            border.color: Theme.outline
                            border.width: 1
                            Behavior on radius { NumberAnimation { duration: Theme.fast } }
                            MouseArea {
                                id: dotMouse
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.take(dot.solid); root.changed() }
                            }
                        }
                    }
                }
            }
        }
    }
}

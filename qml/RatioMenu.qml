// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// More crop ratios: a few common ones, the connected monitors' and your own.
Item {
    id: root
    property bool open: false
    // Bottom middle of the card, in this item's coordinates.
    property point anchorPoint: Qt.point(0, 0)
    property string current: ""
    // Your own, as [w, h], kept between runs.
    property var own: {
        try { return JSON.parse(String(Settings.value("crop/ratios", "[]"))) } catch (e) { return [] }
    }
    readonly property bool typing: field.focused
    signal picked(real w, real h, string label)

    function show(p) { anchorPoint = p; monitors = Actions.monitorSizes(); field.text = ""; open = true }
    function close() { open = false; closed() }
    signal closed()
    property var monitors: []

    // "21:9", "21/9", "2560x1440", "2.39"
    function parse(t) {
        const m = t.trim().replace(/,/g, ".").match(/^(\d+(?:\.\d+)?)(?:\s*[:\/x×]\s*(\d+(?:\.\d+)?))?$/i)
        if (!m) return null
        const w = Number(m[1]), h = m[2] === undefined ? 1 : Number(m[2])
        return w > 0 && h > 0 && w / h <= 20 && h / w <= 20 ? [w, h] : null
    }
    function choose(w, h) { open = false; closed(); picked(w, h, w + ":" + h) }
    function keep(list) { own = list; Settings.setValue("crop/ratios", JSON.stringify(list)) }
    function add() {
        const r = parse(field.text)
        if (!r) return
        keep([r].concat(own.filter(o => o[0] !== r[0] || o[1] !== r[1])).slice(0, 5))
        choose(r[0], r[1])
    }

    visible: card.opacity > 0
    MouseArea {
        anchors.fill: parent
        enabled: root.open
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
        onWheel: root.close()
    }

    component Entry: Item {
        id: entry
        property string label
        property string hint
        property bool removable: false
        property bool chosen: false
        signal clicked()
        signal removed()
        width: parent ? parent.width : 0
        height: 38
        Rectangle {
            anchors.fill: parent
            radius: em.pressed ? Theme.radiusSmall : Theme.radiusMedium
            color: entry.chosen ? Theme.primaryContainer : Theme.text
            opacity: entry.chosen ? 1 : em.pressed ? 0.14 : em.containsMouse ? 0.08 : 0
            Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        }
        Text {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            text: entry.label
            color: entry.chosen ? Theme.primaryContainerText : Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textBody
        }
        MouseArea {
            id: em
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: entry.clicked()
        }
        Text {
            visible: !entry.removable
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: entry.hint
            color: entry.chosen ? Theme.primaryContainerText : Theme.textMuted
            font.family: Theme.font
            font.pixelSize: Theme.textSmall
        }
        IconButton {
            visible: entry.removable
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            size: 32
            iconSize: 16
            icon: Icons.close
            tip: qsTr("Remove")
            onClicked: entry.removed()
        }
    }
    component Heading: Text {
        leftPadding: 14
        topPadding: 10
        bottomPadding: 4
        color: Theme.textMuted
        font.family: Theme.font
        font.pixelSize: Theme.textSmall
        font.weight: Font.Medium
    }

    Rectangle {
        id: card
        width: 268
        height: list.implicitHeight + 20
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
            id: list
            x: 6; y: 6
            width: parent.width - 12
            Repeater {
                model: [[5, 4], [7, 5], [2, 1], [21, 9]]
                delegate: Entry {
                    required property var modelData
                    label: modelData[0] + ":" + modelData[1]
                    chosen: root.current === label
                    onClicked: root.choose(modelData[0], modelData[1])
                }
            }
            Heading { text: root.monitors.length === 1 ? qsTr("Your monitor") : qsTr("Your monitors") }
            Repeater {
                model: root.monitors
                delegate: Entry {
                    required property var modelData
                    label: modelData.name
                    hint: modelData.width + " × " + modelData.height
                    chosen: root.current === modelData.width + ":" + modelData.height
                    onClicked: root.choose(modelData.width, modelData.height)
                }
            }
            Heading { text: qsTr("Your own") }
            Repeater {
                model: root.own
                delegate: Entry {
                    required property var modelData
                    label: modelData[0] + ":" + modelData[1]
                    removable: true
                    chosen: root.current === label
                    onClicked: root.choose(modelData[0], modelData[1])
                    onRemoved: root.keep(root.own.filter(o => o !== modelData && (o[0] !== modelData[0] || o[1] !== modelData[1])))
                }
            }
            Row {
                x: 8
                topPadding: 4
                spacing: 6
                TextField {
                    id: field
                    width: list.width - 16 - 50
                    placeholder: qsTr("e.g. 16:10 or 2.39")
                    onAccepted: root.add()
                }
                IconButton {
                    anchors.verticalCenter: field.verticalCenter
                    icon: Icons.check
                    tip: qsTr("Use it")
                    enabled: root.parse(field.text) !== null
                    onClicked: root.add()
                }
            }
        }
    }
}

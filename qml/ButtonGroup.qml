// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// M3 Expressive button group: a row of pill buttons; the selected one morphs to a
// squarer shape on a filled container, and buttons squeeze while pressed.
Row {
    id: root
    property var options: []   // [{ id, label }]
    property var value
    signal picked(var id)
    spacing: 4

    Repeater {
        model: root.options
        delegate: Item {
            id: opt
            required property var modelData
            readonly property bool selected: modelData.id === root.value
            width: label.implicitWidth + (selected ? 46 : 32)
            height: 40
            Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

            Rectangle {
                anchors.centerIn: parent
                width: parent.width * (mouse.pressed ? 0.94 : 1)
                height: parent.height * (mouse.pressed ? 0.92 : 1)
                radius: mouse.pressed ? Theme.radiusSmall : opt.selected ? Theme.radiusMedium : height / 2
                color: opt.selected ? Theme.primaryContainer : Theme.surfaceHigh
                Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on color { ColorAnimation { duration: Theme.fast } }
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: Theme.text
                    opacity: mouse.pressed ? 0.12 : mouse.containsMouse ? 0.06 : 0
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 4
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    path: Icons.check
                    size: opt.selected ? 16 : 0
                    visible: size > 0.5
                    color: Theme.primaryContainerText
                    Behavior on size { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                }
                Text {
                    id: label
                    anchors.verticalCenter: parent.verticalCenter
                    text: opt.modelData.label
                    color: opt.selected ? Theme.primaryContainerText : Theme.textDim
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                    font.weight: opt.selected ? Font.Medium : Font.Normal
                }
            }
            MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.picked(opt.modelData.id)
            }
        }
    }
}

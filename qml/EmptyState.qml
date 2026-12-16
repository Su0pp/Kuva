// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// Shown when no image is open. Reacts when a file is dragged over the window.
Item {
    id: root
    property bool dropping: false
    signal openRequested()

    Column {
        anchors.centerIn: parent
        spacing: 20

        Item {
            width: 132; height: 132
            anchors.horizontalCenter: parent.horizontalCenter

            ExpressiveShape {
                id: cookie
                anchors.centerIn: parent
                width: 132; height: 132
                color: root.dropping ? Theme.primaryContainer : Theme.surfaceHigh
                lobesA: 9; depthA: 0.07
                lobesB: 4; depthB: 0.14
                morph: root.dropping ? 1 : 0
                scale: root.dropping ? 1.12 : 1
                Behavior on morph { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
                Behavior on scale { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on color { ColorAnimation { duration: Theme.medium } }
                // Turns only while a file is dragged over the window: an endless animation
                // would redraw the window every frame while nothing is open.
                NumberAnimation on spin { from: 0; to: 360; duration: 6000; loops: Animation.Infinite; running: root.visible && root.dropping }
            }
            Icon {
                anchors.centerIn: parent
                path: root.dropping ? Icons.open : Icons.image
                size: 52
                color: root.dropping ? Theme.primaryContainerText : Theme.blue
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.dropping ? qsTr("Drop to open") : qsTr("No image open")
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textHeadline
            font.weight: Font.Medium
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Drop an image or a folder here, or open one")
            color: Theme.textMuted
            font.family: Theme.font
            font.pixelSize: Theme.textBody
        }

        // Filled button
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: btn.width; height: 52
            Rectangle {
                id: btn
                anchors.centerIn: parent
                width: btnRow.implicitWidth + 48
                height: 48 * (mouse.pressed ? 0.94 : 1)
                radius: mouse.pressed ? Theme.radiusMedium : height / 2
                color: Theme.primary
                Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: Theme.primaryText
                    opacity: mouse.pressed ? 0.14 : mouse.containsMouse ? 0.08 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                }
                Row {
                    id: btnRow
                    anchors.centerIn: parent
                    spacing: 8
                    Icon { path: Icons.open; size: 20; color: Theme.primaryText; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Open image")
                        color: Theme.primaryText
                        font.family: Theme.font
                        font.pixelSize: Theme.textBody
                        font.weight: Font.Medium
                    }
                }
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openRequested()
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Ctrl+O")
            color: Theme.textFaint
            font.family: Theme.font
            font.pixelSize: Theme.textSmall
        }
    }
}

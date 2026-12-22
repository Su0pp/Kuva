// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// M3 filter chip: outlined, and filled with a check (or its icon) while on.
Rectangle {
    id: chip
    property string text
    property string count: ""
    property string icon: ""
    property bool on: false
    signal clicked()

    implicitWidth: row.implicitWidth + (mark.visible ? 24 : 28)
    implicitHeight: 32
    radius: on ? 12 : Theme.radiusSmall
    color: on ? Theme.primaryContainer : mouse.containsMouse ? Theme.surfaceHigh : "transparent"
    border.width: on ? 0 : 1
    border.color: Theme.outline
    scale: mouse.pressed ? 0.95 : 1
    Behavior on color { ColorAnimation { duration: Theme.fast } }
    Behavior on radius { NumberAnimation { duration: Theme.medium } }
    Behavior on scale { NumberAnimation { duration: Theme.fast } }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Icon {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            visible: chip.on || chip.icon !== ""
            path: chip.on ? Icons.check : chip.icon
            size: 16
            color: chip.on ? Theme.primaryContainerText : Theme.textDim
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: chip.text
            color: chip.on ? Theme.primaryContainerText : Theme.textDim
            font.family: Theme.font
            font.pixelSize: Theme.textSmall + 1
            font.weight: chip.on ? Font.Medium : Font.Normal
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: chip.count !== ""
            text: chip.count
            color: chip.on ? Theme.primaryContainerText : Theme.textFaint
            opacity: chip.on ? 0.7 : 1
            font.family: Theme.font
            font.pixelSize: Theme.textSmall
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.clicked()
    }
}

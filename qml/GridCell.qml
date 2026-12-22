// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// One image in the grid or among the duplicates: thumbnail, name, and the circle that
// selects it. The size of the thumbnail follows the width.
Item {
    id: cell
    property string path
    property bool shown: false      // the image being viewed
    property bool focused: false    // keyboard focus
    property bool selected: false
    property bool selecting: false  // something is selected somewhere: show every circle
    property string folder: ""      // a second line under the name
    property string note: ""        // a small label on the thumbnail
    signal clicked(int modifiers)
    signal circled(int modifiers)

    // Selected cells sit on a tonal plate; the circle fills in with a check.
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 6
        width: cell.width - 12
        height: width
        radius: 0.14 * width
        color: Theme.primaryContainer
        opacity: cell.selected ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
    }
    Item {
        id: frame
        anchors.horizontalCenter: parent.horizontalCenter
        y: 6
        width: cell.width - 12
        height: width
        scale: mouse.pressed ? 0.95 : cell.selected ? 0.86 : mouse.containsMouse ? 1.03 : 1
        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

        Thumb {
            anchors.fill: parent
            side: width
            path: cell.path
            radiusPct: 12
        }
        Rectangle {
            anchors.fill: parent
            radius: 0.12 * width
            color: Theme.primary
            opacity: cell.selected ? 0.28 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
        // Ring for the image being viewed (solid) and the keyboard focus (outline).
        Rectangle {
            anchors.fill: parent
            anchors.margins: -5
            radius: (cell.shown ? 0.17 : 0.14) * parent.width + 5
            color: "transparent"
            border.width: cell.shown ? 3 : 2
            border.color: cell.shown ? Theme.primary : Theme.outline
            opacity: cell.shown || cell.focused ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        }
        Rectangle {
            visible: cell.note !== ""
            anchors { right: parent.right; bottom: parent.bottom; margins: 8 }
            width: noteText.implicitWidth + 16
            height: 24
            radius: 12
            color: Theme.primary
            Text {
                id: noteText
                anchors.centerIn: parent
                text: cell.note
                color: Theme.primaryText
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
                font.weight: Font.Medium
            }
        }
    }
    Text {
        id: nameText
        anchors.top: frame.bottom
        anchors.topMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        width: frame.width
        horizontalAlignment: Text.AlignHCenter
        text: cell.path.substring(cell.path.lastIndexOf("/") + 1)
        color: cell.shown ? Theme.blue : Theme.textMuted
        font.family: Theme.font
        font.pixelSize: Theme.textSmall
        elide: Text.ElideMiddle
    }
    Text {
        visible: cell.folder !== ""
        anchors.top: nameText.bottom
        anchors.topMargin: 1
        anchors.horizontalCenter: parent.horizontalCenter
        width: frame.width
        horizontalAlignment: Text.AlignHCenter
        text: cell.folder
        color: Theme.textFaint
        font.family: Theme.font
        font.pixelSize: Theme.textSmall - 1
        elide: Text.ElideLeft
    }
    MouseArea {
        id: mouse
        anchors.fill: frame
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => cell.clicked(m.modifiers)
    }
    Rectangle {
        x: 14; y: 14
        width: 26; height: 26
        radius: cell.selected ? 9 : 13
        color: cell.selected ? Theme.primary : Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, circleMouse.containsMouse ? 0.75 : 0.5)
        border.width: cell.selected ? 0 : 2
        border.color: Theme.text
        visible: opacity > 0
        opacity: cell.selected || cell.selecting || mouse.containsMouse || circleMouse.containsMouse ? 1 : 0
        scale: circleMouse.pressed ? 0.85 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        Behavior on scale { NumberAnimation { duration: Theme.fast } }
        Icon {
            anchors.centerIn: parent
            path: Icons.check_bold
            size: 16
            color: Theme.primaryText
            visible: cell.selected
        }
        MouseArea {
            id: circleMouse
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: (m) => cell.circled(m.modifiers)
        }
    }
}

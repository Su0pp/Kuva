// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// M3 Expressive text button: "filled" (primary), "tonal" or "text". Squeezes into a
// squarer shape while pressed.
Item {
    id: root
    property string text
    property string icon
    property string kind: "filled"
    property bool enabled: true
    property bool busy: false
    property color accent: Theme.primary
    signal clicked()

    implicitWidth: content.implicitWidth + 40
    implicitHeight: 40
    opacity: enabled ? 1 : 0.38

    readonly property color fill: kind === "filled" ? accent
                                : kind === "tonal" ? Theme.secondaryContainer : "transparent"
    readonly property color ink: kind === "filled" ? Theme.primaryText
                               : kind === "tonal" ? Theme.secondaryContainerText : accent

    Rectangle {
        id: shape
        anchors.centerIn: parent
        width: parent.width * (mouse.pressed ? 0.95 : 1)
        height: parent.height * (mouse.pressed ? 0.92 : 1)
        radius: mouse.pressed ? Theme.radiusSmall + 2 : height / 2
        color: root.fill
        Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        Behavior on color { ColorAnimation { duration: Theme.medium } }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.ink
            opacity: mouse.pressed ? 0.14 : mouse.containsMouse ? 0.08 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
    }
    Row {
        id: content
        anchors.centerIn: parent
        spacing: 8
        Item {
            visible: root.icon !== "" || root.busy
            width: 18; height: 18
            anchors.verticalCenter: parent.verticalCenter
            Icon { anchors.centerIn: parent; visible: !root.busy; path: root.icon; size: 18; color: root.ink }
            Loader {
              anchors.fill: parent
              active: root.busy
              sourceComponent: ExpressiveShape {
                color: root.ink
                lobesA: 8; depthA: 0.1; lobesB: 4; depthB: 0.16
                SequentialAnimation on morph {
                    running: root.busy; loops: Animation.Infinite
                    NumberAnimation { to: 1; duration: 500; easing.type: Easing.InOutCubic }
                    NumberAnimation { to: 0; duration: 500; easing.type: Easing.InOutCubic }
                }
                NumberAnimation on spin { running: root.busy; loops: Animation.Infinite; from: 0; to: 360; duration: 1400 }
              }
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.ink
            font.family: Theme.font
            font.pixelSize: Theme.textBody
            font.weight: Font.Medium
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.enabled && !root.busy) root.clicked()
    }
}

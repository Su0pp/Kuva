// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// M3 filled text field: a tonal box with an underline that grows when focused.
Item {
    id: root
    property alias text: input.text
    property alias validator: input.validator
    property alias inputMethodHints: input.inputMethodHints
    property string placeholder
    property string suffix
    readonly property bool focused: input.activeFocus
    signal accepted()
    signal edited()
    function selectAll() { input.selectAll() }
    function focusField() { input.forceActiveFocus() }

    implicitWidth: 220
    implicitHeight: 44

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMedium
        color: Theme.surfaceHighest
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: parent.radius / 2
            anchors.rightMargin: parent.radius / 2
            height: input.activeFocus ? 2 : 1
            color: input.activeFocus ? Theme.primary : Theme.outline
            Behavior on color { ColorAnimation { duration: Theme.fast } }
        }
    }
    TextInput {
        id: input
        anchors.left: parent.left
        anchors.right: suffixText.left
        anchors.leftMargin: 14
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.text
        selectionColor: Theme.primaryContainer
        selectedTextColor: Theme.primaryContainerText
        font.family: Theme.font
        font.pixelSize: Theme.textBody
        clip: true
        selectByMouse: true
        onAccepted: root.accepted()
        onTextEdited: root.edited()
        Keys.onEscapePressed: (e) => { focus = false; e.accepted = true }
        Text {
            anchors.fill: parent
            visible: input.text === "" && !input.activeFocus
            text: root.placeholder
            color: Theme.textFaint
            font: input.font
            verticalAlignment: Text.AlignVCenter
        }
    }
    Text {
        id: suffixText
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        text: root.suffix
        color: Theme.textMuted
        font.family: Theme.font
        font.pixelSize: Theme.textBody
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        acceptedButtons: Qt.NoButton
    }
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Colour adjustments in edit mode: a slider each, from -100 to 100, that the viewer shows
// as you drag, levels and curves, and buttons to let Kuva choose or to carry them over to another image.
Rectangle {
    id: pane
    // The current adjustments ({ exposure, … }) or null for none.
    property var adj: null
    // True while the compare button is held: show the original colours.
    readonly property bool comparing: compareButton.pressed
    signal adjusted(string key, var value)
    signal released()
    signal resetRequested()
    signal closeRequested()
    signal autoRequested()
    signal copyRequested()
    signal pasteRequested()
    property bool canPaste: false
    // The image being adjusted, for the histogram behind the curves.
    property string path: ""

    color: Theme.bg
    readonly property var items: [
        { key: "exposure", name: qsTr("Exposure"), icon: Icons.exposure },
        { key: "brightness", name: qsTr("Brightness"), icon: Icons.sun },
        { key: "contrast", name: qsTr("Contrast"), icon: Icons.contrast },
        { key: "highlights", name: qsTr("Highlights"), icon: Icons.highlights },
        { key: "shadows", name: qsTr("Shadows"), icon: Icons.shadows },
        { key: "saturation", name: qsTr("Saturation"), icon: Icons.saturation },
        { key: "warmth", name: qsTr("Warmth"), icon: Icons.warmth },
        { key: "sharpness", name: qsTr("Sharpness"), icon: Icons.sharpness }
    ]
    function valueOf(key) { return adj && adj[key] !== undefined ? adj[key] : 0 }
    function signedText(v) { v = Math.round(v); return v > 0 ? "+" + v : v.toString() }

    // Left edge line
    Rectangle { width: 1; height: parent.height; color: Theme.outlineDim }
    // Clicks on the pane stay on the pane.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }

    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 64
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Adjust")
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textHeadline - 4
            font.weight: Font.Medium
        }
        TextButton {
            anchors.right: closeButton.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            kind: "tonal"
            icon: Icons.auto_fix
            text: qsTr("Auto")
            onClicked: pane.autoRequested()
        }
        IconButton {
            id: closeButton
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.close
            tip: qsTr("Close (A)")
            tipBelow: true
            onClicked: pane.closeRequested()
        }
    }

    Flickable {
        id: flick
        anchors.top: header.bottom
        anchors.topMargin: 0
        anchors.bottom: footer.top
        anchors.bottomMargin: 8
        x: 12
        width: parent.width - 24
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: col
            width: flick.width
            spacing: 8

            CurvesCard {
                width: col.width
                path: pane.path
                adj: pane.adj
                onAdjusted: (key, value) => pane.adjusted(key, value)
                onReleased: pane.released()
            }

            Repeater {
                model: pane.items
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property real value: pane.valueOf(modelData.key)
                    width: col.width
                    height: 86
                    radius: Theme.radiusXL - 8
                    color: Theme.surface

                    Row {
                        x: 16; y: 14
                        spacing: 8
                        Icon {
                            path: card.modelData.icon
                            size: 18
                            color: card.value !== 0 ? Theme.blue : Theme.textDim
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.modelData.name
                            color: Theme.text
                            font.family: Theme.font
                            font.pixelSize: Theme.textBody
                            font.weight: Font.Medium
                        }
                    }
                    // The value; click it to put this one back to 0.
                    Rectangle {
                        id: chip
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        y: 10
                        height: 28
                        width: Math.max(44, valueText.implicitWidth + 20)
                        radius: 14
                        color: card.value !== 0 ? (chipMouse.containsMouse ? Theme.secondaryContainer : Theme.surfaceHigh) : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                        Text {
                            id: valueText
                            anchors.centerIn: parent
                            text: pane.signedText(card.value)
                            color: card.value !== 0 ? Theme.text : Theme.textDim
                            font.family: Theme.font
                            font.pixelSize: Theme.textSmall + 1
                        }
                        MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: card.value !== 0
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { pane.adjusted(card.modelData.key, 0); pane.released() }
                        }
                        Tooltip { text: qsTr("Reset"); shown: chipMouse.containsMouse; below: true }
                    }
                    Slider {
                        x: 18
                        y: 46
                        width: parent.width - 36
                        from: -100
                        to: 100
                        centered: true
                        value: card.value
                        valueText: pane.signedText(value)
                        onMoved: (v) => pane.adjusted(card.modelData.key, v)
                        onReleased: pane.released()
                    }
                }
            }
        }
    }

    Row {
        id: footer
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        x: 20
        spacing: 8
        TextButton {
            anchors.verticalCenter: parent.verticalCenter
            kind: "tonal"
            icon: Icons.reset
            text: qsTr("Reset")
            enabled: pane.adj !== null
            onClicked: pane.resetRequested()
        }
        IconButton {
            id: compareButton
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.compare_hold
            enabled: pane.adj !== null
            checked: pressed
            tip: qsTr("Hold to see the original (\\)")
        }
        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.copy
            enabled: pane.adj !== null
            tip: qsTr("Copy these adjustments (Ctrl+Shift+C)")
            onClicked: pane.copyRequested()
        }
        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.paste
            enabled: pane.canPaste
            tip: qsTr("Paste adjustments from another image (Ctrl+Shift+V)")
            onClicked: pane.pasteRequested()
        }
    }
}

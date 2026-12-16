// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Every image in the folder as a grid of thumbnails. Click or Enter opens one.
Rectangle {
    id: page
    property bool open: false
    signal closeRequested()
    signal picked(int index)

    color: Theme.bgDark
    visible: opacity > 0
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.97
    Behavior on opacity { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }

    function show() {
        open = true
        grid.currentIndex = Math.max(0, ImageList.currentIndex)
        grid.positionViewAtIndex(grid.currentIndex, GridView.Center)
        grid.forceActiveFocus()
    }

    // Swallow clicks and wheel so nothing behind reacts.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }

    // ---- Header ----
    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 76

        IconButton {
            id: back
            anchors.left: parent.left
            anchors.leftMargin: Theme.edge - 4
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.back
            tip: qsTr("Back to the image (Esc)")
            tipBelow: true
            onClicked: page.closeRequested()
        }
        Column {
            anchors.left: back.right
            anchors.leftMargin: 10
            anchors.right: sortRow.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: {
                    const f = ImageList.folder
                    return f === "/" ? "/" : f.substring(f.lastIndexOf("/") + 1)
                }
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textTitle + 2
                font.weight: Font.Medium
                elide: Text.ElideMiddle
            }
            Text {
                text: ImageList.count === 1 ? qsTr("1 image") : qsTr("%1 images").arg(ImageList.count)
                color: Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
        }
        Row {
            id: sortRow
            anchors.right: parent.right
            anchors.rightMargin: Theme.edge
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                options: [{ id: 0, label: qsTr("Name") }, { id: 1, label: qsTr("Size") },
                          { id: 2, label: qsTr("Date") }, { id: 3, label: qsTr("Type") }]
                value: ImageList.sortKey
                onPicked: (id) => ImageList.sortKey = id
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: ImageList.sortAscending ? Icons.sort_asc : Icons.sort_desc
                tip: ImageList.sortAscending ? qsTr("Ascending") : qsTr("Descending")
                tipBelow: true
                onClicked: ImageList.sortAscending = !ImageList.sortAscending
            }
        }
    }

    // ---- Grid ----
    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
        anchors.leftMargin: Theme.edge - 6
        anchors.rightMargin: Theme.edge - 6
        clip: true
        // No model while hidden: a hidden GridView still creates its cells, and every cell
        // would load a thumbnail texture for nothing.
        model: page.visible ? ImageList.paths : []
        focus: page.open
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        // Cells of about 180 px that always fill the width exactly.
        readonly property int columns: Math.max(2, Math.floor(width / 180))
        cellWidth: Math.floor(width / columns)
        cellHeight: cellWidth + 26
        bottomMargin: Theme.edge
        cacheBuffer: cellHeight * 2
        highlightFollowsCurrentItem: false

        Keys.onReturnPressed: page.picked(currentIndex)
        Keys.onEnterPressed: page.picked(currentIndex)

        delegate: Item {
            id: cell
            required property string modelData
            required property int index
            readonly property bool isShown: index === ImageList.currentIndex
            readonly property bool isFocus: index === grid.currentIndex && grid.activeFocus
            width: grid.cellWidth
            height: grid.cellHeight

            Item {
                id: frame
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                width: cell.width - 12
                height: width
                scale: mouse.pressed ? 0.95 : mouse.containsMouse ? 1.03 : 1
                Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

                Thumb {
                    anchors.fill: parent
                    side: width
                    path: cell.modelData
                    radiusPct: 12
                }
                // Ring for the image being viewed (solid) and the keyboard focus (outline).
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -5
                    radius: (cell.isShown ? 0.17 : 0.14) * parent.width + 5
                    color: "transparent"
                    border.width: cell.isShown ? 3 : 2
                    border.color: cell.isShown ? Theme.primary : Theme.outline
                    opacity: cell.isShown || cell.isFocus ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                }
            }
            Text {
                anchors.top: frame.bottom
                anchors.topMargin: 6
                anchors.horizontalCenter: parent.horizontalCenter
                width: frame.width
                horizontalAlignment: Text.AlignHCenter
                text: cell.modelData.substring(cell.modelData.lastIndexOf("/") + 1)
                color: cell.isShown ? Theme.blue : Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
                elide: Text.ElideMiddle
            }
            MouseArea {
                id: mouse
                anchors.fill: frame
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: page.picked(cell.index)
            }
        }
    }
}

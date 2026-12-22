// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Groups of images that look the same (see Duplicates), each on a card. Selecting works
// as in the grid; `page` is the GridPage that holds the selection.
Item {
    id: view
    required property var page
    property real bottomRoom: 0

    // The same number of columns on every card, about 170 px each.
    readonly property int columns: Math.max(2, Math.floor((width - 2 * Theme.edge - 24) / 170))
    readonly property real cellWidth: Math.floor((width - 2 * Theme.edge - 24) / columns)

    function sizeText(bytes) {
        return bytes >= 1e6 ? (bytes / 1e6).toLocaleString(Qt.locale(), "f", 1) + " MB" : Math.max(1, Math.round(bytes / 1000)) + " kB"
    }

    ListView {
        id: list
        anchors.fill: parent
        anchors.leftMargin: Theme.edge
        anchors.rightMargin: Theme.edge
        clip: true
        visible: count > 0
        opacity: Duplicates.busy ? 0.5 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        model: []
        // Keeps its place when files are trashed or put back.
        function update() {
            const y = contentY
            model = Duplicates.groups
            forceLayout()
            contentY = Math.max(originY, Math.min(y, originY + contentHeight + bottomMargin - height))
        }
        Component.onCompleted: update()
        Connections { target: Duplicates; function onGroupsChanged() { list.update() } }
        spacing: 12
        bottomMargin: view.bottomRoom
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600

        delegate: Rectangle {
            id: card
            required property var modelData
            readonly property var images: modelData.images
            readonly property var paths: images.map(i => i.path)
            readonly property int picked: paths.filter(p => view.page.selected[p] === true).length
            readonly property bool allPicked: picked === paths.length
            width: ListView.view ? ListView.view.width : 0
            height: head.height + flow.height + 16
            radius: Theme.radiusXL - 8
            color: Theme.surface

            Item {
                id: head
                anchors { left: parent.left; right: parent.right; leftMargin: 20; rightMargin: 12 }
                height: 56
                Text {
                    anchors.left: parent.left
                    anchors.right: rest.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: qsTr("%1 images").arg(card.paths.length) + "  ·  "
                          + (card.allPicked ? qsTr("every copy is selected")
                             : card.modelData.identical ? qsTr("identical files")
                             : Duplicates.level === 2 ? qsTr("similar") : qsTr("same picture"))
                    // Trashing all of them is allowed, but should never be an accident.
                    color: card.allPicked ? Theme.red : Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                    font.weight: Font.Medium
                }
                TextButton {
                    id: rest
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "text"
                    text: qsTr("Select all but the first")
                    onClicked: view.page.selectRest([card.modelData])
                }
            }
            Flow {
                id: flow
                x: 12
                y: head.height
                width: parent.width - 24
                Repeater {
                    model: card.images
                    delegate: GridCell {
                        required property var modelData
                        required property int index
                        width: view.cellWidth
                        height: width + 44
                        path: modelData.path
                        folder: modelData.width + " × " + modelData.height + "  ·  " + view.sizeText(modelData.bytes)
                        note: index === 0 && !card.modelData.identical
                              && modelData.width * modelData.height > card.images[1].width * card.images[1].height ? qsTr("Largest") : ""
                        selected: view.page.selected[path] === true
                        selecting: view.page.selecting
                        onClicked: (m) => view.page.cellClicked(view.page.shown.indexOf(path), path, m)
                        onCircled: (m) => view.page.cellCircled(view.page.shown.indexOf(path), path, m)
                        HoverHandler { id: over }
                        Tooltip { text: view.page.shortPath(parent.path); shown: over.hovered; below: true }
                    }
                }
            }
        }
    }

    // Looking, or nothing found.
    Column {
        anchors.centerIn: parent
        visible: list.count === 0
        spacing: 14
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            path: Icons.duplicates
            size: 56
            color: Theme.textFaint
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Duplicates.busy ? (Duplicates.total > 0 ? qsTr("Looking at %1 of %2 images").arg(Duplicates.done).arg(Duplicates.total) : qsTr("Comparing…"))
                : Duplicates.level === 0 ? qsTr("No identical files") : Duplicates.level === 1 ? qsTr("No picture is here twice") : qsTr("Nothing alike found")
            color: Theme.textDim
            font.family: Theme.font
            font.pixelSize: Theme.textTitle
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: Duplicates.busy
            width: 240; height: 6; radius: 3
            color: Theme.surfaceHighest
            Rectangle {
                width: Math.max(6, parent.width * (Duplicates.total > 0 ? Duplicates.done / Duplicates.total : 1))
                height: parent.height
                radius: 3
                color: Theme.primary
            }
        }
    }
}

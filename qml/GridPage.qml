// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Dialogs
import Kuva

// Every image in the folder as a grid of thumbnails. Click or Enter opens one.
//
// Selecting: the circle on a thumbnail, Ctrl+click, Shift+click for a range, a box dragged
// from an empty spot, or Space and Shift+arrows. While something is selected a click
// selects too, and a bar offers what can be done with all of them (see Batch).
Rectangle {
    id: page
    property bool open: false
    signal closeRequested()
    signal picked(string path)
    signal exportRequested(var paths)
    signal compareRequested(string a, string b)
    signal message(string text)
    // Off while a page is open on top.
    property bool keysEnabled: true

    // ---- Selection ----
    // path -> true. Replaced, never changed in place, so bindings notice.
    property var selected: ({})
    readonly property int selectedCount: Object.keys(selected).length
    readonly property bool selecting: selectedCount > 0
    // Where a Shift range starts.
    property string anchorPath: ""
    readonly property bool barShown: open && (selecting || Batch.busy)
    readonly property real barHeight: selBar.height

    // In the order shown.
    function selectedPaths() { return ImageList.paths.filter(p => selected[p] === true) }
    // What a key acts on: the selection, or else the focused image.
    function targets() {
        if (selecting) return selectedPaths()
        const p = ImageList.paths[grid.currentIndex]
        return p !== undefined ? [p] : []
    }
    function clearSelection() { selected = {}; anchorPath = "" }
    function selectAll() {
        const s = {}
        for (const p of ImageList.paths) s[p] = true
        selected = s
    }
    function toggle(path) {
        const s = Object.assign({}, selected)
        if (s[path]) delete s[path]; else s[path] = true
        selected = s
        anchorPath = path
    }
    // From the anchor to `index`, on top of `base`.
    function selectRange(index, base) {
        const paths = ImageList.paths
        let a = paths.indexOf(anchorPath)
        if (a < 0) { a = Math.max(0, grid.currentIndex); anchorPath = paths[a] }
        const s = Object.assign({}, base || {})
        for (let i = Math.min(a, index); i <= Math.max(a, index); ++i) s[paths[i]] = true
        selected = s
    }
    // Forget selected files that are gone.
    function prune() {
        if (!selecting) return
        const s = {}
        for (const p of selectedPaths()) s[p] = true
        if (Object.keys(s).length !== selectedCount) selected = s
    }

    // ---- Actions on the selection ----
    function trash() { Batch.trash(targets()) }
    function rotate(degrees) { Batch.rotate(targets(), degrees) }
    function copyFiles() {
        const t = targets()
        if (t.length === 0) return
        Batch.copyFiles(t)
        page.message(t.length === 1 ? qsTr("Copied 1 file") : qsTr("Copied %1 files").arg(t.length))
    }
    function askFolder(move) {
        folderDialog.paths = targets()
        if (folderDialog.paths.length === 0) return
        folderDialog.move = move
        const last = String(Settings.value("batch/folder", ""))
        folderDialog.currentFolder = "file://" + encodeURI(last !== "" ? last : ImageList.folder)
        folderDialog.open()
    }
    FolderDialog {
        id: folderDialog
        property bool move: false
        property var paths: []
        title: move ? qsTr("Move to") : qsTr("Copy to")
        onAccepted: {
            const dir = decodeURIComponent(selectedFolder.toString().replace(/^file:\/\//, ""))
            Settings.setValue("batch/folder", dir)
            if (move && dir === ImageList.folder) { page.message(qsTr("They are in that folder already")); return }
            if (!Batch.transfer(paths, dir, move)) page.message(qsTr("Couldn't use that folder"))
        }
    }
    onOpenChanged: if (!open) clearSelection()

    color: Theme.bgDark
    visible: opacity > 0
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.97
    Behavior on opacity { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }

    function show() {
        open = true
        grid.model = ImageList.paths
        grid.currentIndex = Math.max(0, ImageList.currentIndex)
        grid.positionViewAtIndex(grid.currentIndex, GridView.Center)
        grid.forceActiveFocus()
    }

    function focusGrid() { grid.forceActiveFocus() }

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
                text: page.selecting ? qsTr("%1 of %2 selected").arg(page.selectedCount).arg(ImageList.count)
                    : ImageList.count === 1 ? qsTr("1 image") : qsTr("%1 images").arg(ImageList.count)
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
        // Set by hand to keep the position when files come and go.
        model: []
        function update() {
            const y = contentY
            const path = model[currentIndex]
            model = page.visible ? ImageList.paths : []
            if (!page.visible || count === 0) return
            const i = path !== undefined ? ImageList.paths.indexOf(path) : -1
            currentIndex = i >= 0 ? i : Math.min(Math.max(0, currentIndex), count - 1)
            forceLayout()
            contentY = Math.max(originY, Math.min(y, originY + contentHeight + bottomMargin - height))
        }
        Connections {
            target: ImageList
            function onListChanged() {
                if (!page.visible) return
                if (String(grid.model) !== String(ImageList.paths)) grid.update()
                page.prune()
            }
        }
        Connections {
            target: page
            function onVisibleChanged() { if (!page.visible) grid.model = [] }
        }
        focus: page.open
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        // Cells of about 180 px that always fill the width exactly.
        readonly property int columns: Math.max(2, Math.floor(width / 180))
        cellWidth: Math.floor(width / columns)
        cellHeight: cellWidth + 26
        bottomMargin: page.barShown ? selBar.height + 2 * Theme.edge : Theme.edge
        cacheBuffer: cellHeight * 2
        highlightFollowsCurrentItem: false

        Keys.onReturnPressed: page.picked(ImageList.paths[currentIndex])
        Keys.onEnterPressed: page.picked(ImageList.paths[currentIndex])
        Keys.onSpacePressed: if (count > 0) page.toggle(ImageList.paths[currentIndex])
        // Shift + arrows, Home and End extend the selection.
        Keys.onPressed: (k) => {
            if (!(k.modifiers & Qt.ShiftModifier) || count === 0) return
            if (page.anchorPath === "") page.anchorPath = ImageList.paths[currentIndex]
            switch (k.key) {
            case Qt.Key_Left: moveCurrentIndexLeft(); break
            case Qt.Key_Right: moveCurrentIndexRight(); break
            case Qt.Key_Up: moveCurrentIndexUp(); break
            case Qt.Key_Down: moveCurrentIndexDown(); break
            case Qt.Key_Home: currentIndex = 0; break
            case Qt.Key_End: currentIndex = count - 1; break
            default: return
            }
            page.selectRange(currentIndex)
            k.accepted = true
        }

        // Dragging from an empty spot draws a selection box. (Dragging on a thumbnail
        // still scrolls, for touch screens.)
        MouseArea {
            id: band
            parent: grid.contentItem
            z: -1
            y: grid.originY
            width: grid.width
            height: Math.max(grid.contentHeight + grid.bottomMargin, grid.height)
            preventStealing: true
            property point from
            property point to
            property bool dragging: false
            property var base: ({})
            readonly property rect box: Qt.rect(Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y))
            function update() {
                const s = Object.assign({}, base)
                const paths = ImageList.paths
                const cw = grid.cellWidth, ch = grid.cellHeight
                const r0 = Math.max(0, Math.floor(box.y / ch)), r1 = Math.floor((box.y + box.height) / ch)
                for (let r = r0; r <= r1; ++r)
                    for (let c = 0; c < grid.columns; ++c) {
                        const i = r * grid.columns + c
                        // The thumbnail itself has to be touched, not the space around it.
                        if (i < paths.length && box.x < (c + 1) * cw - 6 && box.x + box.width > c * cw + 6
                                && box.y < r * ch + cw - 6 && box.y + box.height > r * ch + 6)
                            s[paths[i]] = true
                    }
                page.selected = s
            }
            onPressed: (m) => {
                grid.forceActiveFocus()
                from = to = Qt.point(m.x, m.y)
                dragging = false
                base = m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier) ? page.selected : {}
            }
            onPositionChanged: (m) => {
                if (!dragging && Math.hypot(m.x - from.x, m.y - from.y) < 6) return
                dragging = true
                to = Qt.point(m.x, m.y)
                update()
            }
            onReleased: (m) => {
                if (!dragging && !(m.modifiers & Qt.ControlModifier)) page.clearSelection()
                dragging = false
            }
            onCanceled: dragging = false
            // Scrolls on when the box is dragged past the top or bottom.
            Timer {
                interval: 16
                repeat: true
                running: band.dragging
                onTriggered: {
                    const at = band.to.y + band.y - grid.contentY
                    const step = at < 24 ? at - 24 : at > grid.height - 24 ? at - grid.height + 24 : 0
                    const bottom = Math.max(grid.originY, grid.originY + grid.contentHeight + grid.bottomMargin - grid.height)
                    const y = Math.max(grid.originY, Math.min(bottom, grid.contentY + Math.max(-30, Math.min(30, step / 3))))
                    if (y === grid.contentY) return
                    band.to = Qt.point(band.to.x, band.to.y + y - grid.contentY)
                    grid.contentY = y
                    band.update()
                }
            }
        }
        Rectangle {
            parent: grid.contentItem
            z: 10
            visible: band.dragging
            x: band.box.x
            y: band.y + band.box.y
            width: band.box.width
            height: band.box.height
            radius: Math.min(Theme.radiusMedium, width / 2, height / 2)
            color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.14)
            border.color: Theme.primary
            border.width: 1.5
        }

        delegate: Item {
            id: cell
            required property string modelData
            required property int index
            readonly property bool isShown: modelData === ImageList.currentPath
            readonly property bool isSelected: page.selected[modelData] === true
            readonly property bool isFocus: index === grid.currentIndex && grid.activeFocus
            width: grid.cellWidth
            height: grid.cellHeight

            Item {
                id: frame
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                width: cell.width - 12
                height: width
                scale: mouse.pressed ? 0.95 : cell.isSelected ? 0.86 : mouse.containsMouse ? 1.03 : 1
                Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

                Thumb {
                    anchors.fill: parent
                    side: width
                    path: cell.modelData
                    radiusPct: 12
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 0.12 * width
                    color: Theme.primary
                    opacity: cell.isSelected ? 0.28 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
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
                onClicked: (m) => {
                    grid.forceActiveFocus()
                    if (m.modifiers & Qt.ShiftModifier) {
                        page.selectRange(cell.index, m.modifiers & Qt.ControlModifier ? page.selected : {})
                    } else if (page.selecting || m.modifiers & Qt.ControlModifier) {
                        page.toggle(cell.modelData)
                    } else {
                        page.picked(cell.modelData)
                        return
                    }
                    grid.currentIndex = cell.index
                }
            }
            // Selected cells sit on a tonal plate; the circle fills in with a check.
            Rectangle {
                z: -1
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6
                width: cell.width - 12
                height: width
                radius: 0.14 * width
                color: Theme.primaryContainer
                opacity: cell.isSelected ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            }
            Rectangle {
                id: circle
                x: 14; y: 14
                width: 26; height: 26
                radius: cell.isSelected ? 9 : 13
                color: cell.isSelected ? Theme.primary : Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, circleMouse.containsMouse ? 0.75 : 0.5)
                border.width: cell.isSelected ? 0 : 2
                border.color: Theme.text
                visible: opacity > 0
                opacity: cell.isSelected || page.selecting || mouse.containsMouse || circleMouse.containsMouse ? 1 : 0
                scale: circleMouse.pressed ? 0.85 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on scale { NumberAnimation { duration: Theme.fast } }
                Icon {
                    anchors.centerIn: parent
                    path: Icons.check_bold
                    size: 16
                    color: Theme.primaryText
                    visible: cell.isSelected
                }
                MouseArea {
                    id: circleMouse
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        grid.forceActiveFocus()
                        if (m.modifiers & Qt.ShiftModifier) page.selectRange(cell.index, page.selected)
                        else page.toggle(cell.modelData)
                        grid.currentIndex = cell.index
                    }
                }
            }
        }
    }

    // ---- What to do with the selection, or how a batch is getting on ----
    component Gap: Item { width: 12; height: 22; Rectangle { anchors.centerIn: parent; width: 1; height: 22; color: Theme.outline } }
    Pill {
        id: selBar
        anchors.horizontalCenter: parent.horizontalCenter
        y: page.barShown ? parent.height - height - Theme.edge : parent.height + 8
        opacity: page.barShown ? 1 : 0
        visible: opacity > 0
        color: Theme.surfaceHigh
        border.color: Theme.outline
        Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }

        Row {
            visible: !Batch.busy
            spacing: 2
            IconButton { icon: Icons.close; tip: qsTr("Clear the selection (Esc)"); onClicked: page.clearSelection() }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 6
                rightPadding: 8
                text: qsTr("%1 selected").arg(page.selectedCount)
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
                font.weight: Font.Medium
            }
            IconButton {
                icon: Icons.select_all
                tip: qsTr("Select all (Ctrl+A)")
                enabled: page.selectedCount < ImageList.count
                onClicked: page.selectAll()
            }
            Gap { anchors.verticalCenter: parent.verticalCenter }
            IconButton { icon: Icons.rotate_left; tip: qsTr("Rotate left, JPEGs only (Ctrl+Shift+R)"); onClicked: page.rotate(-90) }
            IconButton { icon: Icons.rotate_right; tip: qsTr("Rotate right, JPEGs only (Ctrl+R)"); onClicked: page.rotate(90) }
            IconButton {
                icon: Icons.compare
                tip: page.selectedCount === 2 ? qsTr("Compare (K)") : qsTr("Compare: select two")
                enabled: page.selectedCount === 2
                onClicked: page.compareTwo()
            }
            IconButton { icon: Icons.export_icon; tip: qsTr("Export… (Ctrl+Shift+E)"); onClicked: page.exportRequested(page.selectedPaths()) }
            Gap { anchors.verticalCenter: parent.verticalCenter }
            IconButton { icon: Icons.copy; tip: qsTr("Copy the files (Ctrl+C)"); onClicked: page.copyFiles() }
            IconButton { icon: Icons.copy_to; tip: qsTr("Copy to a folder…"); onClicked: page.askFolder(false) }
            IconButton { icon: Icons.move_to; tip: qsTr("Move to a folder…"); onClicked: page.askFolder(true) }
            IconButton { icon: Icons.trash; tip: qsTr("Move to the Trash (Del)"); onClicked: page.trash() }
        }
        Row {
            visible: Batch.busy
            spacing: 14
            Item { width: 4; height: 40 }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Text {
                    text: {
                        const what = { trash: qsTr("Moving to the Trash"), rotate: qsTr("Rotating"), move: qsTr("Moving"),
                                       copy: qsTr("Copying"), "export": qsTr("Exporting"), restore: qsTr("Putting back") }[Batch.kind] || ""
                        return what + "  ·  " + qsTr("%1 of %2").arg(Batch.done).arg(Batch.total)
                    }
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                }
                Rectangle {
                    width: 240; height: 6; radius: 3
                    color: Theme.surfaceHighest
                    Rectangle {
                        width: Math.max(6, parent.width * (Batch.total > 0 ? Batch.done / Batch.total : 0))
                        height: parent.height
                        radius: 3
                        color: Theme.primary
                        Behavior on width { NumberAnimation { duration: Theme.fast } }
                    }
                }
            }
            TextButton { anchors.verticalCenter: parent.verticalCenter; kind: "text"; text: qsTr("Stop"); onClicked: Batch.cancel() }
        }
    }

    function compareTwo() {
        const s = selectedPaths()
        if (s.length === 2) compareRequested(s[0], s[1])
    }
    readonly property bool keys: open && keysEnabled
    Shortcut { enabled: page.keys; sequence: "Ctrl+A"; onActivated: page.selectAll() }
    Shortcut { enabled: page.keys; sequence: "Delete"; onActivated: page.trash() }
    Shortcut { enabled: page.keys; sequence: "Ctrl+C"; onActivated: page.copyFiles() }
    Shortcut { enabled: page.keys; sequence: "Ctrl+R"; onActivated: page.rotate(90) }
    Shortcut { enabled: page.keys; sequence: "Ctrl+Shift+R"; onActivated: page.rotate(-90) }
    Shortcut { enabled: page.keys && page.selecting; sequence: "Ctrl+Shift+E"; onActivated: page.exportRequested(page.selectedPaths()) }
    Shortcut { enabled: page.keys && page.selectedCount === 2; sequence: "K"; onActivated: page.compareTwo() }
    Shortcut { enabled: page.keys; sequence: "Escape"; onActivated: page.selecting ? page.clearSelection() : page.closeRequested() }
}

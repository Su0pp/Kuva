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
    readonly property var root: page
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
    function selectedPaths() { return page.shown.filter(p => selected[p] === true) }
    // What a key acts on: the selection, or else the focused image.
    function targets() {
        if (selecting) return selectedPaths()
        if (dupMode) return []
        const p = page.shown[grid.currentIndex]
        return p !== undefined ? [p] : []
    }
    function clearSelection() { selected = {}; anchorPath = "" }
    function selectAll() {
        const s = {}
        for (const p of page.shown) s[p] = true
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
        const paths = page.shown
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
            if (move && paths.every(p => p.substring(0, p.lastIndexOf("/")) === dir)) { page.message(qsTr("They are in that folder already")); return }
            if (!Batch.transfer(paths, dir, move)) page.message(qsTr("Couldn't use that folder"))
        }
    }
    onOpenChanged: {
        if (open) return
        clearSelection()
        dupMode = false
        Duplicates.cancel()
    }

    // ---- Search and filter ----
    property bool filterOpen: false
    property string text: ""
    property var types: []
    property int days: 0
    property int year: 0
    property int month: 0
    readonly property var filter: {
        const f = {}
        if (text.trim() !== "") f.text = text.trim()
        if (types.length > 0) f.types = types
        if (days > 0) f.days = days
        if (year > 0) f.year = year
        if (year > 0 && month > 0) f.month = month
        return f
    }
    readonly property bool filterActive: Object.keys(filter).length > 0
    property var facets: ({ types: [], years: [] })
    function setFilter(f) {
        searchField.text = text = f.text || ""
        types = f.types || []
        days = f.days || 0
        year = f.year || 0
        month = f.month || 0
        if (filterActive) filterOpen = true
    }
    function clearFilter() { setFilter({}) }
    function search() { dupMode = false; filterOpen = true; searchField.focusField(); searchField.selectAll() }

    // What is on the page: all that matches, or the duplicates among it.
    // Set by refresh(), as bindings can't tell when what a C++ function returns has changed.
    property var gridPaths: []
    function refresh() {
        const paths = visible ? ImageList.matching(filter) : []
        if (String(paths) !== String(gridPaths)) gridPaths = paths
    }
    function refreshFacets() { if (visible) facets = ImageList.facets() }
    onFilterChanged: refresh()
    onVisibleChanged: { refreshFacets(); refresh() }
    Connections {
        target: ImageList
        function onListChanged() { page.refreshFacets(); page.refresh() }
    }
    readonly property var shown: {
        if (!dupMode) return gridPaths
        const all = []
        for (const g of Duplicates.groups) for (const i of g.images) all.push(i.path)
        return all
    }
    onShownChanged: prune()

    // ---- Duplicates ----
    property bool dupMode: false
    // Compared again when files come or go; known images are not looked at again.
    onGridPathsChanged: if (dupMode) Duplicates.find(gridPaths)
    function findDuplicates() {
        clearSelection()
        dupMode = true
        Duplicates.find(gridPaths)
    }
    function leaveDuplicates() {
        dupMode = false
        Duplicates.cancel()
        grid.forceActiveFocus()
    }
    // Everything but the first of each group, added to the selection.
    function selectRest(groups) {
        const s = Object.assign({}, selected)
        for (const g of groups)
            g.images.forEach((im, i) => { if (i > 0) s[im.path] = true; else delete s[im.path] })
        selected = s
    }

    // After comparing two of them, the page comes back as it was.
    property var kept: null
    function keep() { kept = { filter: filter, selected: selected, dupMode: dupMode, y: grid.contentY } }
    function restoreKept() {
        const k = kept
        kept = null
        if (!k) return
        show()
        setFilter(k.filter)
        dupMode = k.dupMode
        if (dupMode) Duplicates.find(gridPaths)
        selected = k.selected
        grid.contentY = k.y
    }

    function cellClicked(index, path, m) {
        grid.forceActiveFocus()
        if (m & Qt.ShiftModifier) selectRange(index, m & Qt.ControlModifier ? selected : {})
        else if (selecting || m & Qt.ControlModifier) toggle(path)
        else { picked(path); return }
        if (!dupMode) grid.currentIndex = index
    }
    function cellCircled(index, path, m) {
        grid.forceActiveFocus()
        if (m & Qt.ShiftModifier) selectRange(index, selected)
        else toggle(path)
        if (!dupMode) grid.currentIndex = index
    }
    function shortPath(path) {
        return path.startsWith(ImageList.folder + "/") ? path.substring(ImageList.folder.length + 1) : path
    }
    function folderOf(path) {
        const s = shortPath(path)
        return s.indexOf("/") < 0 ? "" : s.substring(0, s.lastIndexOf("/"))
    }
    function subtitle() {
        const n = shown.length
        const count = n === 1 ? qsTr("1 image") : qsTr("%1 images").arg(n)
        if (selecting) return qsTr("%1 of %2 selected").arg(selectedCount).arg(n)
        if (dupMode) {
            const g = Duplicates.groups.length
            return Duplicates.busy ? qsTr("Looking for duplicates…") : g === 0 ? "" : (g === 1 ? qsTr("1 group") : qsTr("%1 groups").arg(g)) + "  ·  " + count
        }
        if (ImageList.scanning) return qsTr("Looking through the folders…")
        return filterActive ? qsTr("%1 of %2 images").arg(n).arg(ImageList.allPaths.length) : count
    }

    color: Theme.bgDark
    visible: opacity > 0
    opacity: open ? 1 : 0
    scale: open ? 1 : 0.97
    Behavior on opacity { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }

    function show() {
        open = true
        // Whatever is being browsed is what was searched for last.
        setFilter(ImageList.filter)
        grid.update()
        grid.currentIndex = Math.max(0, gridPaths.indexOf(ImageList.currentPath))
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
            tip: page.dupMode ? qsTr("Back to all images (Esc)") : qsTr("Back to the image (Esc)")
            tipBelow: true
            onClicked: page.dupMode ? page.leaveDuplicates() : page.closeRequested()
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
                    if (page.dupMode) return qsTr("Duplicates")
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
                text: page.subtitle()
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
            // Duplicates: how alike, and the quick way to select the spare ones.
            TextButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: page.dupMode && Duplicates.groups.length > 1
                kind: "text"
                text: qsTr("Select all but the first of each")
                onClicked: page.selectRest(Duplicates.groups)
            }
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                visible: page.dupMode
                options: [{ id: 0, label: qsTr("Identical") }, { id: 1, label: qsTr("Same picture") }, { id: 2, label: qsTr("Similar") }]
                value: Duplicates.level
                onPicked: (id) => Duplicates.level = id
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !page.dupMode
                icon: Icons.search
                tip: qsTr("Search and filter (Ctrl+F)")
                tipBelow: true
                checked: page.filterOpen
                onClicked: {
                    if (!page.filterOpen) { page.search(); return }
                    page.filterOpen = false
                    page.clearFilter()
                    grid.forceActiveFocus()
                }
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !page.dupMode
                icon: Icons.duplicates
                tip: qsTr("Find duplicates (D)")
                tipBelow: true
                enabled: page.gridPaths.length > 1
                onClicked: page.findDuplicates()
            }
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                visible: !page.dupMode
                options: [{ id: 0, label: qsTr("Name") }, { id: 1, label: qsTr("Size") },
                          { id: 2, label: qsTr("Date") }, { id: 3, label: qsTr("Type") }]
                value: ImageList.sortKey
                onPicked: (id) => ImageList.sortKey = id
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !page.dupMode
                icon: ImageList.sortAscending ? Icons.sort_asc : Icons.sort_desc
                tip: ImageList.sortAscending ? qsTr("Ascending") : qsTr("Descending")
                tipBelow: true
                onClicked: ImageList.sortAscending = !ImageList.sortAscending
            }
        }
    }

    // ---- Search and filter row ----
    Item {
        id: filterRow
        anchors { left: parent.left; right: parent.right; top: header.bottom }
        readonly property bool shown: page.filterOpen && !page.dupMode
        height: shown ? chips.height + 14 : 0
        clip: true
        visible: height > 0
        Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }

        Flow {
            id: chips
            anchors { left: parent.left; right: parent.right; leftMargin: Theme.edge; rightMargin: Theme.edge }
            spacing: 8
            TextField {
                id: searchField
                width: Math.min(260, chips.width)
                height: 32
                placeholder: qsTr("Search names")
                onEdited: page.text = text
                onAccepted: grid.forceActiveFocus()
            }
            component Split: Item { width: 9; height: 32; Rectangle { anchors.centerIn: parent; width: 1; height: 20; color: Theme.outline } }
            FilterChip {
                text: qsTr("Subfolders")
                icon: Icons.subfolders
                on: ImageList.subfolders
                onClicked: ImageList.subfolders = !ImageList.subfolders
            }
            Split { visible: page.facets.types.length > 1 }
            Repeater {
                model: page.facets.types.length > 1 ? page.facets.types : []
                delegate: FilterChip {
                    required property var modelData
                    text: modelData.label
                    count: modelData.count
                    on: page.types.indexOf(modelData.id) >= 0
                    onClicked: page.types = on ? page.types.filter(t => t !== modelData.id) : page.types.concat([modelData.id])
                }
            }
            Split {}
            Repeater {
                model: [7, 30]
                delegate: FilterChip {
                    required property int modelData
                    text: qsTr("Last %1 days").arg(modelData)
                    on: page.days === modelData
                    onClicked: { page.days = on ? 0 : modelData; page.year = 0; page.month = 0 }
                }
            }
            Repeater {
                model: page.facets.years
                delegate: FilterChip {
                    required property var modelData
                    text: modelData.year
                    count: modelData.count
                    on: page.year === modelData.year
                    onClicked: { page.year = on ? 0 : modelData.year; page.month = 0; page.days = 0 }
                }
            }
            // The months of the chosen year
            Split { visible: page.year > 0 }
            Repeater {
                model: {
                    for (const y of page.facets.years) if (y.year === page.year) return y.months
                    return []
                }
                delegate: FilterChip {
                    required property var modelData
                    text: Qt.locale().standaloneMonthName(modelData.month - 1, Locale.ShortFormat)
                    count: modelData.count
                    on: page.month === modelData.month
                    onClicked: page.month = on ? 0 : modelData.month
                }
            }
            TextButton {
                visible: page.filterActive
                kind: "text"
                text: qsTr("Clear")
                height: 32
                onClicked: page.clearFilter()
            }
        }
    }
    Column {
        anchors.centerIn: parent
        spacing: 14
        visible: !page.dupMode && page.gridPaths.length === 0 && !ImageList.scanning
        Icon { anchors.horizontalCenter: parent.horizontalCenter; path: Icons.search; size: 56; color: Theme.textFaint }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Nothing matches")
            color: Theme.textDim
            font.family: Theme.font
            font.pixelSize: Theme.textTitle
        }
    }

    // ---- Duplicates ----
    Loader {
        anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
        active: page.dupMode
        sourceComponent: DuplicatesView {
            page: root
            bottomRoom: grid.bottomMargin
        }
    }

    // ---- Grid ----
    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: filterRow.bottom; bottom: parent.bottom }
        visible: !page.dupMode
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
            model = page.gridPaths
            if (!page.visible || count === 0) return
            const i = path !== undefined ? page.gridPaths.indexOf(path) : -1
            currentIndex = i >= 0 ? i : Math.min(Math.max(0, currentIndex), count - 1)
            forceLayout()
            contentY = Math.max(originY, Math.min(y, originY + contentHeight + bottomMargin - height))
        }
        readonly property var wanted: page.gridPaths
        onWantedChanged: if (String(model) !== String(wanted)) update()
        focus: page.open
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        // Cells of about 180 px that always fill the width exactly.
        readonly property int columns: Math.max(2, Math.floor(width / 180))
        cellWidth: Math.floor(width / columns)
        cellHeight: cellWidth + (ImageList.subfolders ? 42 : 26)
        bottomMargin: page.barShown ? selBar.height + 2 * Theme.edge : Theme.edge
        cacheBuffer: cellHeight * 2
        highlightFollowsCurrentItem: false

        Keys.onReturnPressed: if (!page.dupMode && count > 0) page.picked(page.shown[currentIndex])
        Keys.onEnterPressed: if (!page.dupMode && count > 0) page.picked(page.shown[currentIndex])
        Keys.onSpacePressed: if (count > 0 && !page.dupMode) page.toggle(page.shown[currentIndex])
        // Shift + arrows, Home and End extend the selection.
        Keys.onPressed: (k) => {
            if (!(k.modifiers & Qt.ShiftModifier) || count === 0 || page.dupMode) return
            if (page.anchorPath === "") page.anchorPath = page.shown[currentIndex]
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
                const paths = page.shown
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

        delegate: GridCell {
            required property string modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            path: modelData
            shown: modelData === ImageList.currentPath
            focused: index === grid.currentIndex && grid.activeFocus
            selected: page.selected[modelData] === true
            selecting: page.selecting
            folder: ImageList.subfolders ? page.folderOf(modelData) : ""
            onClicked: (m) => page.cellClicked(index, modelData, m)
            onCircled: (m) => page.cellCircled(index, modelData, m)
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
                enabled: page.selectedCount < page.shown.length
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
        if (s.length !== 2) return
        keep()
        compareRequested(s[0], s[1])
    }
    readonly property bool keys: open && keysEnabled
    Shortcut { enabled: page.keys; sequence: "Ctrl+A"; onActivated: page.selectAll() }
    Shortcut { enabled: page.keys; sequence: "Delete"; onActivated: page.trash() }
    Shortcut { enabled: page.keys; sequence: "Ctrl+C"; onActivated: page.copyFiles() }
    Shortcut { enabled: page.keys; sequence: "Ctrl+R"; onActivated: page.rotate(90) }
    Shortcut { enabled: page.keys; sequence: "Ctrl+Shift+R"; onActivated: page.rotate(-90) }
    Shortcut { enabled: page.keys && page.selecting; sequence: "Ctrl+Shift+E"; onActivated: page.exportRequested(page.selectedPaths()) }
    Shortcut { enabled: page.keys && page.selectedCount === 2; sequence: "K"; onActivated: page.compareTwo() }
    Shortcut { enabled: page.keys; sequences: ["Ctrl+F", "/"]; onActivated: page.search() }
    Shortcut { enabled: page.keys && page.gridPaths.length > 1; sequence: "D"; onActivated: page.dupMode ? page.leaveDuplicates() : page.findDuplicates() }
    // One step back at a time.
    Shortcut {
        enabled: page.keys
        sequence: "Escape"
        onActivated: {
            if (searchField.focused) grid.forceActiveFocus()
            else if (page.selecting) page.clearSelection()
            else if (page.dupMode) page.leaveDuplicates()
            else if (page.filterActive || page.filterOpen) { page.clearFilter(); page.filterOpen = false }
            else page.closeRequested()
        }
    }
}

import QtQuick
import QtQuick.Window
import QtQuick.Dialogs
import Kuva

Window {
    id: win
    width: 1200
    height: 800
    minimumWidth: 480
    minimumHeight: 360
    visible: true
    color: Theme.bgDark
    title: ImageList.currentName !== "" ? ImageList.currentName + " — Kuva" : "Kuva"

    readonly property bool fullscreen: visibility === Window.FullScreen
    readonly property bool haveImage: ImageList.count > 0

    // ---- Navigation ----

    property int navDirection: 0
    function goNext() { navDirection = 1; ImageList.next() }
    function goPrevious() { navDirection = -1; ImageList.previous() }
    function goFirst() { navDirection = -1; ImageList.first() }
    function goLast() { navDirection = 1; ImageList.last() }
    function openPath(p) {
        navDirection = 0
        if (!ImageList.open(p))
            toast.show(qsTr("Nothing to show there"))
    }
    // Filmstrip of the folder above the toolbar, remembered between runs.
    property bool stripWanted: String(Settings.value("view/filmstrip", true)) === "true"
    onStripWantedChanged: Settings.setValue("view/filmstrip", stripWanted)
    readonly property bool gridOpen: gridPage.open
    function openGrid() { if (haveImage) gridPage.show() }
    function closeGrid() { gridPage.open = false; root.forceActiveFocus() }

    // Background behind transparent images, remembered between runs.
    property string backdrop: Settings.value("view/backdrop", "checker")
    onBackdropChanged: Settings.setValue("view/backdrop", backdrop)
    function cycleBackdrop() {
        const order = ["checker", "dark", "light"]
        const names = { checker: qsTr("checkerboard"), dark: qsTr("dark"), light: qsTr("light") }
        backdrop = order[(order.indexOf(backdrop) + 1) % order.length]
        toast.show(qsTr("Transparency: %1").arg(names[backdrop]))
    }
    function toggleFullscreen() {
        if (fullscreen) win.showNormal(); else win.showFullScreen()
    }

    // ---- Details pane ----
    property bool paneWanted: String(Settings.value("view/details", false)) === "true"
    onPaneWantedChanged: Settings.setValue("view/details", paneWanted)
    readonly property bool paneOpen: paneWanted && haveImage

    // ---- Editing ----
    // Edits live on the viewer until saved; `history` holds earlier states for undo.
    property bool editing: false
    property var history: []
    readonly property bool canEdit: viewer.hasImage && !ImageList.currentAnimated && ImageList.currentInfo.vector !== true
    readonly property bool dirty: {
        const e = viewer.edit
        return ((e.rot % 360) + 360) % 360 !== 0 || e.fh || e.fv || e.crop !== null
    }
    readonly property bool cropping: viewer.cropping
    property bool confirmReplace: false
    property bool escArmed: false
    property int cropAspectId: 0
    property bool cropPortrait: false

    function startEdit() {
        if (gridOpen)
            return
        if (!canEdit) {
            toast.show(ImageList.currentAnimated ? qsTr("Animated images can't be edited")
                     : ImageList.currentInfo.vector ? qsTr("Vector images can't be edited") : qsTr("Nothing to edit"))
            return
        }
        editing = true
        history = []
        confirmReplace = false
        poke()
    }
    // Leaves edit mode; `discard` also drops unsaved edits from the view.
    function endEdit(discard) {
        if (viewer.cropping)
            viewer.cropping = false
        if (discard && dirty) {
            viewer.setEdit(viewer.noEdit)
            viewer.setMode("fit", true)
        }
        editing = false
        history = []
        confirmReplace = false
        escArmed = false
    }
    function pushEdit(e) {
        history = history.concat([viewer.edit])
        viewer.setEdit(e)
        confirmReplace = false
        viewer.setMode("fit", true)
    }
    function undo() {
        if (history.length === 0)
            return
        const h = history.slice()
        const e = h.pop()
        history = h
        viewer.setEdit(e)
        viewer.setMode("fit", true)
    }
    function resetEdits() { if (dirty) pushEdit(viewer.noEdit) }
    function rotateBy(d) {
        const e = viewer.edit
        let c = e.crop
        if (c) {
            // Carry the crop into the rotated image's pixels.
            const W = viewer.fullW, H = viewer.fullH
            c = d > 0 ? { x: H - c.y - c.height, y: c.x, width: c.height, height: c.width }
                      : { x: c.y, y: W - c.x - c.width, width: c.height, height: c.width }
        }
        pushEdit({ rot: e.rot + d, fh: e.fh, fv: e.fv, crop: c })
    }
    // Flips as seen on screen. The image is mirrored in its own axes before rotating,
    // so a quarter-turned image flips "the other" axis.
    function flip(horizontal) {
        const e = viewer.edit
        const turned = (((e.rot % 360) + 360) % 360) % 180 !== 0
        let fh = e.fh, fv = e.fv
        if (horizontal !== turned) fh = !fh; else fv = !fv
        let c = e.crop
        if (c)
            c = horizontal ? { x: viewer.fullW - c.x - c.width, y: c.y, width: c.width, height: c.height }
                           : { x: c.x, y: viewer.fullH - c.y - c.height, width: c.width, height: c.height }
        pushEdit({ rot: e.rot, fh: fh, fv: fv, crop: c })
    }
    function startCrop() {
        if (!editing || viewer.cropping)
            return
        viewer.cropping = true
        cropPortrait = viewer.fullH > viewer.fullW
        cropAspectId = 0
        cropper.aspect = 0
        cropper.reset(viewer.edit.crop)
        viewer.setMode("fit", true)
    }
    function setCropAspect(id) {
        cropAspectId = id
        let a = [0, viewer.fullW / viewer.fullH, 1, 4 / 3, 3 / 2, 16 / 9][id]
        if (a > 0 && id !== 1 && cropPortrait)
            a = 1 / a
        cropper.setAspect(a)
    }
    function swapCropOrientation() {
        cropPortrait = !cropPortrait
        if (cropper.aspect > 0)
            cropper.setAspect(1 / cropper.aspect)
    }
    function applyCrop() {
        const r = cropper.rect
        const W = viewer.fullW, H = viewer.fullH
        let c = { x: Math.round(r.x), y: Math.round(r.y), width: Math.round(r.width), height: Math.round(r.height) }
        c.width = Math.min(c.width, W - c.x)
        c.height = Math.min(c.height, H - c.y)
        const whole = c.x <= 0 && c.y <= 0 && c.width >= W - 1 && c.height >= H - 1
        viewer.cropping = false
        const e = viewer.edit
        pushEdit({ rot: e.rot, fh: e.fh, fv: e.fv, crop: whole ? null : c })
    }
    function cancelCrop() {
        viewer.cropping = false
        viewer.setMode("fit", true)
    }
    function save(replace) {
        if (!dirty || Editor.busy)
            return
        if (replace && !confirmReplace) {
            confirmReplace = true
            replaceTimer.restart()
            return
        }
        confirmReplace = false
        const e = viewer.edit
        const c = e.crop ? Qt.rect(e.crop.x, e.crop.y, e.crop.width, e.crop.height) : Qt.rect(0, 0, 0, 0)
        savingReplace = replace
        Editor.save(ImageList.currentPath, e.rot, e.fh, e.fv, c, replace)
    }
    property bool savingReplace: false
    Timer { id: replaceTimer; interval: 3500; onTriggered: win.confirmReplace = false }
    Timer { id: escTimer; interval: 3000; onTriggered: win.escArmed = false }
    function escapeEdit() {
        if (dirty && !escArmed) {
            escArmed = true
            escTimer.restart()
            toast.show(qsTr("Press Esc again to discard your edits"))
            return
        }
        endEdit(true)
    }

    Connections {
        target: Editor
        function onSaved(ok, path, message) {
            if (!ok) {
                toast.show(qsTr("Couldn't save: %1").arg(message))
                return
            }
            // The edited view stays on the outgoing image while the saved file fades in.
            win.editing = false
            win.history = []
            if (win.savingReplace) {
                ImageList.reloadCurrent()
                toast.show(qsTr("Saved"))
            } else {
                win.navDirection = 0
                ImageList.open(path)
                toast.show(qsTr("Saved as %1").arg(path.substring(path.lastIndexOf("/") + 1)))
            }
        }
    }

    Connections {
        target: ImageList
        function onCurrentChanged() {
            if (win.editing) {
                if (win.dirty && ImageList.currentUrl.toString() !== viewer.shownUrl.toString())
                    toast.show(qsTr("Unsaved edits discarded"))
                win.endEdit(false)
            }
            viewer.show(ImageList.currentUrl, ImageList.currentAnimated, win.navDirection, ImageList.currentInfo)
            win.navDirection = 0
        }
    }
    Component.onCompleted: if (ImageList.count > 0)
        viewer.show(ImageList.currentUrl, ImageList.currentAnimated, 0, ImageList.currentInfo)

    // Warm the cache for the neighbours so stepping through is instant.
    Image { visible: false; asynchronous: true; autoTransform: true; source: ImageList.count > 1 ? ImageList.urlAt(1) : "" }
    Image { visible: false; asynchronous: true; autoTransform: true; source: ImageList.count > 2 ? ImageList.urlAt(-1) : "" }

    // ---- Chrome visibility ----

    property bool pointerActive: true
    readonly property bool chromeShown: !haveImage || editing || pointerActive || topHover.hovered || barHover.hovered || editHover.hovered
                                        || prevButton.hovered || nextButton.hovered || stripHover.hovered
    function poke() { pointerActive = true; idle.restart() }
    Timer { id: idle; interval: 2200; onTriggered: win.pointerActive = false }

    Item {
        id: root
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: pane.x
        focus: true

        // Qt re-sends hover events whenever the scene changes, so only real movement counts.
        HoverHandler {
            property point last: Qt.point(-1, -1)
            onPointChanged: {
                const p = point.position
                if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) < 2)
                    return
                last = p
                win.poke()
            }
        }

        Viewer {
            id: viewer
            anchors.fill: parent
            visible: win.haveImage
            hideCursor: win.fullscreen && !win.chromeShown
            backdrop: win.backdrop
            onActivity: win.poke()
        }

        CropOverlay {
            id: cropper
            anchors.fill: viewer
            view: viewer
            visible: viewer.cropping
            opacity: viewer.cropping ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        }

        EmptyState {
            anchors.fill: parent
            visible: !win.haveImage
            dropping: drop.containsDrag
            onOpenRequested: dialog.open()
        }

        DropArea {
            id: drop
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: (d) => { if (d.hasUrls) win.openPath(d.urls[0].toString()) }
        }

        // ---- Top: file name and details ----
        Pill {
            id: topPill
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.chromeShown && win.haveImage ? Theme.edge : -height - 8
            opacity: win.chromeShown && win.haveImage ? 1 : 0
            padding: 10
            spacing: 10
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: topHover }

            Item { width: 6; height: 1 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: ImageList.currentName
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
                font.weight: Font.Medium
                elide: Text.ElideMiddle
                width: Math.min(implicitWidth, win.width * 0.45)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                text: {
                    const parts = []
                    if (viewer.hasImage)
                        parts.push(Math.round(viewer.imgW) + " × " + Math.round(viewer.imgH))
                    if (ImageList.currentInfo.format)
                        parts.push(ImageList.currentInfo.format + (ImageList.currentInfo.vector ? " " + qsTr("vector") : ""))
                    if (ImageList.currentSize !== "")
                        parts.push(ImageList.currentSize)
                    return parts.join("  ·  ")
                }
                color: Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
            Item { width: 6; height: 1 }
        }

        // ---- Side arrows ----
        component SideButton: Item {
            id: side
            property string icon
            property bool atLeft: true
            property alias hovered: hh.hovered
            signal clicked()
            width: 56; height: 56
            anchors.verticalCenter: parent.verticalCenter
            readonly property bool shown: win.chromeShown && ImageList.count > 1 && !win.editing
            x: atLeft ? (shown ? Theme.edge : -width - 8)
                      : (shown ? parent.width - width - Theme.edge : parent.width + 8)
            opacity: shown ? 1 : 0
            Behavior on x { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: hh }
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Theme.chrome
                border.color: Theme.outlineDim
                border.width: 1
            }
            IconButton {
                anchors.centerIn: parent
                size: 54
                iconSize: 28
                icon: side.icon
                onClicked: side.clicked()
            }
        }
        SideButton {
            id: prevButton
            icon: Icons.chevron_left
            atLeft: true
            onClicked: win.goPrevious()
        }
        SideButton {
            id: nextButton
            icon: Icons.chevron_right
            atLeft: false
            onClicked: win.goNext()
        }

        // ---- Bottom toolbar ----
        component Divider: Rectangle {
            width: 1; height: 22
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            color: Theme.outline
        }

        Pill {
            id: bar
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.chromeShown && win.haveImage && !win.editing ? parent.height - height - Theme.edge : parent.height + 8
            opacity: win.chromeShown && win.haveImage && !win.editing ? 1 : 0
            padding: 6
            spacing: 2
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: barHover }

            IconButton { icon: Icons.chevron_left; tip: qsTr("Previous (←)"); enabled: ImageList.count > 1; onClicked: win.goPrevious() }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(64, implicitWidth + 12)
                horizontalAlignment: Text.AlignHCenter
                text: (ImageList.currentIndex + 1) + " / " + ImageList.count
                color: Theme.textDim
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            IconButton { icon: Icons.chevron_right; tip: qsTr("Next (→)"); enabled: ImageList.count > 1; onClicked: win.goNext() }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton { icon: Icons.zoom_out; tip: qsTr("Zoom out (−)"); enabled: viewer.hasImage; onClicked: viewer.zoomBy(1 / 1.25, true) }
            Item {
                width: 64; height: 40
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: 32
                    radius: zoomMouse.pressed ? Theme.radiusSmall : height / 2
                    color: Theme.text
                    opacity: zoomMouse.pressed ? 0.14 : zoomMouse.containsMouse ? 0.08 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                }
                Text {
                    anchors.centerIn: parent
                    text: Math.round(viewer.targetZoom * 100) + "%"
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: zoomMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (viewer.mode === "free" && Math.abs(viewer.targetZoom - 1) < 0.001) viewer.setMode("fit", true)
                               else viewer.actualSize()
                }
                Tooltip { text: qsTr("Toggle 100% (1)"); shown: zoomMouse.containsMouse && !zoomMouse.pressed }
            }
            IconButton { icon: Icons.zoom_in; tip: qsTr("Zoom in (+)"); enabled: viewer.hasImage; onClicked: viewer.zoomBy(1.25, true) }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton {
                icon: Icons.fit; tip: qsTr("Fit (0)")
                checked: viewer.mode === "fit"
                onClicked: viewer.setMode("fit", true)
            }
            IconButton {
                visible: !win.compact
                icon: Icons.fill; tip: qsTr("Fill")
                checked: viewer.mode === "fill"
                onClicked: viewer.setMode("fill", true)
            }
            IconButton {
                visible: !win.compact
                icon: Icons.actual; tip: qsTr("Actual size (1)")
                checked: viewer.mode === "free" && Math.abs(viewer.targetZoom - 1) < 0.001
                onClicked: viewer.actualSize()
            }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton {
                icon: Icons.filmstrip; tip: qsTr("Filmstrip (S)")
                checked: win.stripWanted
                onClicked: win.stripWanted = !win.stripWanted
            }
            IconButton { icon: Icons.grid; tip: qsTr("All images (G)"); onClicked: win.openGrid() }
            IconButton {
                icon: Icons.info; tip: qsTr("Details (I)")
                checked: win.paneOpen
                onClicked: win.paneWanted = !win.paneWanted
            }
            IconButton { icon: Icons.edit; tip: qsTr("Edit (E)"); enabled: win.canEdit; onClicked: win.startEdit() }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton { visible: !win.compact; icon: Icons.open; tip: qsTr("Open (Ctrl+O)"); onClicked: dialog.open() }
            IconButton {
                icon: win.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen
                tip: win.fullscreen ? qsTr("Leave fullscreen (F)") : qsTr("Fullscreen (F)")
                onClicked: win.toggleFullscreen()
            }
        }

        // ---- Edit toolbar (replaces the toolbar while editing) ----
        Pill {
            id: editBar
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.editing ? parent.height - height - Theme.edge : parent.height + 8
            opacity: win.editing ? 1 : 0
            visible: opacity > 0
            padding: 6
            spacing: 2
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: editHover }

            // Tools
            Row {
                visible: !win.cropping
                spacing: 2
                IconButton { icon: Icons.close; tip: qsTr("Stop editing (Esc)"); onClicked: win.escapeEdit() }
                Item { width: 6; height: 1 }
                Divider {}
                Item { width: 6; height: 1 }
                IconButton { icon: Icons.rotate_left; tip: qsTr("Rotate left (Shift+R)"); onClicked: win.rotateBy(-90) }
                IconButton { icon: Icons.rotate_right; tip: qsTr("Rotate right (R)"); onClicked: win.rotateBy(90) }
                IconButton { icon: Icons.flip_h; tip: qsTr("Flip horizontally (H)"); onClicked: win.flip(true) }
                IconButton { icon: Icons.flip_v; tip: qsTr("Flip vertically (V)"); onClicked: win.flip(false) }
                IconButton { icon: Icons.crop; tip: qsTr("Crop (C)"); checked: viewer.edit.crop !== null; onClicked: win.startCrop() }
                Item { width: 6; height: 1 }
                Divider {}
                Item { width: 6; height: 1 }
                IconButton { icon: Icons.undo; tip: qsTr("Undo (Ctrl+Z)"); enabled: win.history.length > 0; onClicked: win.undo() }
                IconButton { icon: Icons.reset; tip: qsTr("Reset all edits"); enabled: win.dirty; onClicked: win.resetEdits() }
                Item { width: 10; height: 1 }
                TextButton {
                    anchors.verticalCenter: parent.verticalCenter
                    kind: win.confirmReplace ? "filled" : "tonal"
                    accent: Theme.red
                    text: win.confirmReplace ? qsTr("Replace original?") : qsTr("Replace")
                    enabled: win.dirty && !Editor.busy && Editor.canReplace(ImageList.currentPath)
                    busy: Editor.busy && win.savingReplace
                    onClicked: win.save(true)
                    Behavior on implicitWidth { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                }
                Item { width: 4; height: 1 }
                TextButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: Icons.save
                    text: qsTr("Save copy")
                    enabled: win.dirty && !Editor.busy
                    busy: Editor.busy && !win.savingReplace
                    onClicked: win.save(false)
                }
                Item { width: 2; height: 1 }
            }

            // Crop controls
            Row {
                visible: win.cropping
                spacing: 6
                Item { width: 4; height: 1 }
                ButtonGroup {
                    anchors.verticalCenter: parent.verticalCenter
                    options: [{ id: 0, label: qsTr("Free") }, { id: 1, label: qsTr("Original") }, { id: 2, label: "1:1" },
                              { id: 3, label: win.cropPortrait ? "3:4" : "4:3" }, { id: 4, label: win.cropPortrait ? "2:3" : "3:2" },
                              { id: 5, label: win.cropPortrait ? "9:16" : "16:9" }]
                    value: win.cropAspectId
                    onPicked: (id) => win.setCropAspect(id)
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: Icons.swap
                    tip: win.cropPortrait ? qsTr("Landscape") : qsTr("Portrait")
                    checked: win.cropPortrait
                    onClicked: win.swapCropOrientation()
                }
                Divider {}
                TextButton { anchors.verticalCenter: parent.verticalCenter; kind: "text"; text: qsTr("Cancel"); onClicked: win.cancelCrop() }
                TextButton { anchors.verticalCenter: parent.verticalCenter; icon: Icons.check; text: qsTr("Apply"); onClicked: win.applyCrop() }
                Item { width: 2; height: 1 }
            }
        }

        // ---- Filmstrip ----
        Rectangle {
            id: strip
            readonly property bool shown: win.stripWanted && win.chromeShown && ImageList.count > 1 && !win.editing
            readonly property real thumb: 56
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width - 2 * (Theme.edge + 56 + 16), ImageList.count * (thumb + 8) + 24)
            height: thumb + 24
            radius: Theme.radiusXL
            color: Theme.chrome
            border.color: Theme.outlineDim
            border.width: 1
            y: shown ? bar.y - height - 10 : parent.height + 8
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: stripHover }

            ListView {
                id: stripList
                anchors.fill: parent
                anchors.margins: 6
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                orientation: ListView.Horizontal
                clip: true
                spacing: 8
                model: ImageList.paths
                currentIndex: ImageList.currentIndex
                // Keep the current image in the middle.
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: width / 2 - strip.thumb / 2
                preferredHighlightEnd: width / 2 + strip.thumb / 2
                highlightMoveDuration: Theme.medium
                highlightFollowsCurrentItem: true
                boundsBehavior: Flickable.StopAtBounds
                cacheBuffer: 400
                interactive: contentWidth > width

                // Vertical wheel scrolls the strip sideways.
                WheelHandler {
                    orientation: Qt.Vertical
                    property: "contentX"
                    target: stripList
                    rotationScale: -1
                }
                // ApplyRange stops following once the user scrolls; snap back on navigation.
                function recenter() {
                    if (ImageList.currentIndex >= 0)
                        positionViewAtIndex(ImageList.currentIndex, ListView.Center)
                }
                Connections {
                    target: ImageList
                    function onCurrentChanged() { stripList.recenter() }
                    function onListChanged() { Qt.callLater(stripList.recenter) }
                }
                Connections {
                    target: strip
                    function onShownChanged() { if (strip.shown) Qt.callLater(stripList.recenter) }
                }
                onWidthChanged: Qt.callLater(recenter)

                delegate: Item {
                    id: tile
                    required property string modelData
                    required property int index
                    readonly property bool current: index === ImageList.currentIndex
                    width: strip.thumb
                    height: stripList.height

                    Item {
                        anchors.centerIn: parent
                        width: strip.thumb
                        height: strip.thumb
                        scale: tile.current ? 1 : tileMouse.containsMouse ? 0.9 : 0.82
                        opacity: tile.current ? 1 : tileMouse.containsMouse ? 0.95 : 0.6
                        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                        Thumb {
                            anchors.fill: parent
                            side: strip.thumb
                            path: tile.modelData
                            radiusPct: 22
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -3
                            radius: tile.current ? 15 : 22
                            color: "transparent"
                            border.width: 2
                            border.color: Theme.primary
                            opacity: tile.current ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                            Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                        }
                    }
                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            win.navDirection = tile.index > ImageList.currentIndex ? 1 : -1
                            ImageList.currentIndex = tile.index
                        }
                    }
                }
            }
        }

        // ---- All images ----
        GridPage {
            id: gridPage
            anchors.fill: parent
            onCloseRequested: win.closeGrid()
            onPicked: (index) => {
                win.navDirection = 0
                ImageList.currentIndex = index
                win.closeGrid()
            }
            Keys.onEscapePressed: win.closeGrid()
        }

        // ---- Toast ----
        Rectangle {
            id: toast
            property string message
            function show(m) { message = m; shown = true; toastTimer.restart() }
            property bool shown: false
            anchors.horizontalCenter: parent.horizontalCenter
            y: shown ? (strip.opacity > 0.5 ? strip.y : bar.opacity > 0.5 ? bar.y : parent.height - Theme.edge) - height - 12
                     : parent.height + 8
            width: toastText.implicitWidth + 40
            height: 44
            radius: height / 2
            color: Theme.surfaceHighest
            border.color: Theme.outline
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Text {
                id: toastText
                anchors.centerIn: parent
                text: toast.message
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            Timer { id: toastTimer; interval: 2600; onTriggered: toast.shown = false }
        }
    }

    DetailsPane {
        id: pane
        width: Math.min(360, Math.max(300, win.width * 0.28))
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: win.paneOpen ? win.width - width : win.width
        visible: x < win.width
        imgW: viewer.current.naturalW
        imgH: viewer.current.naturalH
        Behavior on x { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        onCloseRequested: win.paneWanted = false
        onCopied: (what) => toast.show(qsTr("Copied %1").arg(what.toLowerCase()))
    }

    readonly property bool compact: root.width < 980

    FileDialog {
        id: dialog
        title: qsTr("Open image")
        nameFilters: ImageList.nameFilters
        currentFolder: ImageList.folder !== "" ? "file://" + ImageList.folder : ""
        onAccepted: win.openPath(selectedFile.toString())
    }

    // ---- Keys ----
    Shortcut { enabled: !win.gridOpen && !win.editing; sequences: ["Right", "Space", "PgDown", "L"]; onActivated: win.goNext() }
    Shortcut { enabled: !win.gridOpen && !win.editing; sequences: ["Left", "Backspace", "PgUp", "H"]; onActivated: win.goPrevious() }
    Shortcut { enabled: !win.gridOpen && !win.editing; sequence: "Home"; onActivated: win.goFirst() }
    Shortcut { enabled: !win.gridOpen && !win.editing; sequence: "End"; onActivated: win.goLast() }
    Shortcut { enabled: !win.gridOpen && !win.cropping; sequences: ["+", "=", "Ctrl++", "Ctrl+="]; onActivated: viewer.zoomBy(1.25, true) }
    Shortcut { enabled: !win.gridOpen && !win.cropping; sequences: ["-", "Ctrl+-"]; onActivated: viewer.zoomBy(1 / 1.25, true) }
    Shortcut { enabled: !win.gridOpen && !win.cropping; sequences: ["0", "Ctrl+0"]; onActivated: viewer.setMode("fit", true) }
    Shortcut { enabled: !win.gridOpen && !win.cropping; sequence: "1"; onActivated: viewer.actualSize() }
    Shortcut { enabled: !win.gridOpen; sequence: "T"; onActivated: win.cycleBackdrop() }
    Shortcut { enabled: !win.gridOpen && !win.editing; sequence: "S"; onActivated: win.stripWanted = !win.stripWanted }
    Shortcut { enabled: !win.editing; sequence: "G"; onActivated: win.gridOpen ? win.closeGrid() : win.openGrid() }
    Shortcut { enabled: win.gridOpen; sequence: "Escape"; onActivated: win.closeGrid() }
    Shortcut { enabled: !win.gridOpen; sequences: ["F", "F11"]; onActivated: win.toggleFullscreen() }
    Shortcut { enabled: !win.gridOpen && !win.editing; sequence: "Escape"; onActivated: if (win.fullscreen) win.showNormal() }
    Shortcut { sequences: ["I", "Ctrl+I"]; onActivated: win.paneWanted = !win.paneWanted }
    Shortcut { enabled: !win.gridOpen && !win.editing; sequence: "E"; onActivated: win.startEdit() }
    // Edit mode
    readonly property bool tools: editing && !cropping
    Shortcut { enabled: win.tools; sequences: ["R", "]"]; onActivated: win.rotateBy(90) }
    Shortcut { enabled: win.tools; sequences: ["Shift+R", "["]; onActivated: win.rotateBy(-90) }
    Shortcut { enabled: win.tools; sequence: "H"; onActivated: win.flip(true) }
    Shortcut { enabled: win.tools; sequence: "V"; onActivated: win.flip(false) }
    Shortcut { enabled: win.tools; sequence: "C"; onActivated: win.startCrop() }
    Shortcut { enabled: win.tools; sequence: "Ctrl+Z"; onActivated: win.undo() }
    Shortcut { enabled: win.tools; sequence: "Ctrl+S"; onActivated: win.save(false) }
    Shortcut { enabled: win.tools; sequence: "Ctrl+Shift+S"; onActivated: win.save(true) }
    Shortcut { enabled: win.tools; sequence: "Escape"; onActivated: win.escapeEdit() }
    Shortcut { enabled: win.cropping; sequences: ["Return", "Enter"]; onActivated: win.applyCrop() }
    Shortcut { enabled: win.cropping; sequence: "Escape"; onActivated: win.cancelCrop() }
    Shortcut { sequences: ["Ctrl+O"]; onActivated: dialog.open() }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Window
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
    function goNext() {
        browseDirection = 1
        navDirection = 1
        if (!ImageList.next()) { navDirection = 0; viewer.nudge(1); return }
        restartSlide()
    }
    function goPrevious() {
        browseDirection = -1
        navDirection = -1
        if (!ImageList.previous()) { navDirection = 0; viewer.nudge(-1); return }
        restartSlide()
    }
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
    function closeGrid() {
        // Browsing goes on within what was searched for, if this image is part of it.
        if (gridOpen && !gridPage.dupMode) ImageList.browse(gridPage.filter, ImageList.currentPath)
        gridPage.open = false
        root.forceActiveFocus()
    }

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

    // ---- Ambient background ----
    property bool ambientOn: String(Settings.value("view/ambient", true)) === "true"
    onAmbientOnChanged: Settings.setValue("view/ambient", ambientOn)
    property string ambientLevel: String(Settings.value("view/ambientLevel", "medium"))
    onAmbientLevelChanged: Settings.setValue("view/ambientLevel", ambientLevel)
    readonly property real ambientStrength: ambientLevel === "subtle" ? 0.35 : ambientLevel === "strong" ? 0.75 : 0.55

    // ---- Settings (see SettingsPage) ----
    function boolSetting(key, fallback) { return String(Settings.value(key, fallback)) === "true" }
    // "wallpaper": colours follow NewShell's wallpaper on this monitor; "tokyonight": fixed.
    property string colorMode: String(Settings.value("theme/colors", "wallpaper"))
    onColorModeChanged: Settings.setValue("theme/colors", colorMode)
    property string defaultZoom: String(Settings.value("view/defaultZoom", "fit"))
    onDefaultZoomChanged: Settings.setValue("view/defaultZoom", defaultZoom)
    property bool enlargeSmall: boolSetting("view/enlargeSmall", false)
    onEnlargeSmallChanged: Settings.setValue("view/enlargeSmall", enlargeSmall)
    property bool wheelZooms: boolSetting("view/wheelZooms", true)
    onWheelZoomsChanged: Settings.setValue("view/wheelZooms", wheelZooms)
    property bool loopFolder: boolSetting("browse/loop", true)
    onLoopFolderChanged: Settings.setValue("browse/loop", loopFolder)
    property bool showHidden: boolSetting("browse/showHidden", false)
    onShowHiddenChanged: Settings.setValue("browse/showHidden", showHidden)
    property bool slideFullscreen: boolSetting("slideshow/fullscreen", true)
    onSlideFullscreenChanged: Settings.setValue("slideshow/fullscreen", slideFullscreen)
    property int saveQuality: Number(Settings.value("edit/quality", 95))
    onSaveQualityChanged: Settings.setValue("edit/quality", saveQuality)
    property bool askReplace: boolSetting("edit/askReplace", true)
    onAskReplaceChanged: Settings.setValue("edit/askReplace", askReplace)
    readonly property bool settingsOpen: settingsPage.item !== null && settingsPage.item.open
    readonly property bool exportOpen: exportPage.item !== null && exportPage.item.open
    // A dialog-like page is open: most shortcuts pause.
    // Pages over the window, or text being typed for markup: single-key shortcuts are off.
    readonly property bool overlayOpen: settingsOpen || exportOpen || markup.typing
    function openSettings() { menu.close(); settingsPage.active = true; settingsPage.item.show() }

    Binding { target: ColorScheme; property: "mode"; value: win.colorMode }
    Binding { target: ColorScheme; property: "screenName"; value: win.screen ? win.screen.name : "" }
    Binding { target: Theme; property: "pal"; value: ColorScheme.colors }
    Binding { target: ImageList; property: "wrap"; value: win.loopFolder }
    Binding { target: ImageList; property: "showHidden"; value: win.showHidden }
    Binding { target: Editor; property: "quality"; value: win.saveQuality }

    // ---- Actions on the current file ----
    function act(id, arg) {
        const path = ImageList.currentPath
        if (path === "")
            return
        const name = ImageList.currentName
        switch (id) {
        case "slideshow": startSlideshow(); break
        case "wallpaper": setWallpaper(""); break
        case "wallpaperOn": setWallpaper(arg); break
        case "copyImage":
            toast.show(Actions.copyImage(path) ? qsTr("Image copied") : qsTr("Couldn't copy the image"))
            break
        case "copyPath":
            Editor.copyText(path)
            toast.show(qsTr("Path copied"))
            break
        case "showFolder": Qt.openUrlExternally("file://" + ImageList.folder); break
        case "ambient": ambientOn = !ambientOn; break
        case "settings": openSettings(); break
        case "compare": startCompare(); break
        case "rotateRight": quickRotate(90); break
        case "rotateLeft": quickRotate(-90); break
        case "export": openExport(); break
        case "trash": trashCurrent(); break
        case "copyText": startReading(); break
        case "pickColour": togglePicker(); break
        }
    }
    function setWallpaper(monitor) {
        const err = Actions.setWallpaper(ImageList.currentPath, monitor)
        if (err !== "")
            toast.show(qsTr("Couldn't set the wallpaper: %1").arg(err))
        else
            toast.show(monitor === "" ? qsTr("Wallpaper set") : qsTr("Wallpaper set on %1").arg(monitor))
    }
    function trashCurrent() {
        if (editing || ImageList.currentPath === "")
            return
        const path = ImageList.currentPath
        const name = ImageList.currentName
        const where = Actions.trash(path)
        if (where === "") {
            toast.show(qsTr("Couldn't move %1 to the Trash").arg(name))
            return
        }
        navDirection = 1
        ImageList.refresh()
        toast.show(qsTr("Moved %1 to the Trash").arg(name), qsTr("Undo"), function () {
            if (Actions.untrash(where, path)) {
                win.navDirection = -1
                ImageList.open(path)
            } else {
                toast.show(qsTr("Couldn't restore %1").arg(name))
            }
        })
    }

    // ---- Compare ----
    // The current image on the left (or under the slider), another one of the folder on
    // the right. Zoom and position follow each other ("sync"; always on for the slider).
    property bool comparing: false
    property string compareLayout: String(Settings.value("compare/layout", "side"))
    onCompareLayoutChanged: Settings.setValue("compare/layout", compareLayout)
    property bool compareSync: true
    property string comparePath: ""
    property real sliderPos: 0.5
    property Item driver: viewer
    readonly property int compareIndex: comparePath === "" ? -1 : ImageList.paths.indexOf(comparePath)
    readonly property bool syncing: comparing && (compareSync || compareLayout === "slider")
    readonly property bool sideBySide: comparing && compareLayout === "side"

    function startCompare() {
        if (ImageList.count < 2) { toast.show(qsTr("Compare needs a second image in the folder")); return }
        if (editing) endEdit(true)
        if (slideshow) stopSlideshow()
        if (gridOpen) closeGrid()
        menu.close()
        const i = (ImageList.currentIndex + 1) % ImageList.count
        comparePath = ImageList.paths[i]
        comparing = true
        sliderPos = 0.5
        driver = viewer
        showCompare(0)
    }
    function comparePair(a, b) {
        navDirection = 0
        if (gridPage.dupMode || ImageList.paths.indexOf(a) < 0 || ImageList.paths.indexOf(b) < 0) {
            gridPage.dupMode = false
            gridPage.clearFilter()
            ImageList.browse({}, a)
        } else {
            ImageList.currentIndex = ImageList.paths.indexOf(a)
        }
        startCompare()
        comparePath = b
        showCompare(0)
    }
    function stopCompare() {
        comparing = false
        comparePath = ""
        viewer2.show("", false, 0, {})
        if (gridPage.kept) gridPage.restoreKept()
        Qt.callLater(function () { viewer.setMode("fit", true) })
    }
    function showCompare(direction) {
        const e = ImageList.entryAt(compareIndex)
        if (e.url === undefined) return
        viewer2.show(e.url, e.animated, direction, e.info)
    }
    // Steps the right-hand image, skipping the one on the left.
    function stepCompare(d) {
        const n = ImageList.count
        if (n < 2) return
        let i = compareIndex < 0 ? ImageList.currentIndex : compareIndex
        do { i = (i + d + n) % n } while (i === ImageList.currentIndex)
        comparePath = ImageList.paths[i]
        showCompare(d)
    }
    // Steps the left-hand image, skipping the one on the right.
    function stepLeft(d) {
        const n = ImageList.count
        if (n < 2) return
        let i = ImageList.currentIndex
        do { i = (i + d + n) % n } while (i === compareIndex)
        navDirection = d
        ImageList.currentIndex = i
    }
    function swapCompare() {
        const left = ImageList.currentPath
        const right = comparePath
        const ri = compareIndex
        comparePath = left
        navDirection = 0
        ImageList.currentIndex = ri
        showCompare(0)
    }
    function syncAfterLoad(target, source) {
        if (syncing) Qt.callLater(function () { target.syncFrom(source) })
    }

    // ---- Lossless rotate (JPEG) ----
    // Turns the picture on screen at once, then rewrites only the file's orientation tag.
    function quickRotate(d) {
        const path = ImageList.currentPath
        if (path === "" || editing || comparing || Editor.busy)
            return
        if (!Editor.isLosslessJpeg(path)) {
            toast.show(qsTr("Quick rotation is lossless and works on JPEGs. Use Edit (E) for this image."))
            return
        }
        const e = viewer.edit
        viewer.setEdit(editWith({ rot: e.rot + d, crop: null }))
        viewer.setMode("fit", true)
        Editor.rotateLossless(path, d, false, false)
    }
    Connections {
        target: Editor
        function onRotated(ok, path, message) {
            if (ok) {
                ImageList.reloadCurrent()
            } else {
                viewer.setEdit(viewer.noEdit)
                toast.show(qsTr("Couldn't rotate: %1").arg(message))
            }
        }
        function onExported(ok, path, message) {
            if (!ok) {
                toast.show(qsTr("Couldn't export: %1").arg(message))
                return
            }
            if (exportPage.item) exportPage.item.open = false
            const name = path.substring(path.lastIndexOf("/") + 1)
            toast.show(qsTr("Exported %1").arg(name), qsTr("Open"), function () {
                if (win.editing) win.endEdit(true)
                win.navDirection = 0
                ImageList.open(path)
            })
            if (path.substring(0, path.lastIndexOf("/")) === ImageList.folder)
                ImageList.refresh()
        }
    }

    // ---- Batches (the grid's selection) ----
    Connections {
        target: Batch
        function onFinished(r) {
            const n = r.ok
            const files = n === 1 ? qsTr("1 file") : qsTr("%1 files").arg(n)
            const folderName = r.folder ? r.folder.substring(r.folder.lastIndexOf("/") + 1) : ""
            if (r.kind === "rotate") {
                if (n > 0) ImageList.filesChanged(r.pairs.map(p => p.to))
            } else {
                ImageList.refresh()
            }

            let text = "", action = "", fn = null
            switch (r.kind) {
            case "trash":
                text = qsTr("Moved %1 to the Trash").arg(files)
                action = qsTr("Undo"); fn = () => Batch.restore(r.pairs, true)
                break
            case "move":
                text = qsTr("Moved %1 to %2").arg(files).arg(folderName)
                action = qsTr("Undo"); fn = () => Batch.restore(r.pairs, false)
                break
            case "rotate":
                text = qsTr("Rotated %1").arg(files)
                action = qsTr("Undo"); fn = () => Batch.rotate(r.pairs.map(p => p.to), -r.degrees)
                break
            case "copy":
            case "export":
                text = (r.kind === "copy" ? qsTr("Copied %1 to %2") : qsTr("Exported %1 to %2")).arg(files).arg(folderName)
                action = qsTr("Show"); fn = () => Qt.openUrlExternally("file://" + encodeURI(r.folder))
                break
            case "restore": text = qsTr("Put back %1").arg(files); break
            }
            if (r.kind === "rotate" && n === 0 && r.failed === 0 && !r.cancelled)
                text = qsTr("Only JPEGs can be rotated without losing quality")
            else if (r.failed > 0)
                text = (n > 0 ? text + "  ·  " : "") + qsTr("%1 failed: %2").arg(r.failed).arg(r.error)
            else if (r.cancelled)
                text = n > 0 ? text + "  ·  " + qsTr("stopped") : qsTr("Stopped")
            else if (r.skipped > 0)
                text += "  ·  " + qsTr("%1 not JPEG, skipped").arg(r.skipped)
            toast.show(text, n > 0 ? action : "", n > 0 ? fn : null)
        }
    }

    // ---- Export ----
    function openExport() {
        if (!haveImage || slideshow || comparing) return
        menu.close()
        if (gridOpen) closeGrid()
        exportPage.active = true
        exportPage.item.show()
    }

    // ---- Slideshow ----
    property bool slideshow: false
    property bool slidePaused: false
    property int slideSeconds: Number(Settings.value("slideshow/seconds", 5))
    onSlideSecondsChanged: Settings.setValue("slideshow/seconds", slideSeconds)
    property bool slideShuffle: String(Settings.value("slideshow/shuffle", false)) === "true"
    onSlideShuffleChanged: Settings.setValue("slideshow/shuffle", slideShuffle)
    property bool slideWasFullscreen: false
    property real slideProgress: 0

    function startSlideshow() {
        if (ImageList.count < 2) {
            toast.show(qsTr("A slideshow needs more than one image"))
            return
        }
        if (editing) endEdit(true)
        if (gridOpen) closeGrid()
        menu.close()
        slideWasFullscreen = fullscreen
        if (!fullscreen && slideFullscreen) win.showFullScreen()
        slideshow = true
        slidePaused = false
        viewer.setMode("fit", false)
        restartSlide()
    }
    function stopSlideshow() {
        if (!slideshow) return
        slideshow = false
        slideAnim.stop()
        slideProgress = 0
        if (!slideWasFullscreen && fullscreen) win.showNormal()
    }
    function restartSlide() {
        if (!slideshow) return
        slideAnim.stop()
        slideProgress = 0
        slideAnim.duration = slideSeconds * 1000
        slideAnim.start()
        if (slidePaused) slideAnim.pause()
    }
    function toggleSlidePause() {
        slidePaused = !slidePaused
        if (slidePaused) slideAnim.pause(); else slideAnim.resume()
    }
    function slideNext() {
        if (slideShuffle && ImageList.count > 2) {
            let i = ImageList.currentIndex
            while (i === ImageList.currentIndex)
                i = Math.floor(Math.random() * ImageList.count)
            navDirection = 1
            ImageList.currentIndex = i
        } else {
            navDirection = 1
            ImageList.currentIndex = (ImageList.currentIndex + 1) % ImageList.count
        }
        restartSlide()
    }
    NumberAnimation {
        id: slideAnim
        target: win
        property: "slideProgress"
        from: 0; to: 1
        duration: 5000
        onFinished: if (win.slideshow && !win.slidePaused) win.slideNext()
    }
    onHaveImageChanged: if (!haveImage) { stopSlideshow(); if (gridOpen) closeGrid() }

    // ---- Details pane ----
    property bool paneWanted: String(Settings.value("view/details", false)) === "true"
    onPaneWantedChanged: Settings.setValue("view/details", paneWanted)
    readonly property bool paneOpen: paneWanted && haveImage

    // ---- Editing ----
    // Edits live on the viewer until saved; `history` holds earlier states for undo,
    // and `undone` the ones stepped back from, for redo.
    property bool editing: false
    property var history: []
    property var undone: []
    readonly property bool canEdit: viewer.hasImage && !ImageList.currentAnimated && ImageList.currentInfo.vector !== true
    readonly property bool dirty: {
        const e = viewer.edit
        return ((e.rot % 360) + 360) % 360 !== 0 || e.fh || e.fv || !!e.tilt || e.crop !== null || !!e.adj || !!e.cut || (!!e.marks && e.marks.length > 0)
    }
    // The current edit with some fields changed.
    function editWith(changes) { return Object.assign({}, viewer.edit, changes) }
    readonly property bool cropping: viewer.cropping
    property bool confirmReplace: false
    property bool escArmed: false
    property int cropAspectId: 0
    property bool cropPortrait: false

    function startEdit() {
        if (gridOpen || slideshow)
            return
        if (reading) endReading()
        picking = false
        if (!canEdit) {
            toast.show(ImageList.currentAnimated ? qsTr("Animated images can't be edited")
                     : ImageList.currentInfo.vector ? qsTr("Vector images can't be edited") : qsTr("Nothing to edit"))
            return
        }
        editing = true
        forgetHistory()
        confirmReplace = false
        poke()
    }
    // Leaves edit mode; `discard` also drops unsaved edits from the view.
    // ---- Removing the background ----
    property bool cutting: false
    property bool askModel: false       // offers the download
    property string cutTool: "loop"     // "loop", "keep" or "erase"
    property bool cutExact: String(Settings.value("cut/exact", false)) === "true"
    onCutExactChanged: Settings.setValue("cut/exact", cutExact)
    property real cutBrush: Number(Settings.value("cut/brush", 35))     // 1 to 100
    onCutBrushChanged: Settings.setValue("cut/brush", cutBrush)
    property bool cutMore: false        // the loop being worked on adds to what is there
    readonly property bool cutBusy: Cutout.state !== "" || askModel
    Binding { target: viewer; property: "ghost"; value: win.cutting && win.cutTool !== "erase" }
    function startCut() {
        if (!editing || viewer.cropping) return
        if (marking) endMarkup()
        adjustOpen = false
        viewer.barsBelow = true
        if (viewer.mode === "fit") viewer.setMode("fit", true)
        cutTool = "loop"
        cutting = true
    }
    function endCut() {
        cancelCut()
        cutting = false
        viewer.barsBelow = false
        if (viewer.mode === "fit") viewer.setMode("fit", true)
    }
    function cancelCut() { askModel = false; Cutout.cancel() }
    function changeCut(c) {
        endAdjustGesture()
        remember()
        confirmReplace = false
        viewer.setEdit(editWith({ cut: c }))
    }
    function cutWhole() {
        if (cutBusy) return
        cutMore = false
        Cutout.start(ImageList.currentPath)
    }
    function cutAround(points, more) {
        const file = viewer.edit.cut ? viewer.edit.cut.file : ""
        cutMore = more && file !== ""
        Cutout.startAround(ImageList.currentPath, points, cutExact, cutMore ? file : "")
    }
    function brushCut(m) {
        const c = viewer.edit.cut
        if (!c && m.type === "keep") { toast.show(qsTr("Nothing has been removed yet")); return }
        changeCut({ file: c ? c.file : "", marks: (c ? c.marks : []).concat([m]) })
    }
    Connections {
        target: Cutout
        function onFinished(path, file, keptLoop) {
            if (!win.cutting || path !== ImageList.currentPath) return
            // Strokes belong to what they were made on.
            win.changeCut({ file: file, marks: win.cutMore && viewer.edit.cut ? viewer.edit.cut.marks : [] })
            if (keptLoop) toast.show(qsTr("Nothing stood out in there, so all of it was kept"))
        }
        function onFailed(path, message) {
            toast.show(message === "" ? qsTr("Couldn't tell the subject from the background. Try drawing around it.")
                                      : qsTr("Couldn't remove the background: %1").arg(message))
        }
        function onNeedsEngine() { toast.show(qsTr("This needs ONNX Runtime (onnxruntime-cpu on Arch). An exact outline works without it.")) }
        function onNeedsModel() { win.askModel = win.cutting }
        function onModelReady() { if (win.cutting) Cutout.retry(); else toast.show(qsTr("The model is ready")) }
        function onDownloadFailed(message) { toast.show(qsTr("Couldn't download the model: %1").arg(message)) }
    }

    function endEdit(discard) {
        if (cutting) endCut()
        if (viewer.cropping)
            viewer.cropping = false
        if (discard && dirty) {
            viewer.setEdit(viewer.noEdit)
            viewer.setMode("fit", true)
        }
        if (marking) endMarkup()
        editing = false
        adjustOpen = false
        forgetHistory()
        confirmReplace = false
        escArmed = false
    }

    // ---- Colour adjustments ----
    property bool adjustOpen: false
    property bool compareHeld: false
    // A drag (or a run of wheel steps) is one step in the undo history.
    property bool adjustGesture: false
    Timer { id: adjustSettle; interval: 700; onTriggered: win.adjustGesture = false }
    function toggleAdjust() {
        if (!editing || viewer.cropping)
            return
        if (marking) endMarkup()
        if (cutting) endCut()
        adjustOpen = !adjustOpen
    }
    function setAdjust(key, value) {
        if (!adjustGesture) {
            remember()
            adjustGesture = true
            confirmReplace = false
        }
        adjustSettle.restart()
        const a = Object.assign({}, noAdjust, viewer.edit.adj || {})
        // Levels and curves are objects, or null for none.
        if (key === "levels" || key === "curves") { if (value) a[key] = value; else delete a[key] }
        else a[key] = Math.round(value)
        const any = Object.keys(noAdjust).some(k => a[k] !== 0) || !!a.levels || !!a.curves
        viewer.setEdit(editWith({ adj: any ? a : null }))
    }
    readonly property var noAdjust: ({ exposure: 0, brightness: 0, contrast: 0, highlights: 0, shadows: 0, saturation: 0, warmth: 0, sharpness: 0 })
    // All of them at once, as one undo step.
    function setAllAdjust(a) {
        endAdjustGesture()
        remember()
        confirmReplace = false
        viewer.setEdit(editWith({ adj: a }))
    }
    function autoAdjust() {
        const a = Editor.autoAdjust(ImageList.currentPath)
        if (Object.keys(a).length === 0) { toast.show(qsTr("Looks balanced as it is")); return }
        // Warmth and sharpness are a matter of taste: left as they are.
        const old = viewer.edit.adj || noAdjust
        setAllAdjust(Object.assign({}, noAdjust, a, { warmth: old.warmth || 0, sharpness: old.sharpness || 0 }))
    }
    // Adjustments carried from one image to another; kept until others are copied.
    property var copiedAdjust: {
        try { return JSON.parse(String(Settings.value("adjust/copied", "null"))) } catch (e) { return null }
    }
    function copyAdjust() {
        if (!viewer.edit.adj) return
        copiedAdjust = Object.assign({}, viewer.edit.adj)
        Settings.setValue("adjust/copied", JSON.stringify(copiedAdjust))
        toast.show(qsTr("Copied the adjustments"))
    }
    function pasteAdjust() { if (copiedAdjust) setAllAdjust(Object.assign({}, noAdjust, copiedAdjust)) }
    function endAdjustGesture() { adjustGesture = false; adjustSettle.stop() }
    function resetAdjust() {
        if (viewer.edit.adj) {
            endAdjustGesture()
            remember()
            viewer.setEdit(editWith({ adj: null }))
        }
    }
    function pushEdit(e) {
        remember()
        viewer.setEdit(e)
        confirmReplace = false
        viewer.setMode("fit", true)
    }
    // Called before every change: a new edit makes the undone ones unreachable.
    function remember() {
        history = history.concat([viewer.edit])
        undone = []
    }
    function forgetHistory() { history = []; undone = [] }
    function undo() {
        endAdjustGesture()
        markup.commitText()
        if (history.length === 0)
            return
        const e = history[history.length - 1]
        undone = undone.concat([viewer.edit])
        history = history.slice(0, -1)
        stepTo(e)
    }
    function redo() {
        endAdjustGesture()
        markup.commitText()
        if (undone.length === 0)
            return
        const e = undone[undone.length - 1]
        history = history.concat([viewer.edit])
        undone = undone.slice(0, -1)
        stepTo(e)
    }
    function stepTo(e) {
        const was = viewer.edit
        confirmReplace = false
        markup.deselect()
        viewer.setEdit(e)
        // Only a change of shape needs a new look at the whole picture.
        if (e.rot !== was.rot || e.crop !== was.crop) viewer.setMode("fit", true)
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
        const W = viewer.fullW, H = viewer.fullH
        pushEdit(editWith({ rot: e.rot + d, crop: c,
                            marks: mapMarks(e.marks, d > 0 ? (x, y) => [H - y, x] : (x, y) => [y, W - x]) }))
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
        const W = viewer.fullW, H = viewer.fullH
        pushEdit(editWith({ fh: fh, fv: fv, tilt: -(e.tilt || 0), crop: c,
                            marks: mapMarks(e.marks, horizontal ? (x, y) => [W - x, y] : (x, y) => [x, H - y]) }))
    }
    // Moves markup along with a rotation or flip; `f` maps a point to its new place.
    function mapMarks(marks, f) {
        if (!marks)
            return marks
        return marks.map(m => {
            const n = Object.assign({}, m)
            if (m.points) {
                n.points = []
                for (let i = 0; i < m.points.length; i += 2)
                    n.points.push(...f(m.points[i], m.points[i + 1]))
            } else if (m.x1 !== undefined) {
                [n.x1, n.y1] = f(m.x1, m.y1)
                ;[n.x2, n.y2] = f(m.x2, m.y2)
            } else if (m.type === "text" || m.type === "step") {
                [n.x, n.y] = f(m.x, m.y)
            } else {
                const a = f(m.x, m.y), b = f(m.x + m.w, m.y + m.h)
                n.x = Math.min(a[0], b[0]); n.y = Math.min(a[1], b[1])
                n.w = Math.abs(b[0] - a[0]); n.h = Math.abs(b[1] - a[1])
            }
            return n
        })
    }

    // ---- Copy text (OCR with tesseract) ----
    property bool reading: false
    property string ocrPath: ""
    property string ocrKey: ""
    property var ocrWords: []
    // tesseract language codes; English plus the system language if it's installed.
    function defaultOcrLangs() {
        const sys = { fi: "fin", sv: "swe", de: "deu", fr: "fra", es: "spa", it: "ita", nl: "nld", pl: "pol",
                      pt: "por", ru: "rus", uk: "ukr", cs: "ces", et: "est", da: "dan", nb: "nor", no: "nor",
                      tr: "tur", ja: "jpn", ko: "kor", zh: "chi_sim", hu: "hun", el: "ell" }[Qt.locale().name.split("_")[0]]
        const list = ["eng"]
        if (sys && Ocr.languages.indexOf(sys) >= 0) list.push(sys)
        return list
    }
    property var ocrLangs: {
        const saved = String(Settings.value("ocr/languages", ""))
        return saved !== "" ? saved.split("+") : defaultOcrLangs()
    }
    onOcrLangsChanged: Settings.setValue("ocr/languages", ocrLangs.join("+"))
    function toggleOcrLang(code) {
        const i = ocrLangs.indexOf(code)
        if (i >= 0 && ocrLangs.length > 1)
            ocrLangs = ocrLangs.filter(c => c !== code)
        else if (i < 0)
            ocrLangs = ocrLangs.concat([code])
    }
    function startReading() {
        if (!haveImage || gridOpen || slideshow || comparing || editing)
            return
        if (!Ocr.available) {
            toast.show(qsTr("Copying text needs tesseract (and a language pack, e.g. tesseract-data-eng)"))
            return
        }
        picking = false
        reading = true
        const key = ImageList.currentPath + "|" + ocrLangs.join("+") + "|" + ImageList.currentInfo.bytes + "|" + ImageList.revision
        if (key === ocrKey)
            return
        ocrWords = []
        ocrKey = ""
        Ocr.recognize(ImageList.currentPath, ocrLangs)
        ocrKey = key
    }
    function endReading() {
        if (Ocr.busy) {
            Ocr.cancel()
            ocrKey = ""
        }
        reading = false
        textLayer.clearSelection()
        root.forceActiveFocus()
    }
    function copyRead() {
        const words = textLayer.hasSelection ? textLayer.selectedWords() : ocrWords
        if (words.length === 0)
            return
        Editor.copyText(Ocr.join(words))
        toast.show(words.length === 1 ? qsTr("Copied 1 word") : qsTr("Copied %1 words").arg(words.length))
    }
    Connections {
        target: Ocr
        function onFinished(path, words) {
            if (path !== ImageList.currentPath)
                return
            win.ocrWords = words
            if (words.length === 0 && win.reading)
                toast.show(qsTr("No text found"))
        }
        function onFailed(path, message) {
            win.ocrKey = ""
            if (path !== ImageList.currentPath)
                return
            win.reading = false
            toast.show(qsTr("Couldn't read the text: %1").arg(message))
        }
    }
    onSlideshowChanged: if (slideshow) { if (reading) endReading(); picking = false }
    onComparingChanged: if (comparing) { if (reading) endReading(); picking = false }
    onGridOpenChanged: if (gridOpen) { if (reading) endReading(); picking = false }

    // ---- Colour picker ----
    property bool picking: false
    property string pickFormat: String(Settings.value("picker/format", "hex"))
    onPickFormatChanged: Settings.setValue("picker/format", pickFormat)
    // The last few, newest first, as "#aarrggbb".
    property var pickedColours: {
        const s = String(Settings.value("picker/recent", ""))
        return s === "" ? [] : s.split(",")
    }
    function togglePicker() {
        if (!picking && (!haveImage || gridOpen || slideshow || comparing || editing)) return
        if (reading) endReading()
        picking = !picking
        root.forceActiveFocus()
    }
    function copyColour(c) {
        const text = ColourPicker.text(c, pickFormat)
        Editor.copyText(text)
        toast.show(qsTr("Copied %1").arg(text))
    }
    function pickColour(c) {
        const id = c.toString()
        pickedColours = [id].concat(pickedColours.filter(o => o !== id)).slice(0, 8)
        Settings.setValue("picker/recent", pickedColours.join(","))
        copyColour(c)
    }
    Binding { target: ColourPicker; property: "path"; value: win.picking ? ImageList.currentPath : "" }
    Connections { target: ImageList; function onRevisionChanged() { if (win.picking) ColourPicker.refresh() } }

    // ---- Markup ----
    property bool marking: false
    property string markTool: String(Settings.value("markup/tool", "pen"))
    property string markColor: String(Settings.value("markup/color", "#f7768e"))
    property int markSize: Number(Settings.value("markup/size", 1))
    onMarkToolChanged: if (markTool !== "select") Settings.setValue("markup/tool", markTool)
    onMarkColorChanged: Settings.setValue("markup/color", markColor)
    property string markFill: String(Settings.value("markup/fill", ""))
    onMarkFillChanged: Settings.setValue("markup/fill", markFill)
    property bool markRound: String(Settings.value("markup/round", false)) === "true"
    onMarkRoundChanged: Settings.setValue("markup/round", markRound)
    // The colour of the last swatch, chosen freely.
    property string ownColor: String(Settings.value("markup/ownColor", "#41a6b5"))
    onOwnColorChanged: Settings.setValue("markup/ownColor", ownColor)
    onMarkSizeChanged: Settings.setValue("markup/size", markSize)
    function startMarkup() {
        if (!editing || viewer.cropping)
            return
        adjustOpen = false
        viewer.barsBelow = true
        if (viewer.mode === "fit") viewer.setMode("fit", true)
        // With marks there already, chances are one of them needs a change.
        if (markTool === "select" && !viewer.edit.marks) markTool = "pen"
        marking = true
    }
    function endMarkup() {
        markup.commitText()
        colourMenu.close()
        marking = false
        viewer.barsBelow = false
        if (viewer.mode === "fit") viewer.setMode("fit", true)
    }
    function addMark(m) {
        remember()
        confirmReplace = false
        viewer.setEdit(editWith({ marks: (viewer.edit.marks || []).concat([m]) }))
    }
    // The marks with something changed; `begin` starts a new undo step.
    function setMarks(marks, begin) {
        if (begin) {
            remember()
            confirmReplace = false
        }
        viewer.setEdit(editWith({ marks: marks.length > 0 ? marks : null }))
    }
    // Colours and sizes go to the picked mark, or else to the next one.
    function chooseMarkColor(c) { if (markup.pickedMark) markup.recolor(c); else markColor = c }
    function chooseMarkSize(i) { if (markup.pickedMark) markup.resize(i); else markSize = i }
    function chooseMarkFill(f) { if (markup.pickedMark) markup.restyle("fill", f); else markFill = f }
    function chooseMarkRound(r) { if (markup.pickedMark) markup.restyle("round", r); else markRound = r }
    function nextMarkFill() {
        const all = ["", "soft", "solid"], now = markup.pickedMark ? markup.pickedMark.fill || "" : markFill
        if (markup.kind === "box" || markup.kind === "ellipse") chooseMarkFill(all[(all.indexOf(now) + 1) % 3])
        else if (markup.kind === "spotlight") chooseMarkRound(!(markup.pickedMark ? markup.pickedMark.round : markRound))
    }
    readonly property var markColors: ["#f7768e", "#ff9e64", "#e0af68", "#9ece6a", "#7dcfff", "#7aa2f7", "#bb9af7", "#ffffff", "#1a1b26"]

    function startCrop() {
        if (!editing || viewer.cropping)
            return
        viewer.cropTilt = viewer.edit.tilt || 0
        viewer.cropping = true
        adjustOpen = false
        if (marking) endMarkup()
        cropPortrait = viewer.fullH > viewer.fullW
        cropAspectId = 0
        cropper.aspect = 0
        cropRatio = null
        cropper.reset(viewer.edit.crop, viewer.edit.tilt)
        viewer.setMode("fit", true)
    }
    function setCropAspect(id) {
        cropAspectId = id
        let a = [0, viewer.fullW / viewer.fullH, 1, 4 / 3, 3 / 2, 16 / 9, cropRatio ? cropRatio.big / cropRatio.small : 0][id]
        if (a > 0 && id !== 1 && cropPortrait)
            a = 1 / a
        cropper.setAspect(a)
    }
    // A ratio from the menu; it joins the buttons as the last one, the way round it was given.
    property var cropRatio: null
    readonly property string cropRatioLabel: !cropRatio ? "" : cropPortrait ? cropRatio.small + ":" + cropRatio.big
                                                                            : cropRatio.big + ":" + cropRatio.small
    function setCropRatio(w, h) {
        cropRatio = { big: Math.max(w, h), small: Math.min(w, h) }
        if (w !== h) cropPortrait = h > w
        setCropAspect(6)
    }
    function swapCropOrientation() {
        cropPortrait = !cropPortrait
        if (cropper.aspect > 0)
            cropper.setAspect(1 / cropper.aspect)
    }
    function applyCrop() {
        const W = viewer.fullW, H = viewer.fullH
        const t = cropper.tilt
        const c = t === 0 ? cropper.pixels : Object.assign({ want: cropper.wanted }, cropper.pixels)
        const whole = t === 0 && c.x <= 0 && c.y <= 0 && c.width >= W - 1 && c.height >= H - 1
        // Nothing changed: not a step worth undoing.
        const old = viewer.edit.crop, oldTilt = viewer.edit.tilt || 0
        if (t === oldTilt && (whole ? old === null : old !== null && old.x === c.x && old.y === c.y
                                                     && old.width === c.width && old.height === c.height)) { cancelCrop(); return }
        const marks = viewer.turnMarks(viewer.edit.marks, t - oldTilt)
        viewer.cropping = false
        pushEdit(editWith({ tilt: t, crop: whole ? null : c, marks: marks }))
    }
    function tiltTo(degrees) {
        cropper.setTilt(degrees)
        tiltHold.restart()
    }
    // Keeps the finer grid up for a moment after the wheel or a key.
    Timer { id: tiltHold; interval: 900 }
    // A side of the crop in pixels: Enter or leaving the field applies it.
    component SizeField: TextField {
        property real value: 0
        signal entered(real v)
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: 76
        implicitHeight: 38
        validator: IntValidator { bottom: 1; top: 999999 }
        function show() { if (!focused) text = Math.round(value).toString() }
        function take() { if (Number(text) >= 1 && Number(text) !== Math.round(value)) entered(Number(text)) }
        Component.onCompleted: show()
        onValueChanged: show()
        onFocusedChanged: if (focused) selectAll(); else { if (win.cropping) take(); show() }
        onAccepted: root.forceActiveFocus()
    }
    readonly property bool cropKeys: !comparing && !overlayOpen && cropping && !cropW.focused && !cropH.focused && !ratioMenu.open
    function cancelCrop() {
        viewer.cropping = false
        viewer.setMode("fit", true)
    }
    function save(replace) {
        if (!dirty || Editor.busy)
            return
        if (replace && askReplace && !confirmReplace) {
            confirmReplace = true
            replaceTimer.restart()
            return
        }
        confirmReplace = false
        const e = viewer.edit
        const c = e.crop ? Qt.rect(e.crop.x, e.crop.y, e.crop.width, e.crop.height) : Qt.rect(0, 0, 0, 0)
        savingReplace = replace
        Editor.save(ImageList.currentPath, e.rot, e.fh, e.fv, e.tilt || 0, c, e.adj || {}, e.marks || [], e.cut || {}, replace)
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
            win.adjustOpen = false
            win.marking = false
            if (win.cutting) win.endCut()
            win.forgetHistory()
            const lossless = message === "lossless"
            if (win.savingReplace) {
                ImageList.reloadCurrent()
                toast.show(lossless ? qsTr("Saved without re-encoding") : qsTr("Saved"))
            } else {
                win.navDirection = 0
                ImageList.open(path)
                const name = path.substring(path.lastIndexOf("/") + 1)
                toast.show(lossless ? qsTr("Saved as %1, without re-encoding").arg(name) : qsTr("Saved as %1").arg(name))
            }
        }
    }

    Connections {
        target: ImageList
        function onCurrentChanged() {
            if (win.reading)
                win.endReading()
            if (win.editing) {
                if (win.dirty && ImageList.currentUrl.toString() !== viewer.shownUrl.toString())
                    toast.show(qsTr("Unsaved edits discarded"))
                win.endEdit(false)
            }
            viewer.show(ImageList.currentUrl, ImageList.currentAnimated, win.navDirection, ImageList.currentInfo)
            win.navDirection = 0
        }
    }
    Component.onCompleted: {
        ColorScheme.refresh()
        if (ImageList.count > 0)
            viewer.show(ImageList.currentUrl, ImageList.currentAnimated, 0, ImageList.currentInfo)
    }

    // Warm the cache for the neighbours so stepping through is instant.
    // Only the one you're heading towards: each preloaded image is a full decoded copy
    // (33 MB for a 4K photo). Off during compare and slideshow shuffle, where the next
    // image isn't the neighbour.
    property int browseDirection: 1
    Image {
        visible: false
        asynchronous: true
        autoTransform: true
        source: ImageList.count > 1 && !win.comparing && !(win.slideshow && win.slideShuffle)
                ? ImageList.urlAt(win.browseDirection) : ""
        // As in the viewer, which takes this very image from the cache.
        colorSpace.namedColorSpace: ColorSpace.SRgb
    }

    // ---- Chrome visibility ----

    property bool pointerActive: true
    readonly property bool chromeShown: !haveImage || editing || menu.open || cmpHover.hovered || pointerActive || topHover.hovered || barHover.hovered || editHover.hovered || slideHover.hovered
                                        || prevButton.hovered || nextButton.hovered || stripHover.hovered
    function poke() { pointerActive = true; idle.restart() }
    Timer { id: idle; interval: 2200; onTriggered: win.pointerActive = false }

    Item {
        id: root
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Math.min(pane.x, adjustPane.x)
        focus: true

        // Hold \ in edit mode to see the picture without its colour adjustments.
        Keys.onPressed: (k) => { if (k.key === Qt.Key_Backslash && win.editing && !k.isAutoRepeat) { win.compareHeld = true; k.accepted = true } }
        Keys.onReleased: (k) => { if (k.key === Qt.Key_Backslash && !k.isAutoRepeat) { win.compareHeld = false; k.accepted = true } }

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

        AmbientBackground {
            anchors.fill: parent
            path: ImageList.currentPath
            active: win.ambientOn && win.haveImage
            strength: Math.min(0.9, win.ambientStrength + (win.slideshow ? 0.15 : 0))
        }

        Viewer {
            id: viewer
            x: 0
            y: 0
            height: parent.height
            width: win.sideBySide ? Math.round((parent.width - 6) / 2) : parent.width
            Behavior on width {
                enabled: !win.fullscreen
                NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault }
            }
            onZoomChanged: if (win.syncing && win.driver === viewer) viewer2.syncFrom(viewer)
            onContentXChanged: if (win.syncing && win.driver === viewer) viewer2.syncFrom(viewer)
            onContentYChanged: if (win.syncing && win.driver === viewer) viewer2.syncFrom(viewer)
            onHasImageChanged: if (win.comparing && hasImage) win.syncAfterLoad(viewer2, viewer)
            // A new image on either side: line the right side up with the left again.
            onCurrentChanged: if (win.comparing) { win.driver = viewer; win.syncAfterLoad(viewer2, viewer) }
            drift: win.slideshow && !win.slidePaused
            defaultMode: win.defaultZoom
            enlargeSmall: win.enlargeSmall
            wheelZooms: win.wheelZooms
            onWheelStep: (d) => d > 0 ? win.goNext() : win.goPrevious()
            driftDuration: win.slideSeconds * 1000 + 1200
            visible: win.haveImage
            hideCursor: win.fullscreen && !win.chromeShown
            backdrop: win.backdrop
            picking: win.picking
            adjustBypass: win.editing && ((adjustPane.item !== null && adjustPane.item.comparing) || win.compareHeld)
            onActivity: { win.driver = viewer; win.poke() }
        }

        // ---- Compare: the second image ----
        Item {
            id: cmpBox
            visible: win.comparing
            readonly property real sliderX: Math.round(parent.width * win.sliderPos)
            x: win.sideBySide ? viewer.width + 6 : sliderX
            y: 0
            width: parent.width - x
            height: parent.height
            clip: true
            Rectangle { anchors.fill: parent; color: Theme.bgDark; opacity: win.sideBySide ? 0 : 1 }
            Viewer {
                id: viewer2
                x: win.sideBySide ? 0 : -cmpBox.x
                width: win.sideBySide ? cmpBox.width : root.width
                height: parent.height
                backdrop: win.backdrop
                defaultMode: win.defaultZoom
                enlargeSmall: win.enlargeSmall
                wheelZooms: true
                hideCursor: viewer.hideCursor
                onActivity: { win.driver = viewer2; win.poke() }
                onZoomChanged: if (win.syncing && win.driver === viewer2) viewer.syncFrom(viewer2)
                onContentXChanged: if (win.syncing && win.driver === viewer2) viewer.syncFrom(viewer2)
                onContentYChanged: if (win.syncing && win.driver === viewer2) viewer.syncFrom(viewer2)
                onHasImageChanged: if (win.comparing && hasImage) win.syncAfterLoad(viewer2, viewer)
            // A new image on either side: line the right side up with the left again.
            onCurrentChanged: if (win.comparing) { win.driver = viewer; win.syncAfterLoad(viewer2, viewer) }
            }
        }
        // Gap between the two sides / the slider's divider with its handle.
        Rectangle {
            visible: win.comparing
            x: win.sideBySide ? viewer.width + 2 : cmpBox.sliderX - 1
            width: 2
            height: parent.height
            color: win.sideBySide ? Theme.outlineDim : Theme.text
            opacity: win.sideBySide ? 1 : 0.9
        }
        Item {
            id: sliderHandle
            visible: win.comparing && !win.sideBySide
            width: 44; height: 64
            x: cmpBox.sliderX - width / 2
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                anchors.centerIn: parent
                width: handleDrag.pressed ? 36 : handleHover.hovered ? 40 : 34
                height: handleDrag.pressed ? 72 : 56
                radius: handleDrag.pressed ? Theme.radiusMedium : width / 2
                color: handleDrag.pressed ? Theme.primary : Theme.text
                Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                Icon { anchors.centerIn: parent; path: Icons.drag_h; size: 22; color: Theme.bgDark }
            }
            HoverHandler { id: handleHover; cursorShape: Qt.SplitHCursor }
            MouseArea {
                id: handleDrag
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.SplitHCursor
                onPositionChanged: (m) => {
                    if (!pressed) return
                    const p = mapToItem(root, m.x, m.y)
                    win.sliderPos = Math.max(0.02, Math.min(0.98, p.x / root.width))
                }
            }
        }
        // Names on both sides
        component SideLabel: Rectangle {
            property string text
            visible: win.comparing
            y: win.chromeShown ? Theme.edge : -height - 8
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            width: Math.min(label.implicitWidth + 28, root.width / 2 - 40)
            height: 32
            radius: 16
            color: Theme.chrome
            border.color: Theme.outlineDim
            Text {
                id: label
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 28)
                text: parent.text
                elide: Text.ElideMiddle
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textSmall + 1
            }
        }
        SideLabel {
            text: ImageList.currentName
            x: win.sideBySide ? (viewer.width - width) / 2 : Math.max(Theme.edge, Math.min(cmpBox.sliderX - width - 16, (cmpBox.sliderX - width) / 2))
        }
        SideLabel {
            text: win.compareIndex >= 0 ? ImageList.nameAt(win.compareIndex) : ""
            x: win.sideBySide ? cmpBox.x + (cmpBox.width - width) / 2
                              : Math.min(root.width - width - Theme.edge, Math.max(cmpBox.sliderX + 16, cmpBox.sliderX + (root.width - cmpBox.sliderX - width) / 2))
        }

        CropOverlay {
            id: cropper
            anchors.fill: viewer
            view: viewer
            tilting: tiltSlider.dragging || tiltHold.running
            onTiltChanged: if (viewer.cropping) viewer.cropTilt = tilt
            visible: viewer.cropping
            opacity: viewer.cropping ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        }

        MarkupOverlay {
            id: markup
            anchors.fill: viewer
            view: viewer
            visible: win.editing
            active: win.marking
            tool: win.markTool
            color: win.markColor
            sizeId: win.markSize
            fill: win.markFill
            round: win.markRound
            onAdded: (m) => win.addMark(m)
            onChanged: (marks, begin) => win.setMarks(marks, begin)
            onToolRequested: (tool) => win.markTool = tool
            onTypingFinished: root.forceActiveFocus()
        }

        CutOverlay {
            anchors.fill: viewer
            view: viewer
            active: win.cutting
            tool: win.cutTool
            working: win.cutBusy
            // From a few pixels to a quarter of the picture.
            brushWidth: {
                const side = Math.max(viewer.current.naturalW, viewer.current.naturalH), s = win.cutBrush / 100
                return Math.max(2, side * (0.002 + 0.25 * s * s))
            }
            onOutlined: (points, more) => win.cutAround(points, more)
            onStroked: (m) => win.brushCut(m)
        }

        PickerOverlay {
            anchors.fill: viewer
            view: viewer
            active: win.picking
            covered: pickHover.hovered
            onPicked: (c) => win.pickColour(c)
        }

        TextOverlay {
            id: textLayer
            anchors.fill: viewer
            view: viewer
            active: win.reading
            busy: Ocr.busy
            words: win.ocrWords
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
            y: win.chromeShown && win.haveImage && !win.comparing ? Theme.edge : -height - 8
            opacity: win.chromeShown && win.haveImage && !win.comparing ? 1 : 0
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
            readonly property bool shown: win.chromeShown && ImageList.count > 1 && !win.editing && !win.slideshow && !win.comparing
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
            readonly property bool shown: win.chromeShown && win.haveImage && !win.editing && !win.slideshow && !win.comparing && !win.reading && !win.picking
            y: shown ? parent.height - height - Theme.edge : parent.height + 8
            opacity: shown ? 1 : 0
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
            IconButton {
                visible: ImageList.filtered
                icon: Icons.filter
                checked: true
                tip: qsTr("Only search results (%1 of %2). Click for all").arg(ImageList.count).arg(ImageList.allPaths.length)
                onClicked: ImageList.browse({}, ImageList.currentPath)
            }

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
            IconButton { icon: Icons.text_scan; tip: qsTr("Copy text (O)"); onClicked: win.startReading() }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton {
                id: moreButton
                icon: Icons.more; tip: qsTr("More")
                checked: menu.open
                onClicked: menu.open ? menu.close() : menu.show(moreButton.mapToItem(menu, moreButton.width + 6, -12))
            }
            IconButton { visible: !win.compact; icon: Icons.open; tip: qsTr("Open (Ctrl+O)"); onClicked: dialog.open() }
            IconButton {
                icon: win.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen
                tip: win.fullscreen ? qsTr("Leave fullscreen (F)") : qsTr("Fullscreen (F)")
                onClicked: win.toggleFullscreen()
            }
        }

        // ---- Copy-text toolbar (replaces the toolbar while reading) ----
        Pill {
            id: textBar
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.reading ? parent.height - height - Theme.edge : parent.height + 8
            opacity: win.reading ? 1 : 0
            visible: opacity > 0
            padding: 6
            spacing: 2
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }

            IconButton { icon: Icons.close; tip: qsTr("Done (Esc)"); onClicked: win.endReading() }
            Item { width: 4; height: 1 }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                path: Icons.text_scan
                size: 20
                color: Ocr.busy ? Theme.blue : Theme.textDim
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 8
                rightPadding: 12
                text: Ocr.busy ? qsTr("Reading text…")
                    : win.ocrWords.length === 0 ? qsTr("No text found")
                    : textLayer.hasSelection ? qsTr("%1 of %2 words").arg(textLayer.selCount).arg(win.ocrWords.length)
                    : win.ocrWords.length === 1 ? qsTr("1 word") : qsTr("%1 words").arg(win.ocrWords.length)
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            Divider { visible: !Ocr.busy && win.ocrWords.length > 0 }
            Item { width: 6; height: 1; visible: !Ocr.busy && win.ocrWords.length > 0 }
            TextButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !Ocr.busy && win.ocrWords.length > 0
                kind: "text"
                text: textLayer.hasSelection ? qsTr("Clear") : qsTr("Select all")
                onClicked: textLayer.hasSelection ? textLayer.clearSelection() : textLayer.selectAll()
            }
            TextButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: !Ocr.busy && win.ocrWords.length > 0
                icon: Icons.copy
                text: textLayer.hasSelection ? qsTr("Copy") : qsTr("Copy all")
                onClicked: win.copyRead()
            }
            Item { width: 2; height: 1 }
        }

        // ---- Colour picker toolbar (replaces the toolbar while picking) ----
        Pill {
            id: pickBar
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.picking ? parent.height - height - Theme.edge : parent.height + 8
            opacity: win.picking ? 1 : 0
            visible: opacity > 0
            padding: 6
            spacing: 2
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            // Clicks between the buttons are not picks.
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds }
            HoverHandler { id: pickHover }

            IconButton { icon: Icons.close; tip: qsTr("Done (Esc)"); onClicked: win.togglePicker() }
            Item { width: 4; height: 1 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: win.pickedColours.length === 0
                leftPadding: 8
                rightPadding: 12
                text: ColourPicker.ready ? qsTr("Click a colour to copy it") : qsTr("Loading…")
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            Repeater {
                model: win.pickedColours
                delegate: Item {
                    id: swatch
                    required property string modelData
                    width: 36; height: 36
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    Rectangle {
                        anchors.centerIn: parent
                        width: pickMouse.pressed ? 22 : pickMouse.containsMouse ? 28 : 26; height: width
                        radius: pickMouse.containsMouse ? 9 : width / 2
                        color: swatch.modelData
                        border.color: Theme.outline
                        border.width: 1
                        Behavior on width { NumberAnimation { duration: Theme.fast } }
                        Behavior on radius { NumberAnimation { duration: Theme.medium } }
                    }
                    MouseArea {
                        id: pickMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.copyColour(Qt.color(swatch.modelData))
                    }
                    Tooltip { text: ColourPicker.text(Qt.color(swatch.modelData), win.pickFormat); shown: pickMouse.containsMouse }
                }
            }
            Divider {}
            Item { width: 6; height: 1 }
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                options: [{ id: "hex", label: "HEX" }, { id: "rgb", label: "RGB" }, { id: "hsl", label: "HSL" }]
                value: win.pickFormat
                onPicked: (id) => win.pickFormat = id
            }
            Item { width: 2; height: 1 }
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
            // The markup tools don't fit a narrow window at full size.
            scale: Math.min(1, (parent.width - 24) / Math.max(1, width))
            transformOrigin: Item.Bottom

            // Tools
            Row {
                visible: !win.cropping && !win.marking && !win.cutting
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
                IconButton { icon: Icons.tune; tip: qsTr("Adjust colours (A)"); checked: win.adjustOpen; onClicked: win.toggleAdjust() }
                IconButton { icon: Icons.cut_out; tip: qsTr("Remove the background (B)"); checked: !!viewer.edit.cut; onClicked: win.startCut() }
                IconButton { icon: Icons.markup; tip: qsTr("Markup (M)"); checked: !!viewer.edit.marks; onClicked: win.startMarkup() }
                Item { width: 6; height: 1 }
                Divider {}
                Item { width: 6; height: 1 }
                IconButton { icon: Icons.undo; tip: qsTr("Undo (Ctrl+Z)"); enabled: win.history.length > 0; onClicked: win.undo() }
                IconButton { icon: Icons.redo; tip: qsTr("Redo (Ctrl+Shift+Z)"); enabled: win.undone.length > 0; onClicked: win.redo() }
                IconButton { icon: Icons.reset; tip: qsTr("Reset all edits"); enabled: win.dirty; onClicked: win.resetEdits() }
                IconButton { icon: Icons.export_icon; tip: qsTr("Export… (Ctrl+Shift+E)"); onClicked: win.openExport() }
                Item { width: 10; height: 1 }
                TextButton {
                    anchors.verticalCenter: parent.verticalCenter
                    kind: win.confirmReplace ? "filled" : "tonal"
                    accent: Theme.red
                    text: win.confirmReplace ? qsTr("Replace original?") : qsTr("Replace")
                    // without the question: replace at once
                    enabled: win.dirty && !Editor.busy && Editor.canReplace(ImageList.currentPath, !!viewer.edit.cut)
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

            // Removing the background
            Row {
                visible: win.cutting
                spacing: 2
                Item { width: 2; height: 1 }
                TextButton {
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "tonal"
                    icon: Icons.auto_fix
                    text: qsTr("Automatic")
                    enabled: !win.cutBusy
                    onClicked: win.cutWhole()
                }
                Item { width: 6; height: 1 }
                Divider {}
                Item { width: 6; height: 1 }
                IconButton { icon: Icons.lasso; tip: qsTr("Draw around what to keep (2)"); checked: win.cutTool === "loop"; onClicked: win.cutTool = "loop" }
                IconButton { icon: Icons.brush; tip: qsTr("Brush it back (3)"); checked: win.cutTool === "keep"; onClicked: win.cutTool = "keep" }
                IconButton { icon: Icons.eraser; tip: qsTr("Erase (4)"); checked: win.cutTool === "erase"; onClicked: win.cutTool = "erase" }
                Item { width: 6; height: 1 }
                Divider {}
                Item { width: 6; height: 1 }
                IconButton { icon: Icons.undo; tip: qsTr("Undo (Ctrl+Z)"); enabled: win.history.length > 0 && !win.cutBusy; onClicked: win.undo() }
                IconButton { icon: Icons.redo; tip: qsTr("Redo (Ctrl+Shift+Z)"); enabled: win.undone.length > 0 && !win.cutBusy; onClicked: win.redo() }
                IconButton { icon: Icons.reset; tip: qsTr("Bring the whole background back"); enabled: !!viewer.edit.cut && !win.cutBusy; onClicked: win.changeCut(null) }
                Item { width: 4; height: 1 }
                TextButton { anchors.verticalCenter: parent.verticalCenter; icon: Icons.check; text: qsTr("Done"); onClicked: win.endCut() }
                Item { width: 2; height: 1 }
            }

            // Markup controls
            Row {
                visible: win.marking
                spacing: 2
                Item { width: 2; height: 1 }
                Repeater {
                    model: [{ id: "select", icon: Icons.select_tool, tip: qsTr("Select and change marks (V, or right-click one)") },
                            { id: "pen", icon: Icons.markup, tip: qsTr("Pen (1)") },
                            { id: "highlighter", icon: Icons.highlighter_tool, tip: qsTr("Highlighter (2)") },
                            { id: "line", icon: Icons.line_tool, tip: qsTr("Line (L)") },
                            { id: "arrow", icon: Icons.arrow_tool, tip: qsTr("Arrow (3)") },
                            { id: "box", icon: Icons.box_tool, tip: qsTr("Box (4)") },
                            { id: "ellipse", icon: Icons.ellipse_tool, tip: qsTr("Ellipse (O)") },
                            { id: "text", icon: Icons.text_tool, tip: qsTr("Text (5)") },
                            { id: "step", icon: Icons.step_tool, tip: qsTr("Numbered steps (6)") },
                            { id: "spotlight", icon: Icons.spotlight_tool, tip: qsTr("Spotlight: darkens the rest (S)") },
                            { id: "blur", icon: Icons.blur_tool, tip: qsTr("Blur (7)") },
                            { id: "pixelate", icon: Icons.pixelate_tool, tip: qsTr("Pixelate (8)") }]
                    delegate: IconButton {
                        required property var modelData
                        icon: modelData.icon
                        tip: modelData.tip
                        checked: win.markTool === modelData.id
                        onClicked: win.markTool = modelData.id
                    }
                }
                Item { width: 6; height: 1 }
                Divider {}
                Item { width: 6; height: 1 }
                IconButton { icon: Icons.trash; tip: qsTr("Delete the selected mark (Del)"); enabled: markup.pickedMark !== null; onClicked: markup.remove() }
                IconButton { icon: Icons.undo; tip: qsTr("Undo (Ctrl+Z)"); enabled: win.history.length > 0; onClicked: win.undo() }
                IconButton { icon: Icons.redo; tip: qsTr("Redo (Ctrl+Shift+Z)"); enabled: win.undone.length > 0; onClicked: win.redo() }
                Item { width: 4; height: 1 }
                TextButton { anchors.verticalCenter: parent.verticalCenter; icon: Icons.check; text: qsTr("Done"); onClicked: win.endMarkup() }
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
                             .concat(win.cropRatio ? [{ id: 6, label: win.cropRatioLabel }] : [])
                    value: win.cropAspectId
                    onPicked: (id) => win.setCropAspect(id)
                }
                IconButton {
                    id: ratioButton
                    anchors.verticalCenter: parent.verticalCenter
                    icon: Icons.more
                    tip: qsTr("More ratios")
                    onClicked: { const p = mapToItem(root, width / 2, -14); ratioMenu.show(Qt.point(p.x, p.y)) }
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

        // The chosen tool's options while removing the background, or how the work is going
        Pill {
            id: cutBar
            readonly property bool shown: win.cutting
            // Keeps its words while it fades out.
            property string mode: "loop"
            readonly property string now: !win.cutting ? "" : win.askModel ? "ask" : Cutout.state !== "" ? Cutout.state : win.cutTool === "loop" ? "loop" : "brush"
            readonly property bool busy: mode !== "loop" && mode !== "brush"
            onNowChanged: if (now !== "") mode = now
            anchors.horizontalCenter: parent.horizontalCenter
            y: editBar.y - height - 10
            opacity: shown ? 1 : 0
            visible: opacity > 0
            spacing: 10
            scale: Math.min(1, (parent.width - 24) / Math.max(1, width))
            transformOrigin: Item.Bottom
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            Item { width: 4; height: 1 }
            Icon { anchors.verticalCenter: parent.verticalCenter; path: cutBar.mode === "loop" ? Icons.lasso : cutBar.mode === "brush" ? (win.cutTool === "keep" ? Icons.brush : Icons.eraser) : cutBar.mode === "working" ? Icons.cut_out : Icons.download; size: 20; color: Theme.blue }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: cutBar.mode === "ask" ? qsTr("This needs a model, downloaded once (%1 MB).\nYour pictures never leave this computer.").arg(Cutout.modelMegabytes)
                    : cutBar.mode === "downloading" ? qsTr("Downloading the model… %1 %").arg(Math.floor(Cutout.progress * 100))
                    : cutBar.mode === "working" ? qsTr("Finding the edges…")
                    : cutBar.mode === "brush" ? qsTr("Brush size")
                    : win.cutExact ? qsTr("Draw exactly what to keep") : qsTr("Draw around what to keep")
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            Slider {
                anchors.verticalCenter: parent.verticalCenter
                visible: cutBar.mode === "brush"
                width: 220
                from: 1; to: 100
                value: win.cutBrush
                onMoved: (v) => win.cutBrush = v
            }
            Divider { visible: cutBar.mode === "loop" }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: cutBar.mode === "loop"
                text: qsTr("Exact outline")
                color: Theme.textDim
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            Switch {
                anchors.verticalCenter: parent.verticalCenter
                visible: cutBar.mode === "loop"
                checked: win.cutExact
                onToggled: win.cutExact = !checked
            }
            WavyProgress {
                anchors.verticalCenter: parent.verticalCenter
                visible: cutBar.mode === "downloading"
                width: 160
                value: Cutout.progress
            }
            TextButton { anchors.verticalCenter: parent.verticalCenter; visible: cutBar.busy; kind: "text"; text: qsTr("Cancel"); onClicked: win.cancelCut() }
            TextButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: cutBar.mode === "ask"
                icon: Icons.download
                text: qsTr("Download")
                onClicked: { win.askModel = false; Cutout.download() }
            }
            Item { width: 2; height: 1 }
        }

        // Colours, sizes and fills, above the markup tools
        Pill {
            id: markBar
            anchors.horizontalCenter: parent.horizontalCenter
            y: editBar.y - height - 10
            opacity: win.marking ? 1 : 0
            visible: opacity > 0
            spacing: 2
            scale: Math.min(1, (parent.width - 24) / Math.max(1, width))
            transformOrigin: Item.Bottom
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            Item { width: 6; height: 1 }
            // Colours and sizes (blur and pixelate have neither, a spotlight only its darkness)
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                opacity: markup.canColor ? 1 : 0.35
                enabled: markup.canColor
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                Repeater {
                    model: win.markColors.concat([win.ownColor])
                    delegate: Item {
                        id: swatch
                        required property string modelData
                        required property int index
                        readonly property bool own: index === win.markColors.length
                        readonly property string now: markup.pickedMark ? markup.pickedColor : win.markColor
                        readonly property bool chosen: now === modelData && (!own || win.markColors.indexOf(now) < 0)
                        width: 28; height: 28
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        Rectangle {
                            anchors.centerIn: parent
                            width: swatch.chosen ? 28 : 0; height: width
                            radius: width / 2
                            color: "transparent"
                            border.color: Theme.text
                            border.width: 2
                            Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: swatchMouse.pressed ? 14 : swatch.chosen ? 18 : 20; height: width
                            radius: swatch.chosen ? 6 : width / 2
                            color: swatch.modelData
                            border.color: Theme.outline
                            border.width: swatch.modelData === "#1a1b26" ? 1 : 0
                            Behavior on width { NumberAnimation { duration: Theme.fast } }
                            Behavior on radius { NumberAnimation { duration: Theme.medium } }
                        }
                        Icon {
                            visible: swatch.own
                            anchors.centerIn: parent
                            path: Icons.palette_outline
                            size: 12
                            color: Qt.color(swatch.modelData).hslLightness > 0.5 ? "#16161e" : "#ffffff"
                        }
                        MouseArea {
                            id: swatchMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                win.chooseMarkColor(swatch.modelData)
                                if (!swatch.own) return
                                const p = mapToItem(root, width / 2, -14)
                                colourMenu.show(Qt.point(p.x, p.y), swatch.modelData)
                            }
                        }
                    }
                }
            }
            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                opacity: markup.canSize ? 1 : 0.35
                enabled: markup.canSize
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                Repeater {
                    model: 3
                    delegate: Item {
                        id: sizeButton
                        required property int index
                        readonly property bool chosen: (markup.pickedMark ? markup.pickedSize : win.markSize) === index
                        width: 30; height: 36
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        Rectangle {
                            anchors.fill: parent
                            radius: sizeButton.chosen ? 12 : 15
                            color: sizeButton.chosen ? Theme.secondaryContainer : sizeMouse.containsMouse ? Theme.surfaceHighest : "transparent"
                            Behavior on radius { NumberAnimation { duration: Theme.medium } }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: [5, 9, 14][sizeButton.index]; height: width
                            radius: width / 2
                            color: sizeButton.chosen ? Theme.secondaryContainerText : Theme.textDim
                        }
                        MouseArea {
                            id: sizeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.chooseMarkSize(sizeButton.index)
                        }
                    }
                }
            }
            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }
            // Outline, tinted or filled; for a spotlight its shape instead.
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                readonly property bool shapes: markup.kind === "spotlight"
                readonly property bool fills: markup.kind === "box" || markup.kind === "ellipse"
                id: fillRow
                opacity: fills || shapes ? 1 : 0.35
                enabled: fills || shapes
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                Repeater {
                    model: 3
                    delegate: Item {
                        id: fillButton
                        required property int index
                        readonly property string fill: ["", "soft", "solid"][index]
                        readonly property bool chosen: fillRow.shapes ? (markup.pickedMark ? markup.pickedMark.round === true : win.markRound) === (index === 1)
                                                                      : (markup.pickedMark ? markup.pickedMark.fill || "" : win.markFill) === fill
                        readonly property color ink: chosen ? Theme.secondaryContainerText : Theme.textDim
                        width: 34; height: 36
                        opacity: fillRow.shapes && index === 2 ? 0 : 1
                        enabled: opacity > 0
                        Rectangle {
                            anchors.fill: parent
                            radius: fillButton.chosen ? 12 : 17
                            color: fillButton.chosen ? Theme.secondaryContainer : fillMouse.containsMouse ? Theme.surfaceHighest : "transparent"
                            Behavior on radius { NumberAnimation { duration: Theme.medium } }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 18; height: 14
                            radius: markup.kind === "ellipse" || (fillRow.shapes && fillButton.index === 1) ? 7 : 4
                            color: fillRow.shapes || fillButton.index === 0 ? "transparent"
                                 : Qt.rgba(fillButton.ink.r, fillButton.ink.g, fillButton.ink.b, fillButton.index === 1 ? 0.35 : 1)
                            border.color: fillButton.ink
                            border.width: 2
                        }
                        MouseArea {
                            id: fillMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: fillRow.shapes ? win.chooseMarkRound(fillButton.index === 1) : win.chooseMarkFill(fillButton.fill)
                        }
                        Tooltip {
                            text: fillRow.shapes ? [qsTr("Rectangle (X)"), qsTr("Ellipse (X)"), ""][fillButton.index]
                                                 : [qsTr("Outline (X)"), qsTr("Tinted (X)"), qsTr("Filled (X)")][fillButton.index]
                            shown: fillMouse.containsMouse && !fillMouse.pressed
                        }
                    }
                }
            }
            Item { width: 6; height: 1 }
        }

        // Straightening and the exact size, above the crop controls
        Pill {
            id: cropBar
            anchors.horizontalCenter: parent.horizontalCenter
            y: editBar.y - height - 10
            opacity: win.cropping ? 1 : 0
            visible: opacity > 0
            spacing: 8
            scale: Math.min(1, (parent.width - 24) / Math.max(1, width))
            transformOrigin: Item.Bottom
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: cropBarHover }
            Item { width: 4; height: 1 }
            Icon { anchors.verticalCenter: parent.verticalCenter; path: Icons.straighten; size: 20; color: Theme.textDim }
            Slider {
                id: tiltSlider
                anchors.verticalCenter: parent.verticalCenter
                width: 300
                from: -30; to: 30; stepSize: 0.1; wheelStep: 0.1
                centered: true
                resettable: true
                value: cropper.tilt
                valueText: cropper.tilt.toFixed(1) + "°"
                onMoved: (v) => win.tiltTo(v)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                horizontalAlignment: Text.AlignRight
                text: cropper.tilt.toFixed(1) + "°"
                color: cropper.tilt !== 0 ? Theme.text : Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            IconButton { anchors.verticalCenter: parent.verticalCenter; icon: Icons.reset; tip: qsTr("Straight again"); enabled: cropper.tilt !== 0; onClicked: win.tiltTo(0) }
            Divider {}
            SizeField { id: cropW; value: cropper.pixels.width; onEntered: (v) => cropper.setSize(v, cropper.aspect > 0 ? v / cropper.aspect : cropper.rect.height) }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "×"; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.textBody }
            SizeField { id: cropH; value: cropper.pixels.height; onEntered: (v) => cropper.setSize(cropper.aspect > 0 ? v * cropper.aspect : cropper.rect.width, v) }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "px"; color: Theme.textMuted; font.family: Theme.font; font.pixelSize: Theme.textBody }
            Item { width: 6; height: 1 }
        }

        // ---- Filmstrip ----
        Rectangle {
            id: strip
            readonly property bool shown: win.stripWanted && win.chromeShown && ImageList.count > 1 && !win.editing && !win.slideshow && !win.comparing && !win.reading && !win.picking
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
            keysEnabled: !win.overlayOpen
            onPicked: (path) => {
                win.navDirection = 0
                ImageList.browse(gridPage.dupMode ? {} : gridPage.filter, path)
                win.closeGrid()
            }
            onExportRequested: (paths) => { exportPage.active = true; exportPage.item.showBatch(paths) }
            onCompareRequested: (a, b) => win.comparePair(a, b)
            onMessage: (text) => toast.show(text)
        }

        // ---- Compare controls ----
        Pill {
            id: cmpBar
            readonly property bool shown: win.comparing && win.chromeShown
            anchors.horizontalCenter: parent.horizontalCenter
            y: shown ? parent.height - height - Theme.edge : parent.height + 8
            opacity: shown ? 1 : 0
            visible: opacity > 0
            padding: 6
            spacing: 2
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: cmpHover }

            IconButton { icon: Icons.close; tip: qsTr("Stop comparing (Esc)"); onClicked: win.stopCompare() }
            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }
            IconButton { icon: Icons.chevron_left; tip: qsTr("Left image: previous (Shift+←)"); onClicked: win.stepLeft(-1) }
            IconButton { icon: Icons.chevron_right; tip: qsTr("Left image: next (Shift+→)"); onClicked: win.stepLeft(1) }
            Item { width: 8; height: 1 }
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                options: [{ id: "side", label: qsTr("Side by side") }, { id: "slider", label: qsTr("Slider") }]
                value: win.compareLayout
                onPicked: (id) => { win.compareLayout = id; win.driver = viewer; win.syncAfterLoad(viewer2, viewer) }
            }
            Item { width: 8; height: 1 }
            IconButton { icon: Icons.chevron_left; tip: qsTr("Right image: previous (←)"); onClicked: win.stepCompare(-1) }
            IconButton { icon: Icons.chevron_right; tip: qsTr("Right image: next (→)"); onClicked: win.stepCompare(1) }
            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }
            IconButton { icon: Icons.swap_sides; tip: qsTr("Swap sides (X)"); onClicked: win.swapCompare() }
            IconButton {
                icon: win.compareSync ? Icons.link : Icons.unlink
                tip: win.compareSync ? qsTr("Zoom and position linked") : qsTr("Zoom and position separate")
                checked: win.compareSync || win.compareLayout === "slider"
                enabled: win.compareLayout === "side"
                onClicked: { win.compareSync = !win.compareSync; win.driver = viewer; win.syncAfterLoad(viewer2, viewer) }
            }
        }

        // ---- Slideshow controls ----
        Pill {
            id: slideBar
            readonly property bool shown: win.slideshow && win.chromeShown
            anchors.horizontalCenter: parent.horizontalCenter
            y: shown ? parent.height - height - Theme.edge : parent.height + 8
            opacity: shown ? 1 : 0
            visible: opacity > 0
            padding: 6
            spacing: 4
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: slideHover }

            IconButton { icon: Icons.stop; tip: qsTr("Stop (Esc)"); onClicked: win.stopSlideshow() }
            IconButton {
                icon: win.slidePaused ? Icons.play : Icons.pause
                tip: win.slidePaused ? qsTr("Play (Space)") : qsTr("Pause (Space)")
                checked: !win.slidePaused
                onClicked: win.toggleSlidePause()
            }
            Item {
                width: 150; height: 40
                anchors.verticalCenter: parent.verticalCenter
                WavyProgress {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    value: win.slideProgress
                    amplitude: win.slidePaused ? 0 : 3
                    Behavior on amplitude { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
                    NumberAnimation on phase {
                        running: win.slideshow && !win.slidePaused
                        from: 0; to: -2 * Math.PI; duration: 1400; loops: Animation.Infinite
                    }
                }
            }
            ButtonGroup {
                anchors.verticalCenter: parent.verticalCenter
                options: [{ id: 3, label: "3 s" }, { id: 5, label: "5 s" }, { id: 10, label: "10 s" }, { id: 30, label: "30 s" }]
                value: win.slideSeconds
                onPicked: (id) => { win.slideSeconds = id; win.restartSlide() }
            }
            IconButton {
                icon: Icons.shuffle
                tip: win.slideShuffle ? qsTr("Shuffle on") : qsTr("Shuffle off")
                checked: win.slideShuffle
                onClicked: win.slideShuffle = !win.slideShuffle
            }
            Item { width: 2; height: 1 }
        }

        // ---- Toast ----
        Rectangle {
            id: toast
            property string message
            property string actionText
            property var action: null
            // show(message) or show(message, "Undo", function () { ... })
            function show(m, text, fn) {
                message = m
                actionText = text || ""
                action = fn || null
                shown = true
                toastTimer.interval = actionText !== "" ? 6000 : 2600
                toastTimer.restart()
            }
            property bool shown: false
            anchors.horizontalCenter: parent.horizontalCenter
            y: shown ? (win.picking ? parent.height - pickBar.height - Theme.edge : win.reading ? parent.height - textBar.height - Theme.edge : win.gridOpen ? (gridPage.barShown ? parent.height - gridPage.barHeight - Theme.edge : parent.height - Theme.edge)
                        : strip.opacity > 0.5 ? strip.y : bar.opacity > 0.5 ? bar.y : editBar.opacity > 0.5 ? editBar.y
                        : slideBar.opacity > 0.5 ? slideBar.y : cmpBar.opacity > 0.5 ? cmpBar.y : parent.height - Theme.edge) - height - 12
                     : parent.height + 8
            width: toastRow.implicitWidth + (toast.actionText !== "" ? 24 : 40)
            height: 48
            HoverHandler { onHoveredChanged: hovered ? toastTimer.stop() : toastTimer.restart() }
            radius: height / 2
            color: Theme.surfaceHighest
            border.color: Theme.outline
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Row {
                id: toastRow
                anchors.centerIn: parent
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: toast.message
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                }
                TextButton {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: toast.actionText !== ""
                    kind: "text"
                    text: toast.actionText
                    onClicked: {
                        const fn = toast.action
                        toast.shown = false
                        if (fn) fn()
                    }
                }
            }
            Timer { id: toastTimer; interval: 2600; onTriggered: toast.shown = false }
        }

        RatioMenu {
            id: ratioMenu
            anchors.fill: parent
            current: win.cropAspectId === 6 && win.cropRatio
                     ? win.cropRatioLabel : ""
            onPicked: (w, h) => win.setCropRatio(w, h)
            onClosed: root.forceActiveFocus()
        }

        ColourMenu {
            id: colourMenu
            anchors.fill: parent
            recent: win.pickedColours
            onPicked: (c) => { win.ownColor = c; win.chooseMarkColor(c) }
            onClosed: root.forceActiveFocus()
        }

        MoreMenu {
            id: menu
            anchors.fill: parent
            ambientOn: win.ambientOn
            screenName: win.screen ? win.screen.name : ""
            onTriggered: (id, arg) => win.act(id, arg)
        }
    }

    // The panes and pages below are made the first time they are opened: together they are a
    // good part of the interface, and most of the time none of them is needed.
    Loader {
        id: pane
        active: false
        readonly property bool wanted: win.paneOpen
        onWantedChanged: if (wanted) active = true
        width: Math.min(360, Math.max(300, win.width * 0.28))
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: win.paneOpen && !win.adjustOpen && !win.marking && !win.cutting ? win.width - width : win.width
        visible: x < win.width
        Behavior on x { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        sourceComponent: DetailsPane {
            imgW: viewer.current.naturalW
            imgH: viewer.current.naturalH
            onCloseRequested: win.paneWanted = false
            onCopied: (what) => toast.show(qsTr("Copied %1").arg(what.toLowerCase()))
        }
    }

    Loader {
        id: adjustPane
        active: false
        readonly property bool wanted: win.adjustOpen
        onWantedChanged: if (wanted) active = true
        width: Math.min(360, Math.max(300, win.width * 0.26))
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: win.adjustOpen ? win.width - width : win.width
        visible: x < win.width
        Behavior on x { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        sourceComponent: AdjustPane {
            adj: viewer.edit.adj
            path: win.adjustOpen ? ImageList.currentPath : ""
            onAdjusted: (key, value) => win.setAdjust(key, value)
            onReleased: win.endAdjustGesture()
            onResetRequested: win.resetAdjust()
            canPaste: win.copiedAdjust !== null
            onAutoRequested: win.autoAdjust()
            onCopyRequested: win.copyAdjust()
            onPasteRequested: win.pasteAdjust()
            onCloseRequested: win.adjustOpen = false
        }
    }

    Loader {
        id: settingsPage
        anchors.fill: parent
        active: false
        sourceComponent: SettingsPage {
            app: win
            onCloseRequested: { settingsPage.item.open = false; root.forceActiveFocus() }
        }
    }

    Loader {
        id: exportPage
        anchors.fill: parent
        active: false
        sourceComponent: ExportPage {
            app: win
            hasEdits: win.editing && win.dirty
            transparent: win.editing && !!viewer.edit.cut
            srcW: win.editing && win.dirty ? viewer.imgW : viewer.current.naturalW
            srcH: win.editing && win.dirty ? viewer.imgH : viewer.current.naturalH
            onCloseRequested: { exportPage.item.open = false; if (win.gridOpen) gridPage.focusGrid(); else root.forceActiveFocus() }
            copiedAdjust: win.copiedAdjust
            onBatchRequested: (paths, o) => { exportPage.item.closeRequested(); Batch.exportAll(paths, o) }
            onExportRequested: (o) => {
                const e = viewer.edit
                if (o.applyEdits) {
                    o.rotation = e.rot; o.flipH = e.fh; o.flipV = e.fv; o.tilt = e.tilt || 0
                    o.crop = e.crop ? Qt.rect(e.crop.x, e.crop.y, e.crop.width, e.crop.height) : Qt.rect(0, 0, 0, 0)
                    o.adjust = e.adj || {}
                    o.marks = e.marks || []
                    o.cutout = e.cut || {}
                } else {
                    o.rotation = 0; o.flipH = false; o.flipV = false; o.tilt = 0; o.crop = Qt.rect(0, 0, 0, 0); o.adjust = {}; o.marks = []; o.cutout = {}
                }
                Editor.exportImage(o)
            }
        }
    }

    readonly property bool compact: root.width < 980

    PathDialog {
        id: dialog
        title: qsTr("Open image")
        nameFilters: ImageList.nameFilters
        folder: ImageList.folder
        onPicked: (path) => win.openPath(path)
    }

    // ---- Keys ----
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing)); sequences: ["Right", "PgDown", "L"]; onActivated: win.goNext() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing && !win.slideshow)); sequence: "Space"; onActivated: win.goNext() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.slideshow)); sequence: "Space"; onActivated: win.toggleSlidePause() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing)); sequences: ["Left", "Backspace", "PgUp", "H"]; onActivated: win.goPrevious() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing)); sequence: "Home"; onActivated: win.goFirst() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing)); sequence: "End"; onActivated: win.goLast() }
    Shortcut { enabled: !win.overlayOpen && (!win.gridOpen && !win.cropping); sequences: ["+", "=", "Ctrl++", "Ctrl+="]; onActivated: { win.driver = viewer; viewer.zoomBy(1.25, true) } }
    Shortcut { enabled: !win.overlayOpen && (!win.gridOpen && !win.cropping); sequences: ["-", "Ctrl+-"]; onActivated: { win.driver = viewer; viewer.zoomBy(1 / 1.25, true) } }
    Shortcut { enabled: !win.overlayOpen && (!win.gridOpen && !win.cropping); sequences: ["0", "Ctrl+0"]; onActivated: { win.driver = viewer; viewer.setMode("fit", true) } }
    Shortcut { enabled: !win.overlayOpen && (!win.gridOpen && !win.cropping && !win.marking && !win.cutting); sequence: "1"; onActivated: { win.driver = viewer; viewer.actualSize() } }
    Shortcut { enabled: !win.overlayOpen && (!win.gridOpen); sequence: "T"; onActivated: win.cycleBackdrop() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing)); sequence: "S"; onActivated: win.stripWanted = !win.stripWanted }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.editing && !win.slideshow)); sequence: "G"; onActivated: win.gridOpen ? win.closeGrid() : win.openGrid() }
    Shortcut { enabled: !win.overlayOpen && (!win.gridOpen); sequences: ["F", "F11"]; onActivated: win.toggleFullscreen() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing && !win.slideshow && !menu.open && !win.reading && !win.picking)); sequence: "Escape"; onActivated: if (win.fullscreen) win.showNormal() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.slideshow && !menu.open)); sequence: "Escape"; onActivated: win.stopSlideshow() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (menu.open)); sequence: "Escape"; onActivated: menu.close() }
    Shortcut { enabled: !win.overlayOpen; sequences: ["I", "Ctrl+I"]; onActivated: win.paneWanted = !win.paneWanted }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.gridOpen && !win.editing && !win.slideshow)); sequence: "E"; onActivated: win.startEdit() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.editing)); sequence: "F5"; onActivated: win.slideshow ? win.stopSlideshow() : win.startSlideshow() }
    Shortcut { enabled: !win.overlayOpen && (!win.editing && !win.gridOpen); sequence: "A"; onActivated: win.ambientOn = !win.ambientOn }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (!win.editing && !win.gridOpen && !win.slideshow)); sequences: ["Delete"]; onActivated: win.trashCurrent() }
    Shortcut { enabled: !win.overlayOpen && (!win.editing && !win.gridOpen && !win.reading); sequence: "Ctrl+C"; onActivated: win.act("copyImage", "") }
    // Copy text
    Shortcut { enabled: !win.overlayOpen && !win.editing && !win.gridOpen && !win.slideshow && !win.comparing && !menu.open; sequence: "O"; onActivated: win.reading ? win.endReading() : win.startReading() }
    Shortcut { enabled: !win.overlayOpen && win.reading && !menu.open; sequence: "Escape"; onActivated: win.endReading() }
    Shortcut { enabled: !win.overlayOpen && win.reading; sequence: "Ctrl+C"; onActivated: win.copyRead() }
    Shortcut { enabled: !win.overlayOpen && win.reading; sequence: "Ctrl+A"; onActivated: textLayer.selectAll() }
    // Colour picker
    Shortcut { enabled: !win.overlayOpen && !win.editing && !win.gridOpen && !win.slideshow && !win.comparing && !menu.open; sequence: "P"; onActivated: win.togglePicker() }
    Shortcut { enabled: !win.overlayOpen && win.picking && !menu.open; sequence: "Escape"; onActivated: win.togglePicker() }
    // Adjustments from one image to another
    Shortcut { enabled: !win.overlayOpen && win.tools; sequence: "Ctrl+Shift+C"; onActivated: win.copyAdjust() }
    Shortcut { enabled: !win.overlayOpen && win.tools; sequence: "Ctrl+Shift+V"; onActivated: win.pasteAdjust() }
    Shortcut { enabled: !win.overlayOpen && (!win.editing && !win.gridOpen); sequence: "Ctrl+Shift+C"; onActivated: win.act("copyPath", "") }
    // Edit mode
    readonly property bool tools: editing && !cropping && !marking && !cutting
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequences: ["R", "]"]; onActivated: win.rotateBy(90) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequences: ["Shift+R", "["]; onActivated: win.rotateBy(-90) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "H"; onActivated: win.flip(true) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "V"; onActivated: win.flip(false) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "C"; onActivated: win.startCrop() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "A"; onActivated: win.toggleAdjust() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "M"; onActivated: win.startMarkup() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "B"; onActivated: win.startCut() }
    // Removing the background
    readonly property bool cutKeys: win.cutting && !win.overlayOpen
    Shortcut { enabled: win.cutKeys; sequence: "1"; onActivated: win.cutWhole() }
    Shortcut { enabled: win.cutKeys; sequence: "2"; onActivated: win.cutTool = "loop" }
    Shortcut { enabled: win.cutKeys; sequence: "3"; onActivated: win.cutTool = "keep" }
    Shortcut { enabled: win.cutKeys; sequence: "4"; onActivated: win.cutTool = "erase" }
    Shortcut { enabled: win.cutKeys; sequence: "X"; onActivated: win.cutExact = !win.cutExact }
    Shortcut { enabled: win.cutKeys; sequence: "["; onActivated: win.cutBrush = Math.max(1, win.cutBrush - 5) }
    Shortcut { enabled: win.cutKeys; sequence: "]"; onActivated: win.cutBrush = Math.min(100, win.cutBrush + 5) }
    Shortcut { enabled: win.cutKeys && !win.cutBusy; sequence: "Ctrl+Z"; onActivated: win.undo() }
    Shortcut { enabled: win.cutKeys && !win.cutBusy; sequences: ["Ctrl+Shift+Z", "Ctrl+Y"]; onActivated: win.redo() }
    Shortcut { enabled: win.cutKeys; sequence: "Escape"; onActivated: win.cutBusy ? win.cancelCut() : win.endCut() }
    Shortcut { enabled: win.cutKeys && !win.cutBusy; sequences: ["Return", "Enter", "B"]; onActivated: win.endCut() }
    // Markup mode
    readonly property bool markKeys: win.marking && !win.overlayOpen && !colourMenu.open
    Shortcut { enabled: win.markKeys; sequence: "V"; onActivated: win.markTool = "select" }
    Shortcut { enabled: win.markKeys; sequence: "1"; onActivated: win.markTool = "pen" }
    Shortcut { enabled: win.markKeys; sequence: "2"; onActivated: win.markTool = "highlighter" }
    Shortcut { enabled: win.markKeys; sequence: "3"; onActivated: win.markTool = "arrow" }
    Shortcut { enabled: win.markKeys; sequence: "4"; onActivated: win.markTool = "box" }
    Shortcut { enabled: win.markKeys; sequence: "5"; onActivated: win.markTool = "text" }
    Shortcut { enabled: win.markKeys; sequence: "6"; onActivated: win.markTool = "step" }
    Shortcut { enabled: win.markKeys; sequence: "7"; onActivated: win.markTool = "blur" }
    Shortcut { enabled: win.markKeys; sequence: "8"; onActivated: win.markTool = "pixelate" }
    Shortcut { enabled: win.markKeys; sequence: "L"; onActivated: win.markTool = "line" }
    Shortcut { enabled: win.markKeys; sequence: "O"; onActivated: win.markTool = "ellipse" }
    Shortcut { enabled: win.markKeys; sequence: "S"; onActivated: win.markTool = "spotlight" }
    Shortcut { enabled: win.markKeys; sequence: "X"; onActivated: win.nextMarkFill() }
    Shortcut { enabled: colourMenu.open && !colourMenu.typing; sequences: ["Escape", "Return", "Enter"]; onActivated: colourMenu.close() }
    Shortcut { enabled: win.markKeys; sequence: "Ctrl+Z"; onActivated: win.undo() }
    Shortcut { enabled: win.markKeys; sequences: ["Ctrl+Shift+Z", "Ctrl+Y"]; onActivated: win.redo() }
    Shortcut { enabled: win.markKeys; sequence: "Escape"; onActivated: markup.pickedMark ? markup.deselect() : win.endMarkup() }
    Shortcut { enabled: win.markKeys; sequences: ["Return", "Enter", "M"]; onActivated: win.endMarkup() }
    // The picked mark
    readonly property bool pickedKeys: markKeys && markup.pickedMark !== null
    Shortcut { enabled: win.pickedKeys; sequences: ["Delete", "Backspace"]; onActivated: markup.remove() }
    Shortcut { enabled: win.pickedKeys; sequence: "Ctrl+D"; onActivated: markup.duplicate() }
    Shortcut { enabled: win.pickedKeys; sequence: "Left"; onActivated: markup.nudge(-1, 0, false) }
    Shortcut { enabled: win.pickedKeys; sequence: "Right"; onActivated: markup.nudge(1, 0, false) }
    Shortcut { enabled: win.pickedKeys; sequence: "Up"; onActivated: markup.nudge(0, -1, false) }
    Shortcut { enabled: win.pickedKeys; sequence: "Down"; onActivated: markup.nudge(0, 1, false) }
    Shortcut { enabled: win.pickedKeys; sequence: "Shift+Left"; onActivated: markup.nudge(-1, 0, true) }
    Shortcut { enabled: win.pickedKeys; sequence: "Shift+Right"; onActivated: markup.nudge(1, 0, true) }
    Shortcut { enabled: win.pickedKeys; sequence: "Shift+Up"; onActivated: markup.nudge(0, -1, true) }
    Shortcut { enabled: win.pickedKeys; sequence: "Shift+Down"; onActivated: markup.nudge(0, 1, true) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "Ctrl+Z"; onActivated: win.undo() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequences: ["Ctrl+Shift+Z", "Ctrl+Y"]; onActivated: win.redo() }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "Ctrl+S"; onActivated: win.save(false) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "Ctrl+Shift+S"; onActivated: win.save(true) }
    Shortcut { enabled: !win.comparing && (!win.overlayOpen && (win.tools)); sequence: "Escape"; onActivated: win.escapeEdit() }
    Shortcut { enabled: win.cropKeys; sequences: ["Return", "Enter"]; onActivated: win.applyCrop() }
    Shortcut { enabled: win.cropKeys; sequence: "Escape"; onActivated: win.cancelCrop() }
    Shortcut { enabled: win.cropKeys; sequence: "Left"; onActivated: win.tiltTo(cropper.tilt - 0.1) }
    Shortcut { enabled: win.cropKeys; sequence: "Right"; onActivated: win.tiltTo(cropper.tilt + 0.1) }
    Shortcut { enabled: win.cropKeys; sequence: "Shift+Left"; onActivated: win.tiltTo(cropper.tilt - 1) }
    Shortcut { enabled: win.cropKeys; sequence: "Shift+Right"; onActivated: win.tiltTo(cropper.tilt + 1) }
    Shortcut { enabled: ratioMenu.open && !ratioMenu.typing; sequence: "Escape"; onActivated: ratioMenu.close() }
    Shortcut { enabled: !win.overlayOpen; sequences: ["Ctrl+O"]; onActivated: dialog.open() }
    Shortcut { enabled: !win.exportOpen; sequence: "Ctrl+,"; onActivated: win.settingsOpen ? settingsPage.item.closeRequested() : win.openSettings() }
    Shortcut { enabled: win.exportOpen; sequence: "Escape"; onActivated: exportPage.item.closeRequested() }
    Shortcut { enabled: !win.overlayOpen && !win.slideshow && !win.comparing && !win.gridOpen; sequence: "Ctrl+Shift+E"; onActivated: win.openExport() }
    Shortcut { enabled: !win.overlayOpen && !win.editing && !win.gridOpen; sequence: "Ctrl+R"; onActivated: win.quickRotate(90) }
    Shortcut { enabled: !win.overlayOpen && !win.editing && !win.gridOpen; sequence: "Ctrl+Shift+R"; onActivated: win.quickRotate(-90) }
    Shortcut { enabled: win.settingsOpen; sequence: "Escape"; onActivated: settingsPage.item.closeRequested() }
    // Compare
    Shortcut { enabled: !win.overlayOpen && !win.comparing && !win.editing && !win.gridOpen && !win.slideshow; sequence: "K"; onActivated: win.startCompare() }
    Shortcut { enabled: !win.overlayOpen && win.comparing && !menu.open; sequences: ["Escape", "K"]; onActivated: win.stopCompare() }
    Shortcut { enabled: !win.overlayOpen && win.comparing; sequences: ["Right", "Space", "PgDown"]; onActivated: win.stepCompare(1) }
    Shortcut { enabled: !win.overlayOpen && win.comparing; sequences: ["Left", "Backspace", "PgUp"]; onActivated: win.stepCompare(-1) }
    Shortcut { enabled: !win.overlayOpen && win.comparing; sequence: "Shift+Right"; onActivated: win.stepLeft(1) }
    Shortcut { enabled: !win.overlayOpen && win.comparing; sequence: "Shift+Left"; onActivated: win.stepLeft(-1) }
    Shortcut { enabled: !win.overlayOpen && win.comparing; sequence: "X"; onActivated: win.swapCompare() }
    Shortcut { enabled: !win.overlayOpen && win.comparing; sequence: "M"; onActivated: win.compareLayout = win.compareLayout === "side" ? "slider" : "side" }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
}

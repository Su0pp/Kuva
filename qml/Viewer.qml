// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Window
import Kuva

// Shows one image with zoom and pan.
//
// The view is described by an anchor: image point (ax, ay) sits at view point
// (px, py) at zoom `zoom`. Zooming changes only `zoom`, so the point under the
// cursor stays put even while the zoom animates. The image is kept inside the
// view (or centred when smaller) when the position is drawn, not stored.
Item {
    id: view
    clip: true

    // "fit" shrinks large images to fit, "fill" covers the view, "free" is user zoom.
    property string mode: "fit"
    property real zoom: 1
    property real targetZoom: 1
    property real ax: 0
    property real ay: 0
    property real px: 0
    property real py: 0
    property bool animateZoom: false
    property bool animateAnchor: false
    property bool hideCursor: false
    // Settings: how a newly shown image starts ("fit", "fill" or "actual"), whether Fit
    // may enlarge photos smaller than the window, and whether the wheel zooms or steps.
    property string defaultMode: "fit"
    property bool enlargeSmall: false
    property bool wheelZooms: true
    // Wheel steps when wheelZooms is off: -1 previous, 1 next.
    signal wheelStep(int direction)
    // Slideshow: the image slowly drifts closer while it's shown.
    property bool drift: false
    property int driftDuration: 6000
    // Pointer pressed or scrolled on the image (the window uses it to show the chrome).
    signal activity()
    // What shows through transparent pixels: "checker", "dark" or "light".
    property string backdrop: "checker"
    // Largest texture side we hand to the GPU; bigger images are scaled down to fit.
    readonly property int maxTexture: 16384

    Behavior on zoom {
        enabled: view.animateZoom
        NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic }
    }
    Behavior on ax { enabled: view.animateAnchor; NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    Behavior on ay { enabled: view.animateAnchor; NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    Behavior on px { enabled: view.animateAnchor; NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    Behavior on py { enabled: view.animateAnchor; NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }

    property Item current: layerA
    property Item pendingLayer: null

    // Edits shown on the current image (not saved): rotation in degrees clockwise (any
    // multiple of 90, so animations turn the way you pressed), flips in screen axes, and a
    // crop rect in the rotated+flipped image's pixels (null for none). `tilt` straightens: degrees
    // clockwise about the middle, in a frame that keeps its size; the crop hides the corners.
    readonly property var edit: current.edit
    function setEdit(e) { current.edit = e }
    // `adj` holds colour adjustments (exposure, brightness, contrast, saturation, warmth,
    // each -100..100), or null for none.
    // `cut` is null, or { file, marks } for a picture with some of its background gone: the copy
    // src/cutout.h made ("" for none, the whole picture) and brush strokes on it, which keep or
    // erase (see src/markup.h).
    // `marks` is the markup (see src/markup.h), or null for none.
    readonly property var noEdit: ({ rot: 0, fh: false, fv: false, tilt: 0, crop: null, adj: null, marks: null, cut: null })
    // The crop applied on screen right now (none while cropping).
    readonly property var shownCrop: current.crop
    // A brush stroke still being painted, shown on top of the ones in `edit.cut`.
    property var stroke: null
    // Shows what has been removed faintly, to draw around it or brush it back.
    property bool ghost: false
    // Shows the picture without its colour adjustments (hold to compare).
    property bool adjustBypass: false
    // Colours are being picked: clicks belong to the picker.
    property bool picking: false
    // While cropping the whole image is shown, with room around it for the handles.
    property bool cropping: false
    readonly property real inset: cropping ? 88 : 0
    // Two rows of controls sit under the picture while cropping, and while marking it up.
    property bool barsBelow: false
    readonly property real insetBelow: cropping ? 148 : barsBelow ? 140 : 0
    property real roomBelow: insetBelow
    Behavior on roomBelow { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    // The tilt being tried out while cropping, and the marks where it puts them.
    property real cropTilt: 0
    readonly property var shownMarks: cropping && edit.marks && cropTilt !== (edit.tilt || 0)
                                      ? turnMarks(edit.marks, cropTilt - (edit.tilt || 0)) : edit.marks

    // Marks turned about the middle of the picture. Boxes and text stay upright and only move.
    function turnMarks(marks, degrees) {
        if (!marks || degrees === 0) return marks
        const c = Math.cos(degrees * Math.PI / 180), s = Math.sin(degrees * Math.PI / 180)
        const mx = fullW / 2, my = fullH / 2
        const f = (x, y) => [mx + (x - mx) * c - (y - my) * s, my + (x - mx) * s + (y - my) * c]
        return marks.map(m => {
            const n = Object.assign({}, m)
            if (m.points) {
                n.points = []
                for (let i = 0; i < m.points.length; i += 2) n.points.push(...f(m.points[i], m.points[i + 1]))
            } else if (m.x1 !== undefined) {
                [n.x1, n.y1] = f(m.x1, m.y1)
                ;[n.x2, n.y2] = f(m.x2, m.y2)
            } else if (m.w !== undefined) {
                const p = f(m.x + m.w / 2, m.y + m.h / 2)
                const whole = m.type === "blur" || m.type === "pixelate"
                n.x = whole ? Math.round(p[0] - m.w / 2) : p[0] - m.w / 2
                n.y = whole ? Math.round(p[1] - m.h / 2) : p[1] - m.h / 2
            } else {
                [n.x, n.y] = f(m.x, m.y)
            }
            return n
        })
    }

    // Size of the image as shown: after rotation, and after the crop unless cropping.
    readonly property real imgW: current.dispW
    readonly property real imgH: current.dispH
    // Rotated size before the crop.
    readonly property real fullW: current.fullW
    readonly property real fullH: current.fullH
    readonly property bool hasImage: current.displayable && imgW > 0
    readonly property bool failed: current.failed && !current.quickReady
    // Showing a RAW's embedded preview because the RAW itself can't be decoded here.
    readonly property bool previewOnly: current.usePreview && (current.failed || !current.stillUseful)
    // Fetching full-resolution detail of a huge image.
    readonly property bool loadingDetail: current.detailLoading
    readonly property bool loading: pendingLayer !== null

    // Fit never enlarges photos, but vector images are scaled up to fill the view.
    readonly property real fitZoom: imgW > 0 ? Math.min(current.vector || enlargeSmall ? 1e6 : 1, (width - 2 * inset) / imgW, (height - inset - insetBelow) / imgH) : 1
    readonly property real fillZoom: imgW > 0 ? Math.max(width / imgW, height / imgH) : 1
    readonly property real minZoom: Math.min(fitZoom, 0.1)
    readonly property real maxZoom: current.vector ? 400 : 40

    readonly property real contentW: imgW * zoom
    readonly property real contentH: imgH * zoom
    readonly property real contentX: contentW <= width ? (width - contentW) / 2
                                                       : clamp(px - ax * zoom, width - contentW, 0)
    readonly property real contentY: contentH <= height - inset - roomBelow ? (height + inset - roomBelow - contentH) / 2
                                                        : clamp(py - ay * zoom, height - roomBelow - contentH, inset)
    readonly property bool pannable: contentW > width + 0.5 || contentH > height - inset - insetBelow + 0.5

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
    function modeZoom() { return mode === "fill" ? fillZoom : fitZoom }

    // Pin the image point under `p` to `p`, without moving anything.
    function grab(p) {
        animateAnchor = false
        const z = zoom
        ax = (p.x - contentX) / z
        ay = (p.y - contentY) / z
        px = p.x
        py = p.y
    }

    function zoomAt(p, z, animate) {
        z = clamp(z, minZoom, maxZoom)
        grab(p)
        mode = "free"
        animateZoom = animate
        targetZoom = z
        zoom = z
    }

    function zoomBy(factor, animate) {
        zoomAt(Qt.point(width / 2, height / 2), targetZoom * factor, animate)
    }

    function actualSize() {
        zoomAt(Qt.point(width / 2, height / 2), 1, true)
    }

    function setMode(m, animate) {
        if (!hasImage) { mode = m; return }
        grab(Qt.point(width / 2, height / 2))
        mode = m
        const z = modeZoom()
        animateAnchor = animate
        animateZoom = animate
        ax = imgW / 2
        ay = imgH / 2
        targetZoom = z
        zoom = z
    }

    // Snap to the current mode with no animation (resized window), or to the default
    // mode for a newly shown image (`fresh`).
    function resetToMode(fresh) {
        animateZoom = false
        animateAnchor = false
        ax = imgW / 2
        ay = imgH / 2
        px = width / 2
        py = height / 2
        if (fresh)
            mode = defaultMode === "actual" ? "free" : defaultMode
        let z
        if (fresh && defaultMode === "actual")
            z = clamp(1, minZoom, maxZoom)
        else {
            if (mode === "free")
                mode = "fit"
            z = modeZoom()
        }
        targetZoom = z
        zoom = z
    }

    // Compare mode: show the same part of this image as `o` shows of its image, at the
    // same zoom relative to Fit (so images of different sizes line up).
    function syncFrom(o) {
        if (!hasImage || !o.hasImage || o.contentW <= 0)
            return
        animateZoom = false
        animateAnchor = false
        let z
        if (o.mode === "fit" || o.mode === "fill") {
            mode = o.mode
            z = modeZoom()
        } else {
            mode = "free"
            z = clamp(o.zoom / o.fitZoom * fitZoom, minZoom, maxZoom)
        }
        const fx = (o.width / 2 - o.contentX) / o.contentW
        const fy = (o.height / 2 - o.contentY) / o.contentH
        ax = fx * imgW
        ay = fy * imgH
        px = width / 2
        py = height / 2
        targetZoom = z
        zoom = z
    }

    // A small push towards `direction` and back: there is nothing further that way.
    function nudge(direction) {
        if (current) current.nudge(direction)
    }

    onWidthChanged: if (mode !== "free" && hasImage) resetToMode(false)
    onHeightChanged: if (mode !== "free" && hasImage) resetToMode(false)
    onEnlargeSmallChanged: if (mode === "fit" && hasImage) setMode("fit", true)

    // ---- Loading and switching images ----

    property url shownUrl

    // direction: 1 = came from "next", -1 = "previous", 0 = opened
    function show(url, animated, direction, info) {
        if (url.toString() === "") {
            shownUrl = url
            pendingLayer = null
            layerA.clear(); layerB.clear()
            return
        }
        if (url.toString() === shownUrl.toString() && !pendingLayer)
            return
        shownUrl = url
        const back = current === layerA ? layerB : layerA
        back.prepare(url, animated, direction, info || {})
        pendingLayer = back
        tryShow()
    }

    function tryShow() {
        const next = pendingLayer
        // A quick preview counts: the full image fades in over it when it's ready.
        if (!next || !(next.ready || next.failed || next.quickReady))
            return
        pendingLayer = null
        const old = current
        current = next
        resetToMode(true)
        next.enter()
        if (old !== next)
            old.leave(next.direction)
    }

    // One of the two sharp vector renders inside a Layer (inline components can't nest).
    component SharpImage: Image {
        property int slot
        property Item owner
        anchors.fill: parent
        asynchronous: true
        cache: false
        smooth: true
        visible: owner.front === slot && status === Image.Ready && owner.want.width > 0
        function check() {
            if (status === Image.Ready && sourceSize.width === owner.want.width
                    && sourceSize.height === owner.want.height)
                owner.front = slot
        }
        onStatusChanged: check()
    }

    // A full-detail part of a huge image inside a Layer (inline components can't nest).
    component DetailImage: Image {
        property int slot
        property Item owner
        property real k: 1
        property real rx; property real ry; property real rw; property real rh
        x: rx * k; y: ry * k
        width: rw * k; height: rh * k
        asynchronous: true
        cache: false
        smooth: true
        visible: owner.want !== "" && owner.front === slot && status === Image.Ready
        function matches(key) { return status === Image.Ready && source.toString().indexOf("/" + key + "/") >= 0 }
        function check() { if (matches(owner.want)) owner.front = slot }
        onStatusChanged: check()
    }

    // Blur or pixelate markup over part of a layer: the area is copied small and drawn
    // back up, blocky (pixelate) or smooth and softened (blur). Matches Markup::redact().
    component RedactBox: Item {
        id: rb
        property var mark: ({ type: "blur", x: 0, y: 0, w: 1, h: 1, block: 8 })
        property Item owner
        property real k: 1
        readonly property bool blur: mark.type === "blur"
        readonly property int tw: Math.max(1, Math.ceil(mark.w / mark.block))
        readonly property int th: Math.max(1, Math.ceil(mark.h / mark.block))
        x: mark.x * k
        y: mark.y * k
        width: mark.w * k
        height: mark.h * k
        ShaderEffectSource {
            id: copy
            anchors.fill: parent
            sourceItem: rb.owner
            sourceRect: Qt.rect(rb.x, rb.y, rb.width, rb.height)
            textureSize: Qt.size(rb.tw, rb.th)
            smooth: rb.blur
            visible: !rb.blur
        }
        ShaderEffect {
            anchors.fill: parent
            visible: rb.blur
            property variant source: copy
            property size texel: Qt.size(1 / rb.tw, 1 / rb.th)
            fragmentShader: "qrc:/Kuva/blur.frag.qsb"
        }
    }

    // Applies a layer's colour adjustments (shaders/adjust.frag) while it has any.
    component AdjustBox: Item {
        id: box
        property Item content
        readonly property var adj: content && content.edit ? content.edit.adj : null
        width: view.width
        height: view.height
        layer.enabled: adj !== null && adj !== undefined && !view.adjustBypass
        layer.effect: ShaderEffect {
            property variant source
            property real exposure: box.adj ? box.adj.exposure / 100 : 0
            property real brightness: box.adj ? box.adj.brightness / 100 : 0
            property real contrast: box.adj ? box.adj.contrast / 100 : 0
            property real saturation: box.adj ? box.adj.saturation / 100 : 0
            property real warmth: box.adj ? box.adj.warmth / 100 : 0
            property real highlights: box.adj ? (box.adj.highlights || 0) / 100 : 0
            property real shadows: box.adj ? (box.adj.shadows || 0) / 100 : 0
            property real sharpness: box.adj ? (box.adj.sharpness || 0) / 100 : 0
            // sharpnessReach() in src/adjust.cpp, from image pixels to the box's texture.
            readonly property real px: Math.max(1, Math.min(8, Math.max(box.content.fullW, box.content.fullH) / 2500)) * box.content.k
            property vector2d reach: Qt.vector2d(px / Math.max(1, box.width), px / Math.max(1, box.height))
            readonly property bool bent: !!box.adj && (!!box.adj.levels || !!box.adj.curves)
            property real curved: bent ? 1 : 0
            property variant curves: Image {
                visible: false
                cache: false
                source: Curves.table(bent ? box.adj : {})
            }
            fragmentShader: "qrc:/Kuva/adjust.frag.qsb"
        }
    }

    component Layer: Item {
        id: layer
        property url source
        property bool animated: false
        property int direction: 0
        property real shift: 0
        property var info: ({})

        readonly property bool isFront: view.current === layer
        readonly property bool vector: info.vector === true
        readonly property bool alpha: info.alpha === true
        // Size from the file header (EXIF rotation applied); the decoded size may be smaller.
        // RAW without a RAW plugin: Qt's TIFF reader may still "read" the file, giving only the
        // tiny thumbnail in its first IFD. The decoded image counts only if it is at least as
        // big as the camera's embedded preview.
        readonly property bool stillReady: still.status === Image.Ready
        readonly property bool stillUseful: !info.raw || !quickReady
                                            || Math.max(still.implicitWidth, still.implicitHeight) >= 0.9 * Math.max(quick.implicitWidth, quick.implicitHeight)
        readonly property bool usePreview: info.raw === true && quickReady && (!stillReady || !stillUseful)
        readonly property real naturalW: animated ? (info.width > 0 ? info.width : anim.implicitWidth)
                                         : info.raw ? (stillReady && stillUseful ? still.implicitWidth : quickReady ? quick.implicitWidth : info.width || 0)
                                         : info.width > 0 ? info.width : stillReady ? still.implicitWidth : quick.implicitWidth
        readonly property real naturalH: animated ? (info.height > 0 ? info.height : anim.implicitHeight)
                                         : info.raw ? (stillReady && stillUseful ? still.implicitHeight : quickReady ? quick.implicitHeight : info.height || 0)
                                         : info.height > 0 ? info.height : stillReady ? still.implicitHeight : quick.implicitHeight
        // Local path of the file (the url may carry a "?r=N" cache buster).
        readonly property string path: {
            const u = source.toString()
            return u.startsWith("file://") ? decodeURIComponent(u.substring(7).split("?")[0]) : ""
        }
        // Something quick to show while the real image decodes: a RAW's embedded preview,
        // or a cached thumbnail for big JPEGs.
        readonly property string quickSource: {
            if (path === "" || animated || vector) return ""
            if (info.raw) return "image://preview/" + encodeURIComponent(path)
            if ((info.bytes || 0) > 3 * 1024 * 1024 && (info.format === "JPG" || info.format === "JPEG"))
                return "image://thumb/" + encodeURIComponent(path)
            return ""
        }
        readonly property bool quickReady: quick.status === Image.Ready && quick.source.toString() !== ""
        readonly property bool displayable: ready || quickReady
        readonly property bool detailLoading: detail.loading
        onQuickReadyChanged: if (view.pendingLayer === layer) view.tryShow()
        onNaturalWChanged: if (isFront && view.mode !== "free") view.resetToMode(false)
        readonly property bool oversized: !vector && Math.max(info.width || 0, info.height || 0) > view.maxTexture

        property var edit: view.noEdit
        property bool animateEdits: false
        readonly property string cut: edit.cut ? edit.cut.file : ""
        readonly property bool cutShown: !!edit.cut && (cut === "" || cutStill.status === Image.Ready)
        readonly property var strokes: (edit.cut ? edit.cut.marks : []).concat(isFront && view.stroke ? [view.stroke] : [])
        readonly property bool brushed: strokes.length > 0
        // Between the view and the picture's own pixels, through every turn and crop.
        function toOwn(x, y) { const p = flipBox.mapFromItem(view, x, y); return Qt.point(p.x / k, p.y / k) }
        function fromOwn(x, y) { return flipBox.mapToItem(view, x * k, y * k) }
        onCutShownChanged: if (oversized) detail.renew()
        readonly property var redactions: ((isFront ? view.shownMarks : edit.marks) || []).filter(m => m.type === "blur" || m.type === "pixelate")
        readonly property int rot: ((edit.rot % 360) + 360) % 360
        readonly property real tilt: isFront && view.cropping ? view.cropTilt : edit.tilt || 0
        readonly property bool turned: rot % 180 !== 0
        readonly property real fullW: turned ? naturalH : naturalW
        readonly property real fullH: turned ? naturalW : naturalH
        readonly property var crop: edit.crop && !(isFront && view.cropping) ? edit.crop : null
        readonly property real dispW: crop ? crop.width : fullW
        readonly property real dispH: crop ? crop.height : fullH
        // Screen pixels per image pixel. From the layer's own size, so a fading-out layer
        // keeps its look when the view moves on to the next image.
        readonly property real k: dispW > 0 ? width / dispW : 1
        clip: crop !== null
        readonly property int status: animated ? anim.status : still.status
        readonly property bool ready: source.toString() !== "" && status === Image.Ready
        readonly property bool failed: source.toString() !== "" && status === Image.Error

        visible: opacity > 0
        opacity: 0
        property real driftScale: 1
        transform: [
            Translate { x: layer.shift },
            Scale { origin.x: layer.width / 2; origin.y: layer.height / 2; xScale: layer.driftScale; yScale: layer.driftScale }
        ]
        NumberAnimation {
            id: driftAnim
            target: layer; property: "driftScale"
            to: 1.05; duration: view.driftDuration
            easing.type: Easing.InOutSine
        }
        NumberAnimation { id: driftBack; target: layer; property: "driftScale"; to: 1; duration: Theme.slow; easing.type: Easing.OutCubic }
        function nudge(direction) {
            if (enterAnim.running) return
            nudgeAnim.amount = -direction * 28
            nudgeAnim.restart()
        }
        SequentialAnimation {
            id: nudgeAnim
            property real amount: 0
            NumberAnimation { target: layer; property: "shift"; to: nudgeAnim.amount; duration: 120; easing.type: Easing.OutCubic }
            NumberAnimation { target: layer; property: "shift"; to: 0; duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast }
        }
        Connections {
            target: view
            function onDriftChanged() {
                if (!layer.isFront) return
                if (view.drift) { driftBack.stop(); driftAnim.from = layer.driftScale; driftAnim.restart() }
                else { driftAnim.stop(); driftBack.restart() }
            }
        }

        // React to ready/failed (not status) so they are up to date when tryShow reads them.
        onReadyChanged: if (view.pendingLayer === layer) view.tryShow()
        onFailedChanged: if (view.pendingLayer === layer) view.tryShow()

        function prepare(url, isAnimated, dir, imageInfo) {
            leaveAnim.stop()
            enterAnim.stop()
            opacity = 0
            animateEdits = false
            edit = view.noEdit
            direction = dir
            sharp.reset()
            detail.reset()
            // Drop the old picture before settings that depend on the new one (mipmap)
            // change, or Qt warns about changing a texture it no longer has data for.
            source = ""
            info = imageInfo
            animated = isAnimated
            source = url
        }
        function clear() {
            leaveAnim.stop(); enterAnim.stop()
            opacity = 0
            sharp.reset()
            detail.reset()
            source = ""
        }
        function enter() {
            leaveAnim.stop()
            x = Qt.binding(() => view.contentX)
            y = Qt.binding(() => view.contentY)
            width = Qt.binding(() => view.contentW)
            height = Qt.binding(() => view.contentH)
            enterAnim.from = direction * 56
            enterAnim.restart()
            animateEdits = true
            driftBack.stop()
            driftScale = 1
            if (view.drift) { driftAnim.from = 1; driftAnim.restart() }
        }
        function leave(dir) {
            // Freeze where it is while it fades away.
            x = x; y = y; width = width; height = height
            animateEdits = false
            driftAnim.stop()
            leaveAnim.to = -dir * 56
            leaveAnim.restart()
        }

        ParallelAnimation {
            id: enterAnim
            property real from: 0
            NumberAnimation { target: layer; property: "opacity"; from: 0; to: 1; duration: Theme.fast + 50; easing.type: Easing.OutCubic }
            NumberAnimation { target: layer; property: "shift"; from: enterAnim.from; to: 0; duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault }
            NumberAnimation { target: layer; property: "scale"; from: enterAnim.from === 0 ? 0.96 : 1; to: 1; duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault }
        }
        ParallelAnimation {
            id: leaveAnim
            property real to: 0
            NumberAnimation { target: layer; property: "opacity"; to: 0; duration: Theme.fast + 50; easing.type: Easing.OutCubic }
            NumberAnimation { target: layer; property: "shift"; from: 0; to: leaveAnim.to; duration: Theme.medium; easing.type: Easing.OutCubic }
            onFinished: if (!layer.isFront && view.pendingLayer !== layer) { sharp.reset(); detail.reset(); layer.source = "" }
        }

        // The rotated image, shifted for the crop. Order matches the saver: the image is
        // mirrored in its own axes (fh/fv), then rotated; the crop is in rotated pixels.
        Item {
            id: cropShift
            x: -(layer.crop ? layer.crop.x : 0) * layer.k
            y: -(layer.crop ? layer.crop.y : 0) * layer.k
            width: layer.fullW * layer.k
            height: layer.fullH * layer.k

          // The picture without its markup, upright in the rotated image's frame (what the
          // blur and pixelate boxes copy from).
          Item {
            id: geo
            width: parent.width
            height: parent.height
            // (Inside a RedactBox, `layer` means the box's own Item.layer.)
            readonly property real k: layer.k
            readonly property var redactions: layer.redactions
            Item {
              anchors.fill: parent
              rotation: layer.tilt
              Behavior on rotation { enabled: layer.animateEdits && !view.cropping; NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
            Item {
                id: pix
                anchors.centerIn: parent
                width: layer.naturalW * layer.k
                height: layer.naturalH * layer.k
                rotation: layer.edit.rot
                Behavior on rotation { enabled: layer.animateEdits; NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }

              Item {
                id: flipBox
                anchors.fill: parent
                transform: Scale {
                    origin.x: flipBox.width / 2
                    origin.y: flipBox.height / 2
                    xScale: layer.edit.fh ? -1 : 1
                    yScale: layer.edit.fv ? -1 : 1
                    Behavior on xScale { enabled: layer.animateEdits; NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
                    Behavior on yScale { enabled: layer.animateEdits; NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
                }

                // Shows through transparent pixels. Tiles stay screen-sized at any zoom.
                Item {
                    anchors.fill: parent
                    visible: (layer.alpha || layer.cutShown || layer.brushed) && layer.ready
                    Image {
                        anchors.fill: parent
                        visible: view.backdrop === "checker"
                        source: "checker.png"
                        fillMode: Image.Tile
                        smooth: false
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: view.backdrop === "light"
                        color: "#e6e9f5"
                    }
                }

                Image {
                    id: quick
                    anchors.fill: parent
                    source: layer.quickSource
                    sourceSize: layer.info.raw ? undefined : Qt.size(1024, 1024)
                    asynchronous: true
                    cache: false
                    smooth: true
                    visible: !layer.cutShown && (still.status !== Image.Ready || still.opacity < 1 || !layer.stillUseful)
                }
                Image {
                    id: still
                    // Converted from the file's own profile; see src/colours.h.
                    colorSpace.namedColorSpace: ColorSpace.SRgb
                    anchors.fill: parent
                    source: layer.animated ? "" : layer.source
                    asynchronous: true
                    autoTransform: true
                    cache: true
                    smooth: view.zoom < 3 || layer.tilt !== 0
                    antialiasing: layer.tilt !== 0
                    // Fixed per image (info is set before the source): changing it reloads.
                    // Off for huge images: the scaled-down base never needs it.
                    mipmap: !layer.oversized
                    // Fades in over the quick preview; hidden under a sharp vector render,
                    // or its blocky edges show through.
                    opacity: sharp.shown || status !== Image.Ready || !layer.stillUseful ? 0
                           : layer.cutShown || layer.brushed ? (layer.isFront && view.ghost ? 0.22 : 0) : 1
                    Behavior on opacity { enabled: layer.quickReady || (layer.animateEdits && !layer.vector); NumberAnimation { duration: Theme.medium } }
                }
                Image {
                    id: cutStill
                    colorSpace.namedColorSpace: ColorSpace.SRgb
                    anchors.fill: parent
                    source: layer.cut !== "" ? "file://" + layer.cut.split("/").map(encodeURIComponent).join("/") : ""
                    sourceSize: layer.oversized ? still.sourceSize : undefined
                    asynchronous: true
                    cache: false
                    smooth: still.smooth
                    antialiasing: still.antialiasing
                    mipmap: still.mipmap
                    visible: layer.cutShown && layer.cut !== "" && !layer.brushed
                }
                // With brush strokes on it.
                Loader {
                    id: brushed
                    // (Inside the component, `layer` would mean its own Item.layer.)
                    readonly property bool cut: layer.cut !== "" && layer.cutShown
                    readonly property var strokes: layer.strokes
                    readonly property real w: layer.naturalW
                    readonly property real h: layer.naturalH
                    anchors.fill: parent
                    active: layer.brushed
                    sourceComponent: ShaderEffect {
                        property variant original: still
                        property variant cutout: brushed.cut ? cutStill : still
                        property variant strokes: ShaderEffectSource { sourceItem: strokeCanvas; hideSource: true; visible: false }
                        fragmentShader: "qrc:/Kuva/cutbrush.frag.qsb"
                        Canvas {
                            id: strokeCanvas
                            readonly property real f: Math.min(1, 2048 / Math.max(1, brushed.w, brushed.h))
                            readonly property var list: brushed.strokes
                            width: Math.max(1, Math.round(brushed.w * f))
                            height: Math.max(1, Math.round(brushed.h * f))
                            onListChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d")
                                ctx.reset()
                                ctx.clearRect(0, 0, width, height)
                                ctx.scale(width / brushed.w, height / brushed.h)
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"
                                for (const m of list) {
                                    const p = m.points, n = p.length / 2
                                    ctx.strokeStyle = m.type === "keep" ? "#ffffff" : "#000000"
                                    ctx.lineWidth = m.width
                                    ctx.beginPath()
                                    ctx.moveTo(p[0], p[1])
                                    if (n === 1) ctx.lineTo(p[0] + 0.01, p[1])
                                    for (let i = 1; i < n - 1; ++i)
                                        ctx.quadraticCurveTo(p[2 * i], p[2 * i + 1], (p[2 * i] + p[2 * i + 2]) / 2, (p[2 * i + 1] + p[2 * i + 3]) / 2)
                                    if (n > 1) ctx.lineTo(p[2 * n - 2], p[2 * n - 1])
                                    ctx.stroke()
                                }
                            }
                        }
                    }
                }
                // Huge images are decoded at most maxTexture pixels on a side, or the GPU can't hold them.
                Binding {
                    target: still
                    property: "sourceSize"
                    when: layer.oversized
                    value: {
                        const f = view.maxTexture / Math.max(layer.info.width, layer.info.height)
                        return Qt.size(Math.floor(layer.info.width * f), Math.floor(layer.info.height * f))
                    }
                    restoreMode: Binding.RestoreBindingOrValue
                }

                // Huge images: the part on screen at full detail, laid over the scaled-down base.
                // Two images take turns, like the sharp vector renders.
                Item {
                    id: detail
                    anchors.fill: parent
                    visible: !layer.brushed
                    property int front: 0
                    property string want: ""
                    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
                    readonly property bool loading: want !== "" && !(front === 0 ? detailA : detailB).matches(want)

                    function reset() {
                        detailSettle.stop()
                        want = ""
                        detailA.source = ""; detailB.source = ""
                    }
                    // The same part from another file.
                    function renew() { reset(); detailSettle.restart() }
                    function request() {
                        if (!layer.oversized || !layer.isFront || !layer.ready) { want = ""; return }
                        // Screen pixels per image pixel against what the base holds.
                        const base = still.sourceSize.width / layer.naturalW
                        if (layer.k * dpr <= base * 1.05) { want = ""; return }
                        // The visible part, in image pixels, with a margin for panning.
                        const r = flipBox.mapFromItem(view, 0, 0, view.width, view.height)
                        const m = 0.15
                        let x = (r.x - r.width * m) / layer.k, y = (r.y - r.height * m) / layer.k
                        let w = r.width * (1 + 2 * m) / layer.k, h = r.height * (1 + 2 * m) / layer.k
                        x = Math.max(0, Math.floor(x)); y = Math.max(0, Math.floor(y))
                        w = Math.min(layer.naturalW - x, Math.ceil(w)); h = Math.min(layer.naturalH - y, Math.ceil(h))
                        if (w < 2 || h < 2) { want = ""; return }
                        // Output at screen resolution (never more than the pixels there are).
                        const f = Math.min(1, layer.k * dpr, 6144 / Math.max(w, h) )
                        const ow = Math.max(1, Math.round(w * f)), oh = Math.max(1, Math.round(h * f))
                        const key = [x, y, w, h, ow, oh].join(",")
                        if (key === want) return
                        want = key
                        const back = front === 0 ? detailB : detailA
                        back.rx = x; back.ry = y; back.rw = w; back.rh = h
                        back.source = "image://region/" + key + "/" + encodeURIComponent(layer.cutShown && layer.cut !== "" ? layer.cut : layer.path)
                        back.check()
                    }
                    Timer { id: detailSettle; interval: 160; onTriggered: detail.request() }
                    Connections {
                        target: view
                        enabled: layer.oversized && layer.isFront
                        function onZoomChanged() { detailSettle.restart() }
                        function onContentXChanged() { detailSettle.restart() }
                        function onContentYChanged() { detailSettle.restart() }
                        function onWidthChanged() { detailSettle.restart() }
                        function onHeightChanged() { detailSettle.restart() }
                    }
                    Connections {
                        target: layer
                        function onReadyChanged() { if (layer.ready && layer.oversized) detailSettle.restart() }
                        function onIsFrontChanged() { if (layer.oversized) { if (layer.isFront) detailSettle.restart(); else detail.reset() } }
                    }
                    DetailImage { id: detailA; slot: 0; owner: detail; k: layer.k }
                    DetailImage { id: detailB; slot: 1; owner: detail; k: layer.k }
                }

                // Vector images: a second copy rendered at the size on screen, so zooming stays sharp.
                // Two images take turns, so the sharp one only changes once the next size is ready.
                Item {
                    id: sharp
                    anchors.fill: parent
                    property int front: 0
                    property size want: Qt.size(0, 0)
                    readonly property bool shown: want.width > 0 && (sharpA.visible || sharpB.visible)
                    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1

                    function reset() {
                        settle.stop()
                        want = Qt.size(0, 0)
                        sharpA.source = ""; sharpB.source = ""
                    }
                    function request() {
                        if (!layer.vector || !layer.isFront || !layer.ready)
                            return
                        // Render what's visible on screen at device pixels, up to the texture limit.
                        const w = pix.width * dpr, h = pix.height * dpr
                        const base = Math.max(layer.naturalW, layer.naturalH)
                        if (Math.max(w, h) <= base * 1.02) { want = Qt.size(0, 0); return }
                        const f = Math.min(1, 8192 / Math.max(w, h))
                        const size = Qt.size(Math.round(w * f), Math.round(h * f))
                        if (size.width === want.width && size.height === want.height)
                            return
                        want = size
                        const back = front === 0 ? sharpB : sharpA
                        back.sourceSize = size
                        back.source = layer.source
                        back.check() // same request as before: already loaded
                    }
                    Timer {
                        id: settle
                        interval: 140
                        onTriggered: sharp.request()
                    }
                    Connections {
                        target: view
                        enabled: layer.vector && layer.isFront
                        function onContentWChanged() { settle.restart() }
                    }
                    Connections {
                        target: layer
                        function onReadyChanged() { if (layer.ready && layer.vector) settle.restart() }
                        function onIsFrontChanged() { if (layer.isFront && layer.vector) settle.restart() }
                    }

                    SharpImage { id: sharpA; slot: 0; owner: sharp }
                    SharpImage { id: sharpB; slot: 1; owner: sharp }
                }
                AnimatedImage {
                    id: anim
                    anchors.fill: parent
                    source: layer.animated ? layer.source : ""
                    autoTransform: true
                    cache: false
                    playing: layer.visible
                    smooth: view.zoom < 3
                }
              }
            }
            }
          }
            Repeater {
                // Counted, so a box being moved is updated rather than made anew each time.
                model: layer.redactions.length
                delegate: RedactBox {
                    required property int index
                    // (Undefined for a moment while one is taken away.)
                    mark: geo.redactions[index] || ({ type: "blur", x: 0, y: 0, w: 1, h: 1, block: 8 })
                    owner: geo
                    k: geo.k
                }
            }
        }
    }

    // Each layer sits in a box the size of the view. Colour adjustments are applied to the
    // box, so the shader's texture is what's on screen however far the image is zoomed,
    // and a layer fading out keeps its own look.
    AdjustBox { content: layerA; Layer { id: layerA } }
    AdjustBox { content: layerB; Layer { id: layerB } }

    // ---- Input ----

    PinchArea {
        anchors.fill: parent
        property real last: 1
        onPinchStarted: last = 1
        onPinchUpdated: (pinch) => {
            const f = pinch.scale / last
            last = pinch.scale
            view.zoomAt(pinch.center, view.zoom * f, false)
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            enabled: !view.cropping
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            hoverEnabled: true
            cursorShape: view.hideCursor ? Qt.BlankCursor
                       : !view.pannable ? Qt.ArrowCursor
                       : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

            property real lastX: 0
            property real lastY: 0
            property real lastT: 0
            property real vx: 0
            property real vy: 0

            onPressed: (m) => {
                view.activity()
                flingX.stop(); flingY.stop()
                view.grab(Qt.point(m.x, m.y))
                lastX = m.x; lastY = m.y; lastT = Date.now(); vx = 0; vy = 0
            }
            onPositionChanged: (m) => {
                if (!pressed || !view.pannable)
                    return
                view.px = m.x
                view.py = m.y
                // Keep the anchor on what's drawn so dragging back never has a dead zone.
                view.px = view.contentX + view.ax * view.zoom
                view.py = view.contentY + view.ay * view.zoom
                const now = Date.now(), dt = Math.max(1, now - lastT)
                vx = 0.6 * vx + 0.4 * (m.x - lastX) / dt
                vy = 0.6 * vy + 0.4 * (m.y - lastY) / dt
                lastX = m.x; lastY = m.y; lastT = now
            }
            onReleased: {
                if (!view.pannable || Date.now() - lastT > 80)
                    return
                const speed = Math.hypot(vx, vy)
                if (speed < 0.3)
                    return
                flingX.to = view.px + vx * 220
                flingY.to = view.py + vy * 220
                flingX.restart(); flingY.restart()
            }
            onDoubleClicked: (m) => {
                if (view.picking) return  // two quick picks
                if (view.mode !== "fit" || view.targetZoom !== view.fitZoom)
                    view.setMode("fit", true)
                else
                    view.zoomAt(Qt.point(m.x, m.y), view.fitZoom < 1 ? 1 : 2, true)
            }
            property real stepAcc: 0
            property real lastStep: 0
            onWheel: (w) => {
                view.activity()
                const d = w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x
                if (d === 0)
                    return
                if (!view.wheelZooms && !(w.modifiers & Qt.ControlModifier)) {
                    // Step through images: one notch = one image; touchpads add up to a notch,
                    // with a short pause so a single swipe doesn't skip several.
                    stepAcc += d
                    const now = Date.now()
                    if (Math.abs(stepAcc) >= 120 && now - lastStep > 220) {
                        view.wheelStep(stepAcc > 0 ? -1 : 1)
                        lastStep = now
                        stepAcc = 0
                    } else if (Math.abs(stepAcc) >= 120) {
                        stepAcc = 0
                    }
                    return
                }
                // One notch (120) zooms by 25%; touchpads send smaller steps.
                const f = Math.pow(1.25, d / 120)
                view.zoomAt(Qt.point(w.x, w.y), view.targetZoom * f, Math.abs(d) >= 120)
            }
        }
    }

    NumberAnimation {
        id: flingX
        target: view; property: "px"; duration: 450; easing.type: Easing.OutCubic
        onStopped: view.px = view.contentX + view.ax * view.zoom
    }
    NumberAnimation {
        id: flingY
        target: view; property: "py"; duration: 450; easing.type: Easing.OutCubic
        onStopped: view.py = view.contentY + view.ay * view.zoom
    }

    // ---- States ----

    // Loading indicator: a cookie shape morphing into a clover while it spins.
    ExpressiveShape {
        id: spinner
        anchors.centerIn: parent
        width: 56; height: 56
        color: Theme.primary
        lobesA: 8; depthA: 0.09
        lobesB: 4; depthB: 0.16
        property bool want: false
        opacity: want ? 1 : 0
        scale: want ? 1 : 0.6
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }

        SequentialAnimation on morph {
            running: spinner.visible
            loops: Animation.Infinite
            NumberAnimation { to: 1; duration: 650; easing.type: Easing.InOutCubic }
            NumberAnimation { to: 0; duration: 650; easing.type: Easing.InOutCubic }
        }
        NumberAnimation on spin {
            running: spinner.visible
            loops: Animation.Infinite
            from: 0; to: 360; duration: 1600
        }
        Timer {
            interval: 220
            running: view.loading
            onTriggered: spinner.want = true
        }
        Connections {
            target: view
            function onLoadingChanged() { if (!view.loading) spinner.want = false }
        }
    }

    // RAW shown from its embedded preview, and huge-image detail loading.
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 64
        visible: view.previewOnly && !view.loading
        width: previewText.implicitWidth + 28
        height: 30
        radius: 15
        color: Theme.chrome
        border.color: Theme.outlineDim
        Text {
            id: previewText
            anchors.centerIn: parent
            text: qsTr("Camera preview · install kimageformats and libraw for the full RAW")
            color: Theme.textDim
            font.family: Theme.font
            font.pixelSize: Theme.textSmall
        }
    }
    ExpressiveShape {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 18
        width: 26; height: 26
        color: Theme.primary
        lobesA: 8; depthA: 0.09; lobesB: 4; depthB: 0.16
        opacity: view.loadingDetail ? 0.9 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        SequentialAnimation on morph {
            running: view.loadingDetail; loops: Animation.Infinite
            NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutCubic }
            NumberAnimation { to: 0; duration: 600; easing.type: Easing.InOutCubic }
        }
        NumberAnimation on spin { running: view.loadingDetail; loops: Animation.Infinite; from: 0; to: 360; duration: 1500 }
    }

    Column {
        anchors.centerIn: parent
        spacing: 12
        visible: view.failed && !view.loading
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            path: Icons.broken
            size: 48
            color: Theme.textFaint
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Can't open this image")
            color: Theme.textDim
            font.family: Theme.font
            font.pixelSize: Theme.textTitle
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, view.width - 120)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: text !== ""
            text: view.failed ? ImageList.errorFor(view.current.source) : ""
            color: Theme.textMuted
            font.family: Theme.font
            font.pixelSize: Theme.textBody
        }
    }
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Curves and levels, for all colours or one, over the histogram of the tones they change.
// They come after the sliders. See src/curves.h for how they are stored.
Rectangle {
    id: card
    property string path: ""
    property var adj: null
    signal adjusted(string key, var value)
    signal released()

    property bool expanded: String(Settings.value("adjust/curvesOpen", false)) === "true"
    onExpandedChanged: Settings.setValue("adjust/curvesOpen", expanded)
    property string tab: "curve"        // or "levels"
    property string channel: "rgb"      // or "r", "g" or "b"
    readonly property var straight: [[0, 0], [1, 1]]
    readonly property var flat: [0, 1, 1, 0, 1]
    readonly property var points: adj && adj.curves && adj.curves[channel] ? adj.curves[channel] : straight
    readonly property var levels: adj && adj.levels && adj.levels[channel] ? adj.levels[channel] : flat
    readonly property bool changed: !!adj && (!!adj.curves || !!adj.levels)
    // Always red, green and blue: these are the channels, not the theme.
    readonly property var inks: ({ rgb: Theme.text, r: Qt.color("#f7768e"), g: Qt.color("#9ece6a"), b: Qt.color("#7aa2f7") })
    function changedIn(c) { return !!adj && ((!!adj.curves && !!adj.curves[c]) || (!!adj.levels && !!adj.levels[c])) }

    function store(key, value, usual) {
        const all = Object.assign({}, adj && adj[key] ? adj[key] : {})
        if (JSON.stringify(value) === JSON.stringify(usual)) delete all[channel]
        else all[channel] = value
        adjusted(key, Object.keys(all).length > 0 ? all : null)
    }
    function setPoints(p) { store("curves", p, straight) }
    function setLevels(l) { store("levels", l, flat) }
    function resetChannel() {
        if (adj && adj.curves && adj.curves[channel]) setPoints(straight)
        if (adj && adj.levels && adj.levels[channel]) setLevels(flat)
        released()
    }

    // The adjustments up to what is being changed here: a colour's levels, its curve, the
    // levels for all, the curve for all.
    function before() {
        const a = Object.assign({}, adj || {}), l = a.levels || {}, c = a.curves || {}
        delete a.levels
        delete a.curves
        if (channel === "rgb") {
            a.levels = { r: l.r, g: l.g, b: l.b }
            a.curves = { r: c.r, g: c.g, b: c.b }
        }
        if (tab === "curve") a.levels = Object.assign({}, a.levels || {}, { [channel]: l[channel] })
        return a
    }
    property var histogram: []
    function measure() { histogram = expanded && path !== "" ? Curves.histogram(path, before()) : [] }
    function measureSoon() { if (expanded && path !== "") Qt.callLater(measure) }
    onPathChanged: measureSoon()
    onAdjChanged: measureSoon()
    onTabChanged: measureSoon()
    onChannelChanged: measureSoon()
    Connections { target: card; function onExpandedChanged() { card.measureSoon() } }

    height: expanded ? body.y + body.implicitHeight + 16 : 52
    clip: true
    radius: Theme.radiusXL - 8
    color: Theme.surface
    Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }

    // Header: opens and closes the card
    Item {
        width: parent.width
        height: 52
        Rectangle {
            anchors.fill: parent
            radius: card.radius
            color: Theme.text
            opacity: headMouse.pressed ? 0.1 : headMouse.containsMouse ? 0.05 : 0
        }
        Icon {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            path: Icons.curves
            size: 18
            color: card.changed ? Theme.blue : Theme.textDim
        }
        Text {
            x: 42
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Curves and levels")
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textBody
            font.weight: Font.Medium
        }
        Icon {
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            path: Icons.chevron_down
            size: 20
            color: Theme.textDim
            rotation: card.expanded ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Theme.medium } }
        }
        MouseArea {
            id: headMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: card.expanded = !card.expanded
        }
    }

    Column {
        id: body
        x: 16; y: 54
        width: parent.width - 32
        spacing: 12
        visible: card.height > 60

        ButtonGroup {
            options: [{ id: "curve", label: qsTr("Curve") }, { id: "levels", label: qsTr("Levels") }]
            value: card.tab
            onPicked: (id) => card.tab = id
        }

        // Channels, what is under the pointer, reset
        Item {
            width: parent.width
            height: 30
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: ["rgb", "r", "g", "b"]
                    delegate: Item {
                        id: dot
                        required property string modelData
                        readonly property bool chosen: card.channel === modelData
                        width: 28; height: 28
                        Rectangle {
                            anchors.centerIn: parent
                            width: dot.chosen ? 28 : 0; height: width
                            radius: width / 2
                            color: "transparent"
                            border.color: Theme.text
                            border.width: 2
                            Behavior on width { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: dotMouse.pressed ? 14 : 18; height: width
                            radius: dot.chosen ? 6 : width / 2
                            color: card.inks[dot.modelData]
                            Behavior on radius { NumberAnimation { duration: Theme.medium } }
                            // Marks the ones with changes.
                            Rectangle {
                                anchors.centerIn: parent
                                visible: card.changedIn(dot.modelData)
                                width: 6; height: 6; radius: 3
                                color: Theme.bg
                            }
                        }
                        MouseArea {
                            id: dotMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: card.channel = dot.modelData
                        }
                        Tooltip {
                            text: ({ rgb: qsTr("All colours"), r: qsTr("Red"), g: qsTr("Green"), b: qsTr("Blue") })[dot.modelData]
                            shown: dotMouse.containsMouse && !dotMouse.pressed
                        }
                    }
                }
            }
            Text {
                anchors.right: resetButton.left
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    if (card.tab === "levels") {
                        const l = card.levels
                        return Math.round(l[0] * 255) + " · " + l[1].toFixed(2) + " · " + Math.round(l[2] * 255)
                    }
                    const p = plotMouse.held >= 0 ? card.points[plotMouse.held] : null
                    return p ? Math.round(p[0] * 255) + " → " + Math.round(p[1] * 255) : ""
                }
                color: Theme.textDim
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
            IconButton {
                id: resetButton
                anchors.right: parent.right
                anchors.rightMargin: -6
                anchors.verticalCenter: parent.verticalCenter
                size: 32
                iconSize: 18
                icon: Icons.reset
                tip: qsTr("Reset this colour's curve and levels")
                enabled: card.changedIn(card.channel)
                onClicked: card.resetChannel()
            }
        }

        // The plot
        Item {
            id: plot
            width: parent.width
            height: card.tab === "curve" ? Math.round(width * 0.8) : 110
            Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }

            Rectangle { anchors.fill: parent; radius: Theme.radiusSmall; color: Theme.bg }
            Canvas {
                id: canvas
                anchors.fill: parent
                readonly property var histogram: card.histogram
                readonly property var points: card.points
                readonly property var levels: card.levels
                readonly property string what: card.tab + card.channel
                readonly property color ink: card.inks[card.channel]
                onHistogramChanged: requestPaint()
                onPointsChanged: requestPaint()
                onLevelsChanged: requestPaint()
                onWhatChanged: requestPaint()
                onInkChanged: requestPaint()
                onHeightChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    const w = width, h = height
                    ctx.beginPath()
                    ctx.roundedRect(0, 0, w, h, Theme.radiusSmall, Theme.radiusSmall)
                    ctx.clip()
                    const names = ["r", "g", "b"]
                    ctx.globalCompositeOperation = "lighter"
                    for (let c = 0; c < histogram.length; ++c) {
                        if (card.channel !== "rgb" && card.channel !== names[c]) continue
                        const v = histogram[c], n = v.length, k = card.inks[names[c]]
                        ctx.beginPath()
                        ctx.moveTo(0, h)
                        for (let i = 0; i < n; ++i) ctx.lineTo(i * w / (n - 1), h - v[i] * (h - 8))
                        ctx.lineTo(w, h)
                        ctx.closePath()
                        ctx.fillStyle = Qt.rgba(k.r, k.g, k.b, 0.3)
                        ctx.fill()
                    }
                    ctx.globalCompositeOperation = "source-over"
                    ctx.strokeStyle = Theme.outlineDim
                    ctx.lineWidth = 1
                    ctx.beginPath()
                    for (let i = 1; i < 4; ++i) {
                        const x = Math.round(w * i / 4) + 0.5, y = Math.round(h * i / 4) + 0.5
                        ctx.moveTo(x, 0); ctx.lineTo(x, h)
                        if (card.tab === "curve") { ctx.moveTo(0, y); ctx.lineTo(w, y) }
                    }
                    ctx.stroke()
                    if (card.tab === "levels") {
                        // What turns fully black or white is shaded.
                        ctx.fillStyle = Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.7)
                        ctx.fillRect(0, 0, levels[0] * w, h)
                        ctx.fillRect(levels[2] * w, 0, w - levels[2] * w, h)
                        return
                    }
                    ctx.strokeStyle = Theme.outline
                    ctx.setLineDash([3, 4])
                    ctx.beginPath()
                    ctx.moveTo(0, h); ctx.lineTo(w, 0)
                    ctx.stroke()
                    ctx.setLineDash([])
                    const line = Curves.line(points, 161)
                    ctx.beginPath()
                    for (let i = 0; i < line.length; ++i) ctx.lineTo(i * w / (line.length - 1), h - line[i] * h)
                    ctx.strokeStyle = ink
                    ctx.lineWidth = 2.5
                    ctx.lineJoin = "round"
                    ctx.stroke()
                }
            }
            Repeater {
                model: card.tab === "curve" ? card.points.length : 0
                delegate: Rectangle {
                    required property int index
                    readonly property var p: card.points[index] || [0, 0]
                    readonly property bool hot: plotMouse.held === index || (plotMouse.held < 0 && plotMouse.over === index)
                    width: hot ? 16 : 12; height: width
                    radius: width / 2
                    x: p[0] * plot.width - width / 2
                    y: (1 - p[1]) * plot.height - height / 2
                    color: card.inks[card.channel]
                    border.color: Theme.bg
                    border.width: 2
                    Behavior on width { NumberAnimation { duration: Theme.fast } }
                }
            }
            MouseArea {
                id: plotMouse
                // Points at the edges can be caught from outside.
                anchors.fill: parent
                anchors.margins: -10
                enabled: card.tab === "curve"
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: enabled ? (over >= 0 ? Qt.PointingHandCursor : Qt.CrossCursor) : Qt.ArrowCursor
                property int held: -1
                property int over: -1
                property var rest: []       // the points without the one being dragged
                property int place: 0       // where that one goes among them
                property bool end: false    // it is the first or the last, which always stay

                function at(m) { return [(m.x - 10) / plot.width, 1 - (m.y - 10) / plot.height] }
                function near(m) {
                    let best = -1, d = 14
                    for (let i = 0; i < card.points.length; ++i) {
                        const p = card.points[i]
                        const e = Math.hypot(p[0] * plot.width + 10 - m.x, (1 - p[1]) * plot.height + 10 - m.y)
                        if (e < d) { d = e; best = i }
                    }
                    return best
                }
                function unit(v) { return Math.max(0, Math.min(1, v)) }
                function remove(i) {
                    held = -1
                    if (i <= 0 || i >= card.points.length - 1) return
                    card.setPoints(card.points.filter((p, k) => k !== i))
                    over = -1
                }
                function put(m) {
                    const p = at(m)
                    // Dragged well out of the plot: gone, until it comes back.
                    const out = 28 / plot.width
                    if (!end && (p[0] < -out || p[0] > 1 + out || p[1] < -out || p[1] > 1 + out)) {
                        held = -1
                        card.setPoints(rest)
                        return
                    }
                    const lo = place > 0 ? rest[place - 1][0] + 0.015 : 0, hi = place < rest.length ? rest[place][0] - 0.015 : 1
                    const list = rest.slice()
                    list.splice(place, 0, [Math.max(lo, Math.min(hi, unit(p[0]))), unit(p[1])].map(v => Math.round(v * 1000) / 1000))
                    card.setPoints(list)
                    held = place
                }
                onPressed: (m) => {
                    const i = near(m)
                    if (m.button === Qt.RightButton) { remove(i); card.released(); return }
                    if (i >= 0) {
                        held = i
                        place = i
                        end = i === 0 || i === card.points.length - 1
                        rest = card.points.filter((p, k) => k !== i)
                        return
                    }
                    const x = at(m)[0]
                    if (card.points.length >= 14 || x < 0 || x > 1) return
                    rest = card.points.slice()
                    place = rest.filter(p => p[0] < x).length
                    // Room for it between its neighbours?
                    if (place > 0 && place < rest.length && rest[place][0] - rest[place - 1][0] < 0.04) return
                    end = place === 0 || place === rest.length
                    put(m)
                }
                onPositionChanged: (m) => {
                    if (pressed && (held >= 0 || rest.length > 0)) put(m)
                    else over = near(m)
                }
                onExited: over = -1
                onReleased: (m) => { held = -1; rest = []; over = near(m); card.released() }
                onCanceled: { held = -1; rest = []; card.released() }
                onDoubleClicked: (m) => { const i = near(m); rest = []; remove(i); card.released() }
            }
        }

        // Levels: black, middle and white under the histogram
        Handles {
            visible: card.tab === "levels"
            readonly property real span: card.levels[2] - card.levels[0]
            stops: [card.levels[0], card.levels[0] + span * Math.pow(0.5, card.levels[1]), card.levels[2]]
            fills: ["#000000", "#808080", "#ffffff"]
            tips: [qsTr("Black"), qsTr("Middle"), qsTr("White")]
            onMoved: (i, v) => {
                const l = card.levels.slice()
                if (i === 0) l[0] = Math.min(v, l[2] - 0.02)
                else if (i === 2) l[2] = Math.max(v, l[0] + 0.02)
                else {
                    const t = Math.max(0.01, Math.min(0.99, (v - l[0]) / span))
                    l[1] = Math.abs(t - 0.5) < 0.012 ? 1 : Math.round(Math.max(0.15, Math.min(6, Math.log(t) / Math.log(0.5))) * 100) / 100
                }
                card.setLevels(l)
            }
            onReset: (i) => { const l = card.levels.slice(); l[i] = card.flat[i]; card.setLevels(l); card.released() }
        }
        Column {
            visible: card.tab === "levels"
            width: parent.width
            spacing: 6
            Text {
                text: qsTr("Darkest and lightest")
                color: Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
            Rectangle {
                width: parent.width
                height: 12
                radius: 6
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#000000" }
                    GradientStop { position: 1; color: card.channel === "rgb" ? "#ffffff" : card.inks[card.channel] }
                }
            }
            Handles {
                stops: [card.levels[3], card.levels[4]]
                fills: ["#000000", "#ffffff"]
                tips: [qsTr("Darkest"), qsTr("Lightest")]
                onMoved: (i, v) => { const l = card.levels.slice(); l[3 + i] = v; card.setLevels(l) }
                onReset: (i) => { const l = card.levels.slice(); l[3 + i] = card.flat[3 + i]; card.setLevels(l); card.released() }
            }
        }
        TextButton {
            visible: card.tab === "levels"
            kind: "tonal"
            icon: Icons.auto_fix
            text: qsTr("Stretch to full range")
            onClicked: { card.released(); card.setLevels(Curves.autoLevels(card.path, card.before(), card.channel)); card.released() }
        }
        Text {
            visible: card.tab === "curve"
            width: parent.width
            wrapMode: Text.WordWrap
            text: qsTr("Click to add a point. Double-click one, or drag it out, to remove it.")
            color: Theme.textMuted
            font.family: Theme.font
            font.pixelSize: Theme.textSmall
        }
    }

    // A row of pointers to drag along, each a place from 0 to 1. Double-click resets one.
    component Handles: Item {
        id: strip
        property var stops: []
        property var fills: []
        property var tips: []
        signal moved(int index, real value)
        signal reset(int index)
        width: parent ? parent.width : 0
        height: 20
        Repeater {
            model: strip.stops.length
            delegate: Item {
                required property int index
                width: 16; height: 20
                x: strip.stops[index] * strip.width - 8
                scale: stripMouse.held === index ? 1.2 : 1
                transformOrigin: Item.Top
                Behavior on scale { NumberAnimation { duration: Theme.fast } }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 3
                    width: 11; height: 11
                    rotation: 45
                    radius: 2
                    color: Theme.text
                }
                Rectangle {
                    y: 6
                    width: 16; height: 14
                    radius: 5
                    color: Theme.text
                    Rectangle { anchors.fill: parent; anchors.margins: 2; radius: 3; color: strip.fills[index] }
                }
            }
        }
        MouseArea {
            id: stripMouse
            anchors.fill: parent
            anchors.margins: -8
            anchors.topMargin: -2
            preventStealing: true
            hoverEnabled: true
            cursorShape: Qt.SizeHorCursor
            property int held: -1
            property real off: 0
            property real startX: 0
            property bool begun: false
            function near(m) {
                let best = 0, d = 1e9
                for (let i = 0; i < strip.stops.length; ++i) {
                    const e = Math.abs(strip.stops[i] * strip.width + 8 - m.x)
                    // Of two on one spot, the one that can go towards the pointer.
                    if (e < d || (e === d && m.x > strip.stops[i] * strip.width + 8)) { d = e; best = i }
                }
                return best
            }
            onPressed: (m) => { held = near(m); off = strip.stops[held] * strip.width + 8 - m.x; startX = m.x; begun = Math.abs(off) > 10
                                if (begun) { off = 0; put(m) } }
            function put(m) { strip.moved(held, Math.round(Math.max(0, Math.min(1, (m.x + off - 8) / strip.width)) * 1020) / 1020) }
            onPositionChanged: (m) => {
                if (!pressed || held < 0) return
                if (!begun && Math.abs(m.x - startX) < 2) return
                begun = true
                put(m)
            }
            onReleased: { held = -1; card.released() }
            onCanceled: { held = -1; card.released() }
            onDoubleClicked: (m) => { const i = near(m); held = -1; strip.reset(i) }
        }
    }
}

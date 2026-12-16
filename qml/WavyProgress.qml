// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Shapes

// M3 Expressive wavy progress: the filled part is a sine wave, the rest a flat track.
Item {
    id: root
    property real value: 0          // 0..1
    property color color: Theme.primary
    property color trackColor: Theme.outline
    property real amplitude: 3
    property real wavelength: 24
    property real thickness: 4
    property real phase: 0          // animate for a travelling wave
    implicitHeight: amplitude * 2 + thickness + 2

    readonly property real split: width * Math.max(0, Math.min(1, value))
    readonly property real gap: value > 0 && value < 1 ? 6 : 0

    function wave() {
        const pts = []
        const end = Math.max(0, split - gap / 2)
        const mid = height / 2
        for (let x = thickness / 2; x <= end; x += 2)
            pts.push(Qt.point(x, mid + amplitude * Math.sin((x / wavelength) * 2 * Math.PI + phase)))
        if (pts.length < 2)
            pts.push(Qt.point(thickness / 2, mid), Qt.point(thickness / 2 + 0.1, mid))
        return pts
    }

    Shape {
        anchors.fill: parent
        layer.enabled: true
        layer.samples: 4
        ShapePath {
            strokeColor: root.trackColor
            strokeWidth: root.thickness
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            startX: Math.min(root.width - root.thickness / 2, root.split + root.gap / 2 + root.thickness / 2)
            startY: root.height / 2
            PathLine { x: root.width - root.thickness / 2; y: root.height / 2 }
        }
        ShapePath {
            strokeColor: root.color
            strokeWidth: root.thickness
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: "transparent"
            PathPolyline { path: root.wave() }
        }
    }
}

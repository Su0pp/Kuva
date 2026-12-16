// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Window
import Kuva

// Square thumbnail with rounded corners (baked in by the thumbnail provider).
Item {
    id: root
    property string path
    property int radiusPct: 18
    property real side: 64

    implicitWidth: side
    implicitHeight: side
    readonly property bool loaded: img.status === Image.Ready
    readonly property bool failed: img.status === Image.Error

    Rectangle {
        anchors.fill: parent
        radius: width * root.radiusPct / 100
        color: Theme.surfaceHigh
        opacity: root.loaded ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        Icon {
            anchors.centerIn: parent
            path: root.failed ? Icons.broken : Icons.image
            size: Math.min(28, root.side * 0.35)
            color: Theme.textFaint
        }
    }
    Image {
        id: img
        anchors.fill: parent
        asynchronous: true
        cache: true
        smooth: true
        // Request the freedesktop flavour sizes (128/256/512) that cover the on-screen size,
        // so the strip and grid share cache entries with other apps.
        readonly property int want: {
            const px = root.side * Screen.devicePixelRatio
            return px <= 128 ? 128 : px <= 256 ? 256 : 512
        }
        sourceSize: Qt.size(want, want)
        source: root.path !== "" ? "image://thumb/sq" + root.radiusPct + "/" + encodeURIComponent(root.path) + "?" + ImageList.revision : ""
        opacity: root.loaded ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.medium; easing.type: Easing.OutCubic } }
    }
}

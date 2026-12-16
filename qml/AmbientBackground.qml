// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// A soft, blurred glow of the current image behind it. Crossfades between images.
Item {
    id: root
    property string path
    property bool active: true
    property real strength: 0.5

    property int front: 0
    function update() {
        const want = path !== "" && active ? "image://ambient/" + encodeURIComponent(path) + "?" + ImageList.revision : ""
        const shown = front === 0 ? a : b
        if (shown.source.toString() === want && want !== "")
            return
        const back = front === 0 ? b : a
        back.source = want
    }
    onPathChanged: update()
    onActiveChanged: update()
    Component.onCompleted: update()

    component Glow: Image {
        property int slot
        anchors.fill: parent
        anchors.margins: -parent.width * 0.08 // overscan so the soft edge stays off-screen
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        opacity: root.active && root.front === slot && status === Image.Ready ? root.strength : 0
        Behavior on opacity { NumberAnimation { duration: Theme.slow * 2; easing.type: Easing.InOutCubic } }
        onStatusChanged: if (status === Image.Ready) root.front = slot
    }
    Glow { id: a; slot: 0 }
    Glow { id: b; slot: 1 }

    // Darken towards the edges so the chrome and the image stay readable.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            // Eased stops: a plain three-stop gradient leaves a visible crease in the middle.
            GradientStop { position: 0.0; color: Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, 0.55) }
            GradientStop { position: 0.2; color: Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, 0.40) }
            GradientStop { position: 0.4; color: Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, 0.31) }
            GradientStop { position: 0.6; color: Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, 0.33) }
            GradientStop { position: 0.8; color: Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, 0.45) }
            GradientStop { position: 1.0; color: Qt.rgba(Theme.bgDark.r, Theme.bgDark.g, Theme.bgDark.b, 0.65) }
        }
        opacity: root.active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.slow } }
    }
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

// Floating pill-shaped container for chrome over the image.
Rectangle {
    id: root
    default property alias content: row.data
    property alias spacing: row.spacing
    property real padding: 6

    implicitWidth: row.implicitWidth + padding * 2 + (height > 44 ? 4 : 0)
    implicitHeight: Math.max(row.implicitHeight + padding * 2, 36)
    radius: height / 2
    color: Theme.chrome
    border.color: Theme.outlineDim
    border.width: 1

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 2
    }
}

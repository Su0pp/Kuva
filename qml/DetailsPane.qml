// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Details of the current image in cards: file, the shot (camera settings as chips),
// camera, location and more. Click a row to copy its value.
Rectangle {
    id: pane
    property bool open: false
    property real imgW: 0
    property real imgH: 0
    signal closeRequested()
    signal copied(string what)

    color: Theme.bg
    readonly property var d: ImageList.details
    readonly property var info: ImageList.currentInfo

    function has(key) { return d[key] !== undefined && d[key] !== "" }
    function dateText(iso) {
        if (!iso) return ""
        const t = new Date(iso)
        return isNaN(t.getTime()) ? iso : t.toLocaleString(Qt.locale(), "d MMMM yyyy  ·  HH:mm")
    }
    function coord(v, pos, neg) {
        return Math.abs(v).toFixed(5) + "° " + (v >= 0 ? pos : neg)
    }

    // Left edge line
    Rectangle { width: 1; height: parent.height; color: Theme.outlineDim }

    // ---- Small building blocks ----
    component Card: Rectangle {
        default property alias content: col.data
        property string title
        property string icon
        width: parent ? parent.width : 0
        height: col.implicitHeight + 28
        radius: Theme.radiusXL - 8
        color: Theme.surface
        Column {
            id: col
            x: 16; y: 14
            width: parent.width - 32
            spacing: 2
            Row {
                spacing: 8
                bottomPadding: 6
                Icon { path: icon; size: 18; color: Theme.blue; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: title
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                    font.weight: Font.Medium
                }
            }
        }
    }
    component InfoRow: Item {
        id: row
        property string label
        property string value
        property bool link: false
        signal activated()
        visible: value !== ""
        width: parent ? parent.width : 0
        height: Math.max(32, valueText.implicitHeight + 12)
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -8
            anchors.rightMargin: -8
            radius: Theme.radiusSmall + 2
            color: Theme.text
            opacity: rm.pressed ? 0.1 : rm.containsMouse ? 0.05 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
        Text {
            id: labelText
            anchors.verticalCenter: parent.verticalCenter
            width: 104
            text: row.label
            color: Theme.textMuted
            font.family: Theme.font
            font.pixelSize: Theme.textSmall + 1
        }
        Text {
            id: valueText
            anchors.left: labelText.right
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            color: row.link ? Theme.blue : Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textBody - 1
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignRight
            maximumLineCount: 3
            elide: Text.ElideMiddle
        }
        MouseArea {
            id: rm
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (row.link) { row.activated(); return }
                Editor.copyText(row.value)
                pane.copied(row.label)
            }
        }
    }
    // Big value with a small label, in a tonal squircle (aperture, shutter, ISO, focal).
    component Chip: Rectangle {
        property string value
        property string label
        visible: value !== ""
        width: (parent.width - 3 * 6) / 4
        height: 62
        radius: Theme.radiusLarge
        color: Theme.surfaceHigh
        Column {
            anchors.centerIn: parent
            spacing: 2
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: value
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: value.length > 7 ? Theme.textBody - 1 : Theme.textTitle
                font.weight: Font.Medium
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: label
                color: Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall - 1
            }
        }
    }

    // ---- Header ----
    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 64
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Details")
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.textHeadline - 4
            font.weight: Font.Medium
        }
        IconButton {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            icon: Icons.close
            tip: qsTr("Close (I)")
            tipBelow: true
            onClicked: pane.closeRequested()
        }
    }

    Flickable {
        anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
        contentHeight: cards.implicitHeight + 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: cards
            x: 14
            width: parent.width - 28
            spacing: 10

            Card {
                title: qsTr("File")
                icon: Icons.file
                InfoRow { label: qsTr("Name"); value: ImageList.currentName }
                InfoRow { label: qsTr("Size"); value: ImageList.currentSize }
                InfoRow { label: qsTr("Format"); value: pane.info.format ? pane.info.format + (pane.info.vector ? " · " + qsTr("vector") : "") : "" }
                InfoRow {
                    label: qsTr("Dimensions")
                    value: pane.imgW > 0 ? Math.round(pane.imgW) + " × " + Math.round(pane.imgH)
                                           + (pane.info.vector ? "" : "  ·  " + (pane.imgW * pane.imgH / 1e6).toFixed(1) + " MP") : ""
                }
                InfoRow { label: qsTr("Modified"); value: pane.dateText(pane.d.modified) }
                InfoRow {
                    label: qsTr("Folder")
                    value: pane.d.folder || ""
                    link: true
                    onActivated: Qt.openUrlExternally("file://" + pane.d.folder)
                }
            }

            Card {
                visible: pane.has("taken") || pane.has("aperture") || pane.has("exposure") || pane.has("iso") || pane.has("focal")
                title: qsTr("Shot")
                icon: Icons.shutter
                Text {
                    visible: pane.has("taken")
                    width: parent.width
                    bottomPadding: 6
                    text: pane.dateText(pane.d.taken) + (pane.has("takenOffset") ? "  (UTC" + pane.d.takenOffset + ")" : "")
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                    wrapMode: Text.Wrap
                }
                Row {
                    visible: pane.has("aperture") || pane.has("exposure") || pane.has("iso") || pane.has("focal")
                    width: parent.width
                    spacing: 6
                    bottomPadding: 6
                    Chip { value: pane.d.aperture || ""; label: qsTr("Aperture") }
                    Chip { value: (pane.d.exposure || "").replace(" s", ""); label: qsTr("Shutter") }
                    Chip { value: (pane.d.iso || "").replace("ISO ", ""); label: "ISO" }
                    Chip { value: pane.d.focal || ""; label: qsTr("Focal") }
                }
                InfoRow { label: qsTr("35 mm equiv."); value: pane.d.focal35 || "" }
                InfoRow { label: qsTr("Exposure"); value: pane.d.bias || "" }
                InfoRow { label: qsTr("Flash"); value: pane.d.flash || "" }
                InfoRow { label: qsTr("White balance"); value: pane.d.whiteBalance || "" }
            }

            Card {
                visible: pane.has("model") || pane.has("lens") || pane.has("software")
                title: qsTr("Camera")
                icon: Icons.camera
                InfoRow { label: qsTr("Camera"); value: pane.d.model || pane.d.make || "" }
                InfoRow { label: qsTr("Lens"); value: pane.d.lens || "" }
                InfoRow { label: qsTr("Software"); value: pane.d.software || "" }
            }

            Card {
                visible: pane.d.latitude !== undefined
                title: qsTr("Location")
                icon: Icons.map
                InfoRow {
                    label: qsTr("Coordinates")
                    value: pane.d.latitude !== undefined ? pane.coord(pane.d.latitude, "N", "S") + ", " + pane.coord(pane.d.longitude, "E", "W") : ""
                }
                InfoRow { label: qsTr("Altitude"); value: pane.d.altitude || "" }
                Item { width: 1; height: 6 }
                TextButton {
                    kind: "tonal"
                    icon: Icons.open_external
                    text: qsTr("Open in OpenStreetMap")
                    onClicked: Qt.openUrlExternally("https://www.openstreetmap.org/?mlat=" + pane.d.latitude + "&mlon=" + pane.d.longitude
                                                    + "#map=16/" + pane.d.latitude + "/" + pane.d.longitude)
                }
            }

            Card {
                title: qsTr("More")
                icon: Icons.palette
                InfoRow { label: qsTr("Colour space"); value: pane.d.colorSpace || "" }
                InfoRow { label: qsTr("Bit depth"); value: pane.d.depth > 0 ? pane.d.depth + " " + qsTr("bits per pixel") : "" }
                InfoRow { label: qsTr("Transparency"); value: pane.info.alpha === undefined ? "" : pane.info.alpha ? qsTr("Yes") : qsTr("No") }
                InfoRow { label: qsTr("Artist"); value: pane.d.artist || "" }
                InfoRow { label: qsTr("Copyright"); value: pane.d.copyright || "" }
            }
        }
    }
}

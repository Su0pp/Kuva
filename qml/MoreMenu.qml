// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// M3 Expressive menu for the "more" button: rounded card, pill-shaped hover states,
// a second page for picking the wallpaper's monitor. Grows out of its anchor point.
Item {
    id: root
    property bool open: false
    // Bottom-right corner of the card, in this item's coordinates.
    property point anchorPoint: Qt.point(0, 0)
    property bool ambientOn: true
    property string screenName: ""
    signal triggered(string id, string arg)

    property string page: "main"
    readonly property var monitors: open ? Actions.monitors() : []

    function show(p) { anchorPoint = p; page = "main"; open = true }
    function close() { open = false }
    function pick(id, arg) {
        if (id === "wallpaper" && monitors.length > 1) { page = "wallpaper"; return }
        if (id === "back") { page = "main"; return }
        open = false
        root.triggered(id, arg || "")
    }

    visible: card.opacity > 0
    // Click anywhere else to close.
    MouseArea {
        anchors.fill: parent
        enabled: root.open
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
        onWheel: (w) => root.close()
    }
    Keys.onEscapePressed: root.close()

    readonly property var mainItems: [
        { id: "slideshow", icon: Icons.slideshow, text: qsTr("Slideshow"), hint: "F5" },
        { id: "compare", icon: Icons.compare, text: qsTr("Compare"), hint: "K" },
        { id: "wallpaper", icon: Icons.wallpaper, text: qsTr("Set as wallpaper"), hint: "", more: monitors.length > 1 },
        { id: "-" },
        { id: "rotateRight", icon: Icons.rotate_right, text: qsTr("Rotate right"), hint: "Ctrl+R" },
        { id: "rotateLeft", icon: Icons.rotate_left, text: qsTr("Rotate left"), hint: "Ctrl+Shift+R" },
        { id: "export", icon: Icons.export_icon, text: qsTr("Export…"), hint: "Ctrl+Shift+E" },
        { id: "-" },
        { id: "copyImage", icon: Icons.copy_image, text: qsTr("Copy image"), hint: "Ctrl+C" },
        { id: "copyPath", icon: Icons.link, text: qsTr("Copy path"), hint: "Ctrl+Shift+C" },
        { id: "copyText", icon: Icons.text_scan, text: qsTr("Copy text"), hint: "O" },
        { id: "pickColour", icon: Icons.picker, text: qsTr("Pick a colour"), hint: "P" },
        { id: "showFolder", icon: Icons.folder_show, text: qsTr("Show in folder"), hint: "" },
        { id: "-" },
        { id: "ambient", icon: Icons.ambient, text: qsTr("Ambient background"), hint: "A", toggle: true, on: ambientOn },
        { id: "settings", icon: Icons.settings, text: qsTr("Settings"), hint: "Ctrl+," },
        { id: "-" },
        { id: "trash", icon: Icons.trash, text: qsTr("Move to Trash"), hint: "Del", danger: true }
    ]
    readonly property var wallpaperItems: {
        const list = [{ id: "back", icon: Icons.back, text: qsTr("Set as wallpaper"), hint: "", header: true },
                      { id: "-" },
                      { id: "wallpaperOn", arg: "", icon: Icons.monitors, text: qsTr("All monitors"), hint: "" }]
        for (const m of monitors)
            list.push({ id: "wallpaperOn", arg: m, icon: Icons.monitor, text: m,
                        hint: m === screenName ? qsTr("this window") : "" })
        return list
    }

    Rectangle {
        id: card
        width: 268
        height: list.implicitHeight + 12
        x: Math.max(8, root.anchorPoint.x - width)
        y: Math.max(8, root.anchorPoint.y - height)
        radius: Theme.radiusXL - 6
        color: Theme.surfaceHigh
        border.color: Theme.outlineDim
        border.width: 1
        transformOrigin: Item.BottomRight
        opacity: root.open ? 1 : 0
        scale: root.open ? 1 : 0.8
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
        Behavior on height { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        clip: true

        // Swallow clicks on the card itself.
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Column {
            id: list
            x: 6; y: 6
            width: parent.width - 12
            Repeater {
                model: root.page === "main" ? root.mainItems : root.wallpaperItems
                delegate: Loader {
                    required property var modelData
                    width: list.width
                    sourceComponent: modelData.id === "-" ? divider : row
                    property var item: modelData
                }
            }
        }
    }

    Component {
        id: divider
        Item {
            height: 9
            Rectangle { anchors.centerIn: parent; width: parent.width - 24; height: 1; color: Theme.outlineDim }
        }
    }
    Component {
        id: row
        Item {
            id: r
            readonly property var it: parent ? parent.item : ({})
            height: 42
            Rectangle {
                anchors.fill: parent
                radius: rm.pressed ? Theme.radiusSmall : Theme.radiusMedium
                color: r.it.danger ? Theme.red : Theme.text
                opacity: rm.pressed ? 0.14 : rm.containsMouse ? 0.08 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
            }
            Icon {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                path: r.it.icon || ""
                size: 20
                color: r.it.danger ? Theme.red : r.it.header ? Theme.blue : Theme.textDim
            }
            Text {
                x: 44
                anchors.verticalCenter: parent.verticalCenter
                text: r.it.text || ""
                color: r.it.danger ? Theme.red : Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
                font.weight: r.it.header ? Font.Medium : Font.Normal
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                visible: !r.it.toggle && !r.it.more
                text: r.it.hint || ""
                color: Theme.textFaint
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
            Icon {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                visible: r.it.more === true
                path: Icons.chevron_right
                size: 20
                color: Theme.textMuted
            }
            // M3 switch: the handle grows and shows a check when on.
            Rectangle {
                visible: r.it.toggle === true
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 44; height: 26
                radius: 13
                color: r.it.on ? Theme.primary : Theme.surfaceHighest
                border.color: r.it.on ? Theme.primary : Theme.outline
                border.width: 2
                Rectangle {
                    readonly property real d: r.it.on ? 18 : 12
                    width: d; height: d; radius: d / 2
                    anchors.verticalCenter: parent.verticalCenter
                    x: r.it.on ? parent.width - d - 4 : 6
                    color: r.it.on ? Theme.primaryText : Theme.textMuted
                    Icon { anchors.centerIn: parent; visible: r.it.on === true; path: Icons.check; size: 12; color: Theme.primary }
                }
            }
            MouseArea {
                id: rm
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.pick(r.it.id, r.it.arg)
            }
        }
    }
}

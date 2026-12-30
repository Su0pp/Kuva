// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import Kuva

// Export (Ctrl+Shift+E): another format, a smaller size, a quality, and how much metadata
// goes along. Uses the current edits when there are any. Choices are remembered.
// showBatch() does the same for many files at once: they share the choices, and the name
// field becomes what is added to each name.
Item {
    id: page
    property bool open: false
    required property var app
    // Size of the image as it will be exported, before resizing.
    property real srcW: 0
    property real srcH: 0
    property bool hasEdits: false
    // The edits leave see-through parts: PNG is chosen then, without making it the usual one.
    property bool transparent: false
    signal closeRequested()
    signal exportRequested(var options)
    signal batchRequested(var paths, var options)
    property var batch: []
    readonly property bool many: batch.length > 0

    visible: card.opacity > 0

    // Remembered choices
    property string format: String(Settings.value("export/format", "jpeg"))
    property int longest: Number(Settings.value("export/longest", 0))
    property int quality: Number(Settings.value("export/quality", 90))
    property string metadata: String(Settings.value("export/metadata", "nolocation"))
    property bool applyEdits: true
    // Adjustments copied from an image, for all the exported ones; off until asked for.
    property var copiedAdjust: null
    property bool pasteAdjust: false
    property bool customSize: false
    property string folder: ""
    property string baseName: ""
    property string stem: ""
    property bool nameTouched: false
    // Until you type a name: the original's, plus "-export" when it would land on the original.
    function suggestName() {
        if (nameTouched || !open || !current) return
        if (many) {
            baseName = folder === ImageList.folder ? "-export" : ""
            nameField.text = baseName
            return
        }
        const plain = folder + "/" + stem + "." + current.ext
        baseName = plain === ImageList.currentPath ? stem + "-export" : stem
        nameField.text = baseName
    }
    onFormatChanged: suggestName()
    onFolderChanged: suggestName()

    readonly property var formats: Editor.exportFormats()
    readonly property var current: {
        for (const f of formats) if (f.id === format) return f
        return formats.length > 0 ? formats[0] : ({ id: "png", label: "PNG", ext: "png", lossy: false })
    }
    readonly property real scale: longest > 0 && Math.max(srcW, srcH) > longest ? longest / Math.max(srcW, srcH) : 1
    readonly property int outW: Math.round(srcW * scale)
    readonly property int outH: Math.round(srcH * scale)
    readonly property string fileName: baseName + "." + current.ext
    readonly property string target: folder + "/" + fileName
    readonly property bool overwrites: open && !many && Editor.fileExists(target)
    readonly property bool overwritesSource: !many && target === ImageList.currentPath
    readonly property bool nameOk: many ? baseName.indexOf("/") < 0 : baseName.trim() !== "" && !overwritesSource

    function showBatch(paths) {
        if (paths.length === 0) return
        prepare(paths[0], paths)
    }
    function show() { prepare(ImageList.currentPath, []) }
    function prepare(p, paths) {
        batch = paths
        folder = p.substring(0, p.lastIndexOf("/"))
        const name = p.substring(p.lastIndexOf("/") + 1)
        const dot = name.lastIndexOf(".")
        stem = (dot > 0 ? name.substring(0, dot) : name)
        nameTouched = false
        customSize = [0, 3840, 2560, 1920, 1280].indexOf(longest) < 0
        sizeField.text = customSize ? String(longest) : ""
        applyEdits = true
        pasteAdjust = false
        format = transparent && !many ? "png" : String(Settings.value("export/format", "jpeg"))
        open = true
        suggestName()
    }
    function doExport() {
        if (Editor.busy || Batch.busy || !nameOk) return
        if (!transparent || many) Settings.setValue("export/format", format)
        Settings.setValue("export/longest", longest)
        Settings.setValue("export/quality", quality)
        Settings.setValue("export/metadata", metadata)
        if (many) {
            batchRequested(batch, { folder: folder, suffix: baseName, format: current.id, ext: current.ext,
                                    longest: longest, quality: quality, metadata: metadata,
                                    adjust: pasteAdjust && copiedAdjust ? copiedAdjust : {} })
            return
        }
        exportRequested({ path: ImageList.currentPath, target: target, format: current.id,
                          longest: longest, quality: quality, metadata: metadata, applyEdits: applyEdits && hasEdits })
    }

    PathDialog {
        id: folderDialog
        directory: true
        title: qsTr("Export to")
        folder: page.folder
        onPicked: (path) => page.folder = path
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.bgDark
        opacity: page.open ? 0.6 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        MouseArea { anchors.fill: parent; enabled: page.open; acceptedButtons: Qt.AllButtons; onClicked: page.closeRequested(); onWheel: (w) => w.accepted = true }
    }

    component Label: Text {
        color: Theme.textMuted
        font.family: Theme.font
        font.pixelSize: Theme.textSmall + 1
        font.weight: Font.Medium
        topPadding: 14
        bottomPadding: 8
    }
    component Note: Text {
        width: parent ? parent.width : 0
        color: Theme.textMuted
        font.family: Theme.font
        font.pixelSize: Theme.textSmall
        wrapMode: Text.Wrap
        topPadding: 6
    }

    Rectangle {
        id: card
        width: Math.min(640, page.width - 48)
        height: Math.min(page.height - 48, col.implicitHeight + 40)
        anchors.centerIn: parent
        radius: Theme.radiusXL
        color: Theme.bg
        border.color: Theme.outlineDim
        opacity: page.open ? 1 : 0
        scale: page.open ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        Behavior on scale { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Flickable {
            anchors.fill: parent
            anchors.margins: 20
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: col
                width: parent.width

                // Header: thumbnail, title, sizes
                Item {
                    width: parent.width
                    height: 64
                    Thumb {
                        id: thumb
                        anchors.verticalCenter: parent.verticalCenter
                        side: 56
                        radiusPct: 22
                        path: page.open ? (page.many ? page.batch[0] : ImageList.currentPath) : ""
                    }
                    Column {
                        anchors.left: thumb.right
                        anchors.leftMargin: 14
                        anchors.right: closeButton.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: page.many ? (page.batch.length === 1 ? qsTr("Export 1 image") : qsTr("Export %1 images").arg(page.batch.length)) : qsTr("Export")
                            color: Theme.text
                            font.family: Theme.font
                            font.pixelSize: Theme.textHeadline - 2
                            font.weight: Font.Medium
                        }
                        Text {
                            width: parent.width
                            elide: Text.ElideMiddle
                            text: page.many ? page.current.label + (page.longest > 0 ? "  ·  " + qsTr("at most %1 px").arg(page.longest) : "")
                                  : Math.round(page.srcW) + " × " + Math.round(page.srcH)
                                  + (page.scale < 1 ? "  →  " + page.outW + " × " + page.outH : "")
                                  + "  ·  " + page.current.label
                            color: Theme.textMuted
                            font.family: Theme.font
                            font.pixelSize: Theme.textBody
                        }
                    }
                    IconButton {
                        id: closeButton
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        icon: Icons.close
                        tip: qsTr("Close (Esc)")
                        tipBelow: true
                        onClicked: page.closeRequested()
                    }
                }

                Label { text: qsTr("Format") }
                ButtonGroup {
                    options: page.formats.map(f => ({ id: f.id, label: f.label }))
                    value: page.current.id
                    onPicked: (id) => page.format = id
                }

                Label { text: qsTr("Size (longest side)") }
                Row {
                    spacing: 8
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: 0, label: qsTr("Original") }, { id: 3840, label: "3840" }, { id: 2560, label: "2560" },
                                  { id: 1920, label: "1920" }, { id: 1280, label: "1280" }, { id: -1, label: qsTr("Custom") }]
                        value: page.customSize ? -1 : page.longest
                        onPicked: (id) => {
                            if (id === -1) {
                                page.customSize = true
                                sizeField.text = String(page.longest > 0 ? page.longest : page.many ? 1600 : Math.round(Math.max(page.srcW, page.srcH)))
                                page.longest = Number(sizeField.text)
                                sizeField.focusField()
                            } else {
                                page.customSize = false
                                page.longest = id
                            }
                        }
                    }
                }
                TextField {
                    id: sizeField
                    visible: page.customSize
                    width: 160
                    suffix: "px"
                    validator: IntValidator { bottom: 16; top: 65535 }
                    inputMethodHints: Qt.ImhDigitsOnly
                    onEdited: if (acceptableInput()) page.longest = Number(text)
                    function acceptableInput() { return Number(text) >= 16 }
                }
                Item { width: 1; height: page.customSize ? 6 : 0 }

                Label { text: qsTr("Quality"); visible: page.current.lossy }
                Row {
                    visible: page.current.lossy
                    width: parent.width
                    spacing: 16
                    Slider {
                        width: parent.width - qualityText.width - 16
                        from: 40; to: 100; stepSize: 1
                        value: page.quality
                        onMoved: (v) => page.quality = v
                    }
                    Text {
                        id: qualityText
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        horizontalAlignment: Text.AlignRight
                        text: page.quality
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.textTitle
                        font.weight: Font.Medium
                    }
                }

                Label { text: qsTr("Metadata") }
                ButtonGroup {
                    opacity: page.current.id === "jpeg" ? 1 : 0.5
                    options: [{ id: "keep", label: qsTr("Keep all") }, { id: "nolocation", label: qsTr("Remove location") },
                              { id: "none", label: qsTr("Remove all") }]
                    value: page.metadata
                    onPicked: (id) => page.metadata = id
                }
                Note {
                    text: page.current.id === "jpeg"
                          ? (page.metadata === "keep" ? qsTr("Camera details, date and location go along.")
                             : page.metadata === "nolocation" ? qsTr("Camera details and date go along; the GPS location is removed.")
                             : qsTr("No camera details, date or location. The colour profile stays."))
                          : qsTr("%1 files are saved without camera details, date or location.").arg(page.current.label)
                }

                Item {
                    visible: page.hasEdits && !page.many
                    width: parent.width
                    height: 56
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Apply my current edits")
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.textBody + 1
                    }
                    Switch {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        checked: page.applyEdits
                        onToggled: page.applyEdits = !checked
                    }
                }

                Item {
                    visible: page.many && page.copiedAdjust !== null
                    width: parent.width
                    height: 56
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Apply the copied adjustments")
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.textBody + 1
                    }
                    Switch {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        checked: page.pasteAdjust
                        onToggled: page.pasteAdjust = !checked
                    }
                }

                Label { text: page.many ? qsTr("Added to each name") : qsTr("Save as") }
                Row {
                    width: parent.width
                    spacing: 8
                    TextField {
                        id: nameField
                        width: parent.width - folderButton.width - 8
                        suffix: "." + page.current.ext
                        onEdited: { page.baseName = text; page.nameTouched = true }
                        onAccepted: page.doExport()
                    }
                    TextButton {
                        id: folderButton
                        anchors.verticalCenter: parent.verticalCenter
                        kind: "tonal"
                        icon: Icons.folder
                        text: qsTr("Folder…")
                        onClicked: folderDialog.open()
                    }
                }
                Note {
                    text: page.folder.replace(/^\/home\/[^/]+/, "~")
                          + (page.many ? "/" + page.stem + page.baseName + "." + page.current.ext + "  ·  " + qsTr("Existing files are never replaced: a taken name gets a number.")
                             : page.overwritesSource ? "  ·  " + qsTr("That's the original: pick another name or use Replace in edit mode.")
                             : page.overwrites ? "  ·  " + qsTr("A file with this name will be replaced.") : "")
                    color: page.overwritesSource || page.overwrites ? Theme.red : Theme.textMuted
                }

                Item { width: 1; height: 20 }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    TextButton { kind: "text"; text: qsTr("Cancel"); onClicked: page.closeRequested() }
                    TextButton {
                        icon: Icons.save
                        text: qsTr("Export")
                        enabled: page.nameOk && !Editor.busy && !Batch.busy
                        busy: Editor.busy
                        onClicked: page.doExport()
                    }
                }
            }
        }
    }
}

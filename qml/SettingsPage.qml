import QtQuick
import Kuva

// Settings (Ctrl+,): everything applies at once and is remembered; there is no Save.
// A card over a scrim, grouped like Kansio's settings: rows with an icon, a title, a
// short explanation and the control on the right.
Item {
    id: page
    property bool open: false
    required property var app   // the window, which owns the settings
    signal closeRequested()

    visible: card.opacity > 0
    function show() { open = true; flick.contentY = 0 }

    Rectangle {
        anchors.fill: parent
        color: Theme.bgDark
        opacity: page.open ? 0.6 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        MouseArea { anchors.fill: parent; enabled: page.open; acceptedButtons: Qt.AllButtons; onClicked: page.closeRequested(); onWheel: (w) => w.accepted = true }
    }

    // ---- Building blocks ----
    component SectionLabel: Text {
        width: parent ? parent.width : 0
        topPadding: 18
        bottomPadding: 8
        leftPadding: 6
        color: Theme.blue
        font.family: Theme.font
        font.pixelSize: Theme.textSmall + 1
        font.weight: Font.Medium
    }
    // One setting. Rows in a group get rounder outer corners (first/last), like M3 lists.
    component SettingRow: Item {
        id: row
        default property alias control: slot.data
        property string icon
        property string title
        property string subtitle
        property bool first: false
        property bool last: false
        signal clicked()
        width: parent ? parent.width : 0
        height: Math.max(64, texts.implicitHeight + 24)

        Item {
            anchors.fill: parent
            anchors.bottomMargin: row.last ? 0 : 2
            readonly property real big: Theme.radiusXL - 8
            Rectangle {
                anchors.fill: parent
                radius: row.first || row.last ? parent.big : Theme.radiusSmall
                color: Theme.surface
            }
            // Only one end of the group is round: square the inner half back to small corners.
            Rectangle {
                visible: row.first !== row.last
                width: parent.width
                height: parent.height / 2
                y: row.first ? parent.height / 2 : 0
                radius: Theme.radiusSmall
                color: Theme.surface
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusSmall
                color: Theme.text
                opacity: rm.containsMouse ? 0.04 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            }
        }
        MouseArea {
            id: rm
            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.clicked()
        }
        Icon {
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            path: row.icon
            size: 22
            color: Theme.textDim
        }
        Column {
            id: texts
            x: 56
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - slot.width - 28
            spacing: 2
            Text {
                width: parent.width
                text: row.title
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody + 1
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text !== ""
                text: row.subtitle
                color: Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
                wrapMode: Text.Wrap
            }
        }
        Row {
            id: slot
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
        }
    }

    // ---- Card ----
    Rectangle {
        id: card
        width: Math.min(680, page.width - 48)
        height: Math.min(page.height - 48, 760)
        anchors.centerIn: parent
        radius: Theme.radiusXL
        color: Theme.bg
        border.color: Theme.outlineDim
        opacity: page.open ? 1 : 0
        scale: page.open ? 1 : 0.94
        Behavior on opacity { NumberAnimation { duration: Theme.medium } }
        Behavior on scale { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Item {
            id: header
            width: parent.width
            height: 72
            Text {
                x: 28
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Settings")
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textHeadline
                font.weight: Font.Medium
            }
            IconButton {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                icon: Icons.close
                tip: qsTr("Close (Esc)")
                tipBelow: true
                onClicked: page.closeRequested()
            }
        }

        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            contentHeight: col.implicitHeight + 24
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: col
                width: parent.width

                // ------------------------------------------------ Appearance
                SectionLabel { text: qsTr("Appearance"); topPadding: 0 }
                SettingRow {
                    first: true
                    icon: Icons.palette
                    title: qsTr("Colours")
                    subtitle: page.app.colorMode === "tokyonight" ? qsTr("Tokyo Night")
                            : ColorScheme.busy ? qsTr("Reading the wallpaper…")
                            : ColorScheme.fromWallpaper
                              ? qsTr("From %1").arg(ColorScheme.wallpaper !== "" ? ColorScheme.wallpaper.substring(ColorScheme.wallpaper.lastIndexOf("/") + 1) : qsTr("shell-new"))
                              : qsTr("No wallpaper found, so Tokyo Night")
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: page.app.colorMode === "wallpaper" && ColorScheme.fromWallpaper
                        width: 22; height: 22; radius: 11
                        color: ColorScheme.source
                        border.color: Theme.outline
                    }
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: "wallpaper", label: qsTr("Wallpaper") }, { id: "tokyonight", label: qsTr("Tokyo Night") }]
                        value: page.app.colorMode
                        onPicked: (id) => page.app.colorMode = id
                    }
                }
                SettingRow {
                    icon: Icons.ambient
                    title: qsTr("Ambient background")
                    subtitle: qsTr("A soft glow of the image around it · A")
                    onClicked: page.app.ambientOn = !page.app.ambientOn
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.ambientOn; onToggled: page.app.ambientOn = !checked }
                }
                SettingRow {
                    visible: page.app.ambientOn
                    icon: Icons.brightness
                    title: qsTr("Glow strength")
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: "subtle", label: qsTr("Subtle") }, { id: "medium", label: qsTr("Medium") }, { id: "strong", label: qsTr("Strong") }]
                        value: page.app.ambientLevel
                        onPicked: (id) => page.app.ambientLevel = id
                    }
                }
                SettingRow {
                    last: true
                    icon: Icons.checker
                    title: qsTr("Behind transparent images")
                    subtitle: "T"
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: "checker", label: qsTr("Checkerboard") }, { id: "dark", label: qsTr("Dark") }, { id: "light", label: qsTr("Light") }]
                        value: page.app.backdrop
                        onPicked: (id) => page.app.backdrop = id
                    }
                }

                // ------------------------------------------------ Viewing
                SectionLabel { text: qsTr("Viewing") }
                SettingRow {
                    first: true
                    icon: Icons.zoom_start
                    title: qsTr("Open images at")
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: "fit", label: qsTr("Fit") }, { id: "fill", label: qsTr("Fill") }, { id: "actual", label: "100%" }]
                        value: page.app.defaultZoom
                        onPicked: (id) => page.app.defaultZoom = id
                    }
                }
                SettingRow {
                    icon: Icons.enlarge
                    title: qsTr("Enlarge small images to fit")
                    subtitle: qsTr("Otherwise pictures smaller than the window stay at 100%")
                    onClicked: page.app.enlargeSmall = !page.app.enlargeSmall
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.enlargeSmall; onToggled: page.app.enlargeSmall = !checked }
                }
                SettingRow {
                    icon: Icons.mouse
                    title: qsTr("Mouse wheel")
                    subtitle: page.app.wheelZooms ? qsTr("Zooms; the arrows change image") : qsTr("Changes image; Ctrl+wheel zooms")
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: true, label: qsTr("Zoom") }, { id: false, label: qsTr("Next / previous") }]
                        value: page.app.wheelZooms
                        onPicked: (id) => page.app.wheelZooms = id
                    }
                }
                SettingRow {
                    icon: Icons.loop
                    title: qsTr("Loop through the folder")
                    subtitle: qsTr("After the last image comes the first")
                    onClicked: page.app.loopFolder = !page.app.loopFolder
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.loopFolder; onToggled: page.app.loopFolder = !checked }
                }
                SettingRow {
                    last: true
                    icon: Icons.filmstrip
                    title: qsTr("Filmstrip")
                    subtitle: "S"
                    onClicked: page.app.stripWanted = !page.app.stripWanted
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.stripWanted; onToggled: page.app.stripWanted = !checked }
                }

                // ------------------------------------------------ Slideshow
                SectionLabel { text: qsTr("Slideshow") }
                SettingRow {
                    first: true
                    icon: Icons.timer
                    title: qsTr("Each image for")
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: 3, label: "3 s" }, { id: 5, label: "5 s" }, { id: 10, label: "10 s" }, { id: 30, label: "30 s" }]
                        value: page.app.slideSeconds
                        onPicked: (id) => page.app.slideSeconds = id
                    }
                }
                SettingRow {
                    icon: Icons.shuffle
                    title: qsTr("Shuffle")
                    onClicked: page.app.slideShuffle = !page.app.slideShuffle
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.slideShuffle; onToggled: page.app.slideShuffle = !checked }
                }
                SettingRow {
                    last: true
                    icon: Icons.fullscreen_slide
                    title: qsTr("Go fullscreen")
                    subtitle: qsTr("And back when the slideshow stops")
                    onClicked: page.app.slideFullscreen = !page.app.slideFullscreen
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.slideFullscreen; onToggled: page.app.slideFullscreen = !checked }
                }

                // ------------------------------------------------ Editing
                SectionLabel { text: qsTr("Editing") }
                SettingRow {
                    first: true
                    icon: Icons.quality
                    title: qsTr("Save quality")
                    subtitle: qsTr("JPEG, WebP and AVIF")
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: 85, label: "85" }, { id: 90, label: "90" }, { id: 95, label: "95" }, { id: 100, label: "100" }]
                        value: page.app.saveQuality
                        onPicked: (id) => page.app.saveQuality = id
                    }
                }
                SettingRow {
                    last: true
                    icon: Icons.shield
                    title: qsTr("Ask before replacing the original")
                    subtitle: qsTr("Replace has to be pressed twice")
                    onClicked: page.app.askReplace = !page.app.askReplace
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.askReplace; onToggled: page.app.askReplace = !checked }
                }

                // ------------------------------------------------ Files
                SectionLabel { text: qsTr("Files") }
                SettingRow {
                    first: true
                    icon: Icons.sort
                    title: qsTr("Sort by")
                    subtitle: ImageList.sortAscending ? qsTr("Ascending") : qsTr("Descending")
                    ButtonGroup {
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ id: 0, label: qsTr("Name") }, { id: 1, label: qsTr("Size") }, { id: 2, label: qsTr("Date") }, { id: 3, label: qsTr("Type") }]
                        value: ImageList.sortKey
                        onPicked: (id) => ImageList.sortKey = id
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: ImageList.sortAscending ? Icons.sort_asc : Icons.sort_desc
                        onClicked: ImageList.sortAscending = !ImageList.sortAscending
                    }
                }
                SettingRow {
                    last: true
                    icon: Icons.eye
                    title: qsTr("Show hidden images")
                    subtitle: qsTr("Names starting with a dot")
                    onClicked: page.app.showHidden = !page.app.showHidden
                    Switch { anchors.verticalCenter: parent.verticalCenter; checked: page.app.showHidden; onToggled: page.app.showHidden = !checked }
                }

                // ------------------------------------------------ About
                Item { width: 1; height: 22 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    ExpressiveShape {
                        width: 28; height: 28
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.primaryContainer
                        lobesA: 9; depthA: 0.08
                        Icon { anchors.centerIn: parent; path: Icons.image; size: 16; color: Theme.primaryContainerText }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Kuva " + Qt.application.version
                        color: Theme.textMuted
                        font.family: Theme.font
                        font.pixelSize: Theme.textSmall + 1
                    }
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Window
import QtQuick.Dialogs
import Kuva

Window {
    id: win
    width: 1200
    height: 800
    minimumWidth: 480
    minimumHeight: 360
    visible: true
    color: Theme.bgDark
    title: ImageList.currentName !== "" ? ImageList.currentName + " — Kuva" : "Kuva"

    readonly property bool fullscreen: visibility === Window.FullScreen
    readonly property bool haveImage: ImageList.count > 0

    // ---- Navigation ----

    property int navDirection: 0
    function goNext() { navDirection = 1; ImageList.next() }
    function goPrevious() { navDirection = -1; ImageList.previous() }
    function goFirst() { navDirection = -1; ImageList.first() }
    function goLast() { navDirection = 1; ImageList.last() }
    function openPath(p) {
        navDirection = 0
        if (!ImageList.open(p))
            toast.show(qsTr("Nothing to show there"))
    }
    // Background behind transparent images, remembered between runs.
    property string backdrop: Settings.value("view/backdrop", "checker")
    onBackdropChanged: Settings.setValue("view/backdrop", backdrop)
    function cycleBackdrop() {
        const order = ["checker", "dark", "light"]
        const names = { checker: qsTr("checkerboard"), dark: qsTr("dark"), light: qsTr("light") }
        backdrop = order[(order.indexOf(backdrop) + 1) % order.length]
        toast.show(qsTr("Transparency: %1").arg(names[backdrop]))
    }
    function toggleFullscreen() {
        if (fullscreen) win.showNormal(); else win.showFullScreen()
    }

    Connections {
        target: ImageList
        function onCurrentChanged() {
            viewer.show(ImageList.currentUrl, ImageList.currentAnimated, win.navDirection, ImageList.currentInfo)
            win.navDirection = 0
        }
    }
    Component.onCompleted: if (ImageList.count > 0)
        viewer.show(ImageList.currentUrl, ImageList.currentAnimated, 0, ImageList.currentInfo)

    // Warm the cache for the neighbours so stepping through is instant.
    Image { visible: false; asynchronous: true; autoTransform: true; source: ImageList.count > 1 ? ImageList.urlAt(1) : "" }
    Image { visible: false; asynchronous: true; autoTransform: true; source: ImageList.count > 2 ? ImageList.urlAt(-1) : "" }

    // ---- Chrome visibility ----

    property bool pointerActive: true
    readonly property bool chromeShown: !haveImage || pointerActive || topHover.hovered || barHover.hovered
                                        || prevButton.hovered || nextButton.hovered
    function poke() { pointerActive = true; idle.restart() }
    Timer { id: idle; interval: 2200; onTriggered: win.pointerActive = false }

    Item {
        id: root
        anchors.fill: parent
        focus: true

        // Qt re-sends hover events whenever the scene changes, so only real movement counts.
        HoverHandler {
            property point last: Qt.point(-1, -1)
            onPointChanged: {
                const p = point.position
                if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) < 2)
                    return
                last = p
                win.poke()
            }
        }
        TapHandler { acceptedButtons: Qt.AllButtons; gesturePolicy: TapHandler.DragThreshold; grabPermissions: PointerHandler.TakeOverForbidden; onPressedChanged: win.poke() }

        Viewer {
            id: viewer
            anchors.fill: parent
            visible: win.haveImage
            hideCursor: win.fullscreen && !win.chromeShown
            backdrop: win.backdrop
        }

        EmptyState {
            anchors.fill: parent
            visible: !win.haveImage
            dropping: drop.containsDrag
            onOpenRequested: dialog.open()
        }

        DropArea {
            id: drop
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: (d) => { if (d.hasUrls) win.openPath(d.urls[0].toString()) }
        }

        // ---- Top: file name and details ----
        Pill {
            id: topPill
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.chromeShown && win.haveImage ? Theme.edge : -height - 8
            opacity: win.chromeShown && win.haveImage ? 1 : 0
            padding: 10
            spacing: 10
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: topHover }

            Item { width: 6; height: 1 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: ImageList.currentName
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
                font.weight: Font.Medium
                elide: Text.ElideMiddle
                width: Math.min(implicitWidth, win.width * 0.45)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                text: {
                    const parts = []
                    if (viewer.hasImage)
                        parts.push(Math.round(viewer.imgW) + " × " + Math.round(viewer.imgH))
                    if (ImageList.currentInfo.format)
                        parts.push(ImageList.currentInfo.format + (ImageList.currentInfo.vector ? " " + qsTr("vector") : ""))
                    if (ImageList.currentSize !== "")
                        parts.push(ImageList.currentSize)
                    return parts.join("  ·  ")
                }
                color: Theme.textMuted
                font.family: Theme.font
                font.pixelSize: Theme.textSmall
            }
            Item { width: 6; height: 1 }
        }

        // ---- Side arrows ----
        component SideButton: Item {
            id: side
            property string icon
            property bool atLeft: true
            property alias hovered: hh.hovered
            signal clicked()
            width: 56; height: 56
            anchors.verticalCenter: parent.verticalCenter
            readonly property bool shown: win.chromeShown && ImageList.count > 1
            x: atLeft ? (shown ? Theme.edge : -width - 8)
                      : (shown ? parent.width - width - Theme.edge : parent.width + 8)
            opacity: shown ? 1 : 0
            Behavior on x { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: hh }
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Theme.chrome
                border.color: Theme.outlineDim
                border.width: 1
            }
            IconButton {
                anchors.centerIn: parent
                size: 54
                iconSize: 28
                icon: side.icon
                onClicked: side.clicked()
            }
        }
        SideButton {
            id: prevButton
            icon: Icons.chevron_left
            atLeft: true
            onClicked: win.goPrevious()
        }
        SideButton {
            id: nextButton
            icon: Icons.chevron_right
            atLeft: false
            onClicked: win.goNext()
        }

        // ---- Bottom toolbar ----
        component Divider: Rectangle {
            width: 1; height: 22
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            color: Theme.outline
        }

        Pill {
            id: bar
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.chromeShown && win.haveImage ? parent.height - height - Theme.edge : parent.height + 8
            opacity: win.chromeShown && win.haveImage ? 1 : 0
            padding: 6
            spacing: 2
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Behavior on opacity { NumberAnimation { duration: Theme.medium } }
            HoverHandler { id: barHover }

            IconButton { icon: Icons.chevron_left; tip: qsTr("Previous (←)"); enabled: ImageList.count > 1; onClicked: win.goPrevious() }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(64, implicitWidth + 12)
                horizontalAlignment: Text.AlignHCenter
                text: (ImageList.currentIndex + 1) + " / " + ImageList.count
                color: Theme.textDim
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            IconButton { icon: Icons.chevron_right; tip: qsTr("Next (→)"); enabled: ImageList.count > 1; onClicked: win.goNext() }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton { icon: Icons.zoom_out; tip: qsTr("Zoom out (−)"); enabled: viewer.hasImage; onClicked: viewer.zoomBy(1 / 1.25, true) }
            Item {
                width: 64; height: 40
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: 32
                    radius: zoomMouse.pressed ? Theme.radiusSmall : height / 2
                    color: Theme.text
                    opacity: zoomMouse.pressed ? 0.14 : zoomMouse.containsMouse ? 0.08 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    Behavior on radius { NumberAnimation { duration: Theme.medium; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springFast } }
                }
                Text {
                    anchors.centerIn: parent
                    text: Math.round(viewer.targetZoom * 100) + "%"
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.textBody
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: zoomMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (viewer.mode === "free" && Math.abs(viewer.targetZoom - 1) < 0.001) viewer.setMode("fit", true)
                               else viewer.actualSize()
                }
                Tooltip { text: qsTr("Toggle 100% (1)"); shown: zoomMouse.containsMouse && !zoomMouse.pressed }
            }
            IconButton { icon: Icons.zoom_in; tip: qsTr("Zoom in (+)"); enabled: viewer.hasImage; onClicked: viewer.zoomBy(1.25, true) }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton {
                icon: Icons.fit; tip: qsTr("Fit (0)")
                checked: viewer.mode === "fit"
                onClicked: viewer.setMode("fit", true)
            }
            IconButton {
                icon: Icons.fill; tip: qsTr("Fill")
                checked: viewer.mode === "fill"
                onClicked: viewer.setMode("fill", true)
            }
            IconButton {
                icon: Icons.actual; tip: qsTr("Actual size (1)")
                checked: viewer.mode === "free" && Math.abs(viewer.targetZoom - 1) < 0.001
                onClicked: viewer.actualSize()
            }

            Item { width: 6; height: 1 }
            Divider {}
            Item { width: 6; height: 1 }

            IconButton { icon: Icons.open; tip: qsTr("Open (Ctrl+O)"); onClicked: dialog.open() }
            IconButton {
                icon: win.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen
                tip: win.fullscreen ? qsTr("Leave fullscreen (F)") : qsTr("Fullscreen (F)")
                onClicked: win.toggleFullscreen()
            }
        }

        // ---- Toast ----
        Rectangle {
            id: toast
            property string message
            function show(m) { message = m; shown = true; toastTimer.restart() }
            property bool shown: false
            anchors.horizontalCenter: parent.horizontalCenter
            y: shown ? parent.height - height - Theme.edge - (bar.opacity > 0 ? bar.height + 12 : 0) : parent.height + 8
            width: toastText.implicitWidth + 40
            height: 44
            radius: height / 2
            color: Theme.surfaceHighest
            border.color: Theme.outline
            Behavior on y { NumberAnimation { duration: Theme.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.springDefault } }
            Text {
                id: toastText
                anchors.centerIn: parent
                text: toast.message
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.textBody
            }
            Timer { id: toastTimer; interval: 2600; onTriggered: toast.shown = false }
        }
    }

    FileDialog {
        id: dialog
        title: qsTr("Open image")
        nameFilters: ImageList.nameFilters
        currentFolder: ImageList.folder !== "" ? "file://" + ImageList.folder : ""
        onAccepted: win.openPath(selectedFile.toString())
    }

    // ---- Keys ----
    Shortcut { sequences: ["Right", "Space", "PgDown", "L"]; onActivated: win.goNext() }
    Shortcut { sequences: ["Left", "Backspace", "PgUp", "H"]; onActivated: win.goPrevious() }
    Shortcut { sequence: "Home"; onActivated: win.goFirst() }
    Shortcut { sequence: "End"; onActivated: win.goLast() }
    Shortcut { sequences: ["+", "=", "Ctrl++", "Ctrl+="]; onActivated: viewer.zoomBy(1.25, true) }
    Shortcut { sequences: ["-", "Ctrl+-"]; onActivated: viewer.zoomBy(1 / 1.25, true) }
    Shortcut { sequences: ["0", "Ctrl+0"]; onActivated: viewer.setMode("fit", true) }
    Shortcut { sequence: "1"; onActivated: viewer.actualSize() }
    Shortcut { sequence: "T"; onActivated: win.cycleBackdrop() }
    Shortcut { sequences: ["F", "F11"]; onActivated: win.toggleFullscreen() }
    Shortcut { sequence: "Escape"; onActivated: if (win.fullscreen) win.showNormal() }
    Shortcut { sequences: ["Ctrl+O"]; onActivated: dialog.open() }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
}

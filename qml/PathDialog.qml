// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Dialogs
import Kuva

// Asks for a file or a folder with the system's file picker, or Qt's own where there is none.
// Paths are plain ones, not URLs.
Item {
    id: dialog
    property string title: ""
    property string folder: ""
    property bool directory: false
    property var nameFilters: []
    signal picked(string path)

    function open() { system.open(Window.window, title, folder, directory, nameFilters) }

    SystemPicker {
        id: system
        onPicked: (path) => dialog.picked(path)
        onUnavailable: {
            fallback.sourceComponent = dialog.directory ? folderDialog : fileDialog
            fallback.item.currentFolder = system.toUrl(dialog.folder)
            fallback.item.open()
        }
    }

    Loader { id: fallback }
    Component {
        id: fileDialog
        FileDialog {
            title: dialog.title
            nameFilters: dialog.nameFilters
            onAccepted: dialog.picked(system.toPath(selectedFile))
        }
    }
    Component {
        id: folderDialog
        FolderDialog {
            title: dialog.title
            onAccepted: dialog.picked(system.toPath(selectedFolder))
        }
    }
}

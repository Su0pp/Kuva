// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

pragma Singleton
import QtQuick

// Tokyo Night colours with Material 3 Expressive shapes and motion.
// Colour names avoid the `on` + capital prefix, which QML reads as a signal handler.
QtObject {
    // Colours from ColorScheme (C++): Tokyo Night, or turned towards the wallpaper.
    // Main binds this; any name missing falls back to the Tokyo Night value here.
    property var pal: ({})

    // Surfaces, darkest to lightest
    readonly property color bgDark: pal.bgDark ?? "#16161e"
    readonly property color bg: pal.bg ?? "#1a1b26"
    readonly property color surface: pal.surface ?? "#1f2335"
    readonly property color surfaceHigh: pal.surfaceHigh ?? "#24283b"
    readonly property color surfaceHighest: pal.surfaceHighest ?? "#292e42"
    readonly property color outline: pal.outline ?? "#3b4261"
    readonly property color outlineDim: pal.outlineDim ?? "#2a2f45"

    // Text
    readonly property color text: pal.text ?? "#c0caf5"
    readonly property color textDim: pal.textDim ?? "#a9b1d6"
    readonly property color textMuted: pal.textMuted ?? "#737aa2"
    readonly property color textFaint: pal.textFaint ?? "#565f89"

    // Accents
    readonly property color blue: pal.blue ?? "#7aa2f7"
    readonly property color cyan: pal.cyan ?? "#7dcfff"
    readonly property color purple: pal.purple ?? "#bb9af7"
    readonly property color magenta: pal.magenta ?? "#ff007c"
    readonly property color green: pal.green ?? "#9ece6a"
    readonly property color yellow: pal.yellow ?? "#e0af68"
    readonly property color orange: pal.orange ?? "#ff9e64"
    readonly property color red: pal.red ?? "#f7768e"

    readonly property color primary: blue
    readonly property color primaryText: pal.primaryText ?? "#16161e"
    readonly property color primaryContainer: pal.primaryContainer ?? "#2f3f6b"
    readonly property color primaryContainerText: pal.primaryContainerText ?? "#c8d8ff"
    readonly property color secondaryContainer: pal.secondaryContainer ?? "#3a3360"
    readonly property color secondaryContainerText: pal.secondaryContainerText ?? "#e3d4ff"

    // Translucent surface for chrome floating over the image
    readonly property color chrome: Qt.rgba(surface.r, surface.g, surface.b, 0.88)

    // Type
    readonly property string font: "Google Sans"
    readonly property int textSmall: 12
    readonly property int textBody: 14
    readonly property int textTitle: 16
    readonly property int textHeadline: 24

    // Shape (M3 Expressive corner scale)
    readonly property int radiusSmall: 8
    readonly property int radiusMedium: 12
    readonly property int radiusLarge: 16
    readonly property int radiusXL: 28
    readonly property int radiusXXL: 48

    // Spacing
    readonly property int gap: 8
    readonly property int pad: 16
    readonly property int edge: 20

    // Motion: expressive springs approximated with overshooting curves
    readonly property int fast: 150
    readonly property int medium: 300
    readonly property int slow: 500
    readonly property var springFast: [0.42, 1.67, 0.21, 0.9, 1, 1]      // spatial, small items
    readonly property var springDefault: [0.38, 1.21, 0.22, 1.0, 1, 1]   // spatial, panels
    readonly property var emphasized: [0.2, 0.0, 0.0, 1.0, 1, 1]         // effects (opacity, colour)
}

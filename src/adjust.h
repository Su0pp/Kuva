// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "curves.h"

#include <QImage>
#include <QVariantMap>

// Colour adjustments, each from -1 to 1 (0 leaves the image alone). The viewer shows
// them live with shaders/adjust.frag; this applies the same maths when saving.
struct Adjustments
{
    float exposure = 0;
    float brightness = 0;
    float contrast = 0;
    float saturation = 0;
    float warmth = 0;
    float highlights = 0;
    float shadows = 0;
    float sharpness = 0;
    ToneCurves curves;  // levels and curves, after everything else

    // From the viewer's edit (values -100..100); missing keys count as 0.
    static Adjustments fromMap(const QVariantMap &map);
    bool isIdentity() const;
};

// Returns the adjusted image, 8 or 16 bits per channel like the input, alpha kept.
// `longest` is the longest side before cropping, which sharpness goes by (0: the image's own).
QImage applyAdjustments(const QImage &image, const Adjustments &a, int longest = 0);

// How far apart sharpness looks, in image pixels. The same in Viewer.qml.
float sharpnessReach(int longest);

// A starting point for a picture (a thumbnail will do): exposure, brightness, contrast,
// highlights, shadows and saturation as in the viewer's edit; empty if it looks fine as it is.
QVariantMap autoAdjustments(const QImage &image);

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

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

    // From the viewer's edit (values -100..100); missing keys count as 0.
    static Adjustments fromMap(const QVariantMap &map);
    bool isIdentity() const;
};

// Returns the adjusted image, 8 or 16 bits per channel like the input, alpha kept.
QImage applyAdjustments(const QImage &image, const Adjustments &a);

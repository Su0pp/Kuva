// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QColorSpace>
#include <QColorTransform>
#include <QImage>

// The window is drawn in sRGB. An image with another profile (Display P3 from a phone,
// Adobe RGB from a camera) has to be converted, or its colours come out too dull.
// Full-size images do this in QML (Image.colorSpace); this is for the image providers.
inline QImage toSrgb(const QImage &img)
{
    const QColorSpace cs = img.colorSpace();
    if (img.isNull() || !cs.isValid() || cs == QColorSpace(QColorSpace::SRgb))
        return img;
    const QImage out = img.convertedToColorSpace(QColorSpace(QColorSpace::SRgb));
    return out.isNull() ? img : out;
}

// The other way: a colour picked on screen, as the image's own profile writes it.
inline QColor fromSrgb(const QColor &c, const QColorSpace &cs)
{
    if (!cs.isValid() || cs == QColorSpace(QColorSpace::SRgb))
        return c;
    return QColorSpace(QColorSpace::SRgb).transformationToColorSpace(cs).map(c);
}

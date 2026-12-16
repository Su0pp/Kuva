// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QSize>
#include <QString>
#include <QVariantMap>

// A small EXIF reader (no library needed). Finds the EXIF block in JPEG, PNG (eXIf),
// WebP, TIFF and TIFF-based camera RAW files (DNG, NEF, ARW, CR2…), and by scanning in
// HEIF/AVIF/JXL. Values come back ready to show; missing tags are left out.
namespace Exif {

// Keys: make, model, lens, software, artist, copyright, taken (ISO date-time string),
// takenOffset, exposure ("1/120 s"), aperture ("f/1.8"), iso, focal ("26 mm"),
// focal35 ("26 mm"), bias ("+0.7 EV"), flash ("Fired" / "Didn't fire"), whiteBalance,
// colorSpace, latitude, longitude (decimal degrees, doubles), altitude ("123 m"),
// orientation (1–8).
QVariantMap read(const QString &path);

// The raw TIFF block of a JPEG's EXIF segment (everything after "Exif\0\0"), or empty.
QByteArray jpegExifBlock(const QByteArray &jpeg);

// Returns `tiff` with Orientation set to 1 (pixels are already upright), the embedded
// thumbnail dropped, and PixelX/YDimension set to `size` when present.
QByteArray normalizedForSave(QByteArray tiff, QSize size);

// The EXIF block (TIFF data) of any supported file, or empty. Used to carry metadata over
// when exporting to JPEG.
QByteArray tiffBlock(const QString &path);

// Removes the GPS block from `tiff`: its pointer is taken out of IFD0 and its bytes are zeroed,
// so no trace of the location is left in the file.
QByteArray withoutLocation(QByteArray tiff);

// ---- Lossless orientation (JPEG)

// The orientation (1–8) after rotating `rotation` degrees clockwise and mirroring in the
// upright image's own axes (flipH/flipV first, then the rotation), starting from `current`.
int composeOrientation(int current, int rotation, bool flipH, bool flipV);

// The orientation tag of a JPEG (1 when it has none).
int jpegOrientation(const QByteArray &jpeg);

// Sets a JPEG's orientation tag without touching its image data. Adds the tag (or a small
// EXIF block) if it is missing, keeping everything else. False if it isn't a JPEG.
bool setJpegOrientation(QByteArray &jpeg, int orientation);

} // namespace Exif

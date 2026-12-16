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

} // namespace Exif

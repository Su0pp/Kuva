// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QString>
#include <QThreadPool>

// Helpers for images too slow or too big to simply show.
namespace BigImages {

// Camera RAW by extension (dng, nef, cr2, cr3, arw, raf, orf, rw2, pef, srw…).
bool isRaw(const QString &path);

// The largest JPEG preview the camera embedded in a RAW file, turned upright with the
// RAW's own EXIF orientation. Null if there is none. Fast: no RAW decoding.
QImage rawPreview(const QString &path);

} // namespace BigImages

// image://preview/<encoded path>  — a RAW file's embedded preview (full size).
class PreviewProvider : public QQuickAsyncImageProvider
{
public:
    PreviewProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

// image://region/<x>,<y>,<w>,<h>,<outW>,<outH>/<encoded path>
// A part of a huge image at full detail, scaled to outW×outH. The whole image is decoded
// once (on a worker thread) and kept for the image being looked at, so panning around a
// panorama only copies pixels.
class RegionProvider : public QQuickAsyncImageProvider
{
public:
    RegionProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

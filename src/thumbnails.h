// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QThreadPool>

// Thumbnails for the filmstrip and grid, kept in the shared freedesktop.org cache
// (~/.cache/thumbnails), so Kansio, Nautilus, GIMP and Kuva all reuse each other's.
//
// QML: Image { source: "image://thumb/" + encodeURIComponent(path); sourceSize: Qt.size(256, 256) }
class Thumbnails
{
public:
    // A thumbnail at least `size` px on its longer side where the image is that big
    // (null image if the file can't be read). Safe to call from any thread.
    static QImage get(const QString &path, int size);
    // Drops the cached thumbnails of a file that was just rewritten.
    static void forget(const QString &path);
};

class ThumbnailProvider : public QQuickAsyncImageProvider
{
public:
    ThumbnailProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

// A tiny, heavily blurred version of an image for the ambient background behind it.
// QML: Image { source: "image://ambient/" + encodeURIComponent(path) }
class AmbientProvider : public QQuickAsyncImageProvider
{
public:
    AmbientProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

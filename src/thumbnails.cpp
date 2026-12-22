// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "thumbnails.h"

#include "bigimages.h"
#include "colours.h"
#include "scaledload.h"

#include <QAtomicInt>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QPainter>
#include <QPainterPath>
#include <QRunnable>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>

namespace {

QString cacheRoot()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
           + QStringLiteral("/thumbnails");
}

// Decode at (about) `px` on the longer side. JPEG and SVG decode straight at that size.
QImage makeThumbnail(const QString &path, int px)
{
    // RAW: the camera's own preview is far quicker than decoding the RAW.
    if (BigImages::isRaw(path)) {
        QImage pre = BigImages::rawPreview(path);
        if (!pre.isNull()) {
            if (std::max(pre.width(), pre.height()) > px)
                pre = pre.scaled(px, px, Qt::KeepAspectRatio, Qt::SmoothTransformation);
            return toSrgb(pre).convertToFormat(QImage::Format_RGB32);
        }
    }
    QImageReader reader(path);
    reader.setAutoTransform(true);
    QSize size = reader.size();
    if (size.isValid()) {
        if (reader.transformation() & QImageIOHandler::TransformationRotate90)
            size.transpose();
        if (std::max(size.width(), size.height()) > px && scalesWhileLoading(reader)) {
            QSize scaled = size.scaled(px, px, Qt::KeepAspectRatio);
            // setScaledSize is applied before the EXIF rotation.
            if (reader.transformation() & QImageIOHandler::TransformationRotate90)
                scaled.transpose();
            reader.setScaledSize(scaled);
        }
    }
    QImage img = reader.read();
    if (img.isNull())
        return {};
    // Full colour before scaling: smooth scaling garbles some images with a colour table.
    if (img.depth() <= 8 && !img.isGrayscale())
        img = img.convertToFormat(img.hasAlphaChannel() ? QImage::Format_ARGB32 : QImage::Format_RGB32);
    if (std::max(img.width(), img.height()) > px)
        img = img.scaled(px, px, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    img = toSrgb(img);
    return img.convertToFormat(img.hasAlphaChannel() ? QImage::Format_ARGB32 : QImage::Format_RGB32);
}

void saveAtomically(QImage img, const QString &file, const QByteArray &uri, const QString &mtime)
{
    QDir().mkpath(QFileInfo(file).absolutePath());
    img.setText(QStringLiteral("Thumb::URI"), QString::fromUtf8(uri));
    img.setText(QStringLiteral("Thumb::MTime"), mtime);
    img.setText(QStringLiteral("Software"), QStringLiteral("Kuva"));
    QSaveFile out(file);
    if (!out.open(QIODevice::WriteOnly))
        return;
    out.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    if (img.save(&out, "PNG"))
        out.commit();
    else
        out.cancelWriting();
}

} // namespace

QImage Thumbnails::get(const QString &path, int size)
{
    const QFileInfo fi(path);
    if (!fi.isFile())
        return {};

    // Spec flavours: normal 128, large 256, x-large 512, xx-large 1024.
    const int flavorPx = size <= 128 ? 128 : size <= 256 ? 256 : size <= 512 ? 512 : 1024;
    const char *flavor = flavorPx == 128 ? "normal" : flavorPx == 256 ? "large"
                       : flavorPx == 512 ? "x-large" : "xx-large";

    const QString root = cacheRoot();
    // Never thumbnail the thumbnail cache itself.
    if (fi.absoluteFilePath().startsWith(root + QLatin1Char('/')))
        return makeThumbnail(fi.absoluteFilePath(), flavorPx);

    const QByteArray uri = QUrl::fromLocalFile(fi.absoluteFilePath()).toEncoded();
    const QString hash = QString::fromLatin1(QCryptographicHash::hash(uri, QCryptographicHash::Md5).toHex());
    const QString mtime = QString::number(fi.lastModified().toSecsSinceEpoch());
    const QString file = root + QLatin1Char('/') + QLatin1String(flavor) + QLatin1Char('/') + hash + QStringLiteral(".png");
    const QString failFile = root + QStringLiteral("/fail/kuva/") + hash + QStringLiteral(".png");

    QImage cached(file);
    if (!cached.isNull() && cached.text(QStringLiteral("Thumb::MTime")) == mtime)
        return toSrgb(cached);
    QImage failed(failFile);
    if (!failed.isNull() && failed.text(QStringLiteral("Thumb::MTime")) == mtime)
        return {};

    QImage img = makeThumbnail(fi.absoluteFilePath(), flavorPx);
    if (img.isNull()) {
        QImage marker(1, 1, QImage::Format_ARGB32);
        marker.fill(Qt::transparent);
        saveAtomically(marker, failFile, uri, mtime);
        return {};
    }
    // Images already smaller than the flavour aren't worth caching: reading them is as fast.
    if (std::max(img.width(), img.height()) >= flavorPx || fi.size() > 512 * 1024)
        saveAtomically(img, file, uri, mtime);
    return img;
}

void Thumbnails::forget(const QString &path)
{
    const QByteArray uri = QUrl::fromLocalFile(QFileInfo(path).absoluteFilePath()).toEncoded();
    const QString hash = QString::fromLatin1(QCryptographicHash::hash(uri, QCryptographicHash::Md5).toHex());
    for (const char *flavor : { "normal", "large", "x-large", "xx-large", "fail/kuva" })
        QFile::remove(cacheRoot() + QLatin1Char('/') + QLatin1String(flavor) + QLatin1Char('/') + hash + QStringLiteral(".png"));
}

// ---------------------------------------------------------------- provider

namespace {

class ThumbResponse : public QQuickImageResponse, public QRunnable
{
public:
    ThumbResponse(const QString &path, QSize size, int squareRadiusPct)
        : m_path(path), m_size(size), m_radius(squareRadiusPct)
    {
        setAutoDelete(false);
    }

    void run() override
    {
        if (!m_cancelled.loadRelaxed()) {
            const int want = std::max(m_size.width(), m_size.height()) > 0
                                 ? std::max(m_size.width(), m_size.height()) : 256;
            m_image = Thumbnails::get(m_path, want);
            if (m_image.isNull())
                m_error = QStringLiteral("No thumbnail");
            else if (m_radius >= 0)
                m_image = squareRounded(m_image, std::max(m_size.width(), m_size.height()), m_radius);
            else if (m_size.isValid() && (m_image.width() > m_size.width() || m_image.height() > m_size.height()))
                m_image = m_image.scaled(m_size, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        }
        emit finished();
    }

    QQuickTextureFactory *textureFactory() const override
    {
        return m_image.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(m_image);
    }
    QString errorString() const override { return m_error; }
    void cancel() override { m_cancelled.storeRelaxed(1); }

private:
    QString m_path;
    QSize m_size;
    QImage m_image;
    int m_radius = -1;
    QString m_error;
    QAtomicInt m_cancelled;

    // Centre-crop to a square of `side` px with antialiased rounded corners baked in.
    static QImage squareRounded(const QImage &src, int side, int radiusPct)
    {
        if (side <= 0)
            side = std::min(src.width(), src.height());
        const QImage scaled = src.scaled(side, side, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        const QImage crop = scaled.copy((scaled.width() - side) / 2, (scaled.height() - side) / 2, side, side);
        QImage out(side, side, QImage::Format_ARGB32_Premultiplied);
        out.fill(Qt::transparent);
        QPainter p(&out);
        p.setRenderHint(QPainter::Antialiasing);
        p.setRenderHint(QPainter::SmoothPixmapTransform);
        QPainterPath clip;
        const qreal r = side * radiusPct / 100.0;
        clip.addRoundedRect(QRectF(0, 0, side, side), r, r);
        p.setClipPath(clip);
        p.drawImage(0, 0, crop);
        return out;
    }
};

} // namespace

ThumbnailProvider::ThumbnailProvider()
{
    // Leave a core for the UI and the full-size decode.
    m_pool.setMaxThreadCount(std::max(1, QThread::idealThreadCount() - 1));
}

QQuickImageResponse *ThumbnailProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    // id: "<path>" (whole image) or "sq<radius%>/<path>" (square crop, rounded corners).
    // The path is percent-encoded by QML so '#', '?' and '%' survive.
    QString rest = id;
    // A trailing "?..." (revision) only busts QML's cache; the encoded path never holds a raw '?'.
    const int q = rest.indexOf(QLatin1Char('?'));
    if (q >= 0)
        rest.truncate(q);
    int radius = -1;
    if (rest.startsWith(QLatin1String("sq"))) {
        const int slash = rest.indexOf(QLatin1Char('/'));
        if (slash > 2) {
            radius = std::clamp(rest.mid(2, slash - 2).toInt(), 0, 50);
            rest = rest.mid(slash + 1);
        }
    }
    const QString path = QUrl::fromPercentEncoding(rest.toUtf8());
    auto *response = new ThumbResponse(path, requestedSize, radius);
    m_pool.start(response);
    return response;
}

// ---------------------------------------------------------------- ambient

namespace {

// Separable box blur on a small ARGB32 image; three passes approximate a Gaussian.
void boxBlur(QImage &img, int r)
{
    const int w = img.width(), h = img.height();
    QImage tmp(img.size(), img.format());
    for (int pass = 0; pass < 3; ++pass) {
        for (int horizontal = 1; horizontal >= 0; --horizontal) {
            const QImage &src = horizontal ? img : tmp;
            QImage &dst = horizontal ? tmp : img;
            const int n = horizontal ? h : w, len = horizontal ? w : h;
            for (int line = 0; line < n; ++line) {
                for (int i = 0; i < len; ++i) {
                    int a = 0, rr = 0, g = 0, b = 0, cnt = 0;
                    for (int k = -r; k <= r; ++k) {
                        const int j = std::clamp(i + k, 0, len - 1);
                        const QRgb px = horizontal ? src.pixel(j, line) : src.pixel(line, j);
                        a += qAlpha(px); rr += qRed(px); g += qGreen(px); b += qBlue(px); ++cnt;
                    }
                    const QRgb out = qRgba(rr / cnt, g / cnt, b / cnt, a / cnt);
                    if (horizontal) dst.setPixel(i, line, out); else dst.setPixel(line, i, out);
                }
            }
        }
    }
}

class AmbientResponse : public QQuickImageResponse, public QRunnable
{
public:
    explicit AmbientResponse(const QString &path) : m_path(path) { setAutoDelete(false); }

    void run() override
    {
        QImage img = Thumbnails::get(m_path, 128);
        if (img.isNull()) {
            m_error = QStringLiteral("No image");
        } else {
            // Square-ish and small; the blur hides everything but the colour layout.
            img = img.convertToFormat(QImage::Format_ARGB32)
                      .scaled(40, 40, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
            // Transparent pixels would show the window colour; flatten on a dark base.
            QImage flat(img.size(), QImage::Format_ARGB32);
            flat.fill(QColor(0x16, 0x16, 0x1e));
            QPainter p(&flat);
            p.drawImage(0, 0, img);
            p.end();
            boxBlur(flat, 4);
            m_image = flat;
        }
        emit finished();
    }
    QQuickTextureFactory *textureFactory() const override
    {
        return m_image.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(m_image);
    }
    QString errorString() const override { return m_error; }

private:
    QString m_path;
    QImage m_image;
    QString m_error;
};

} // namespace

AmbientProvider::AmbientProvider()
{
    m_pool.setMaxThreadCount(1);
}

QQuickImageResponse *AmbientProvider::requestImageResponse(const QString &id, const QSize &)
{
    QString rest = id;
    const int q = rest.indexOf(QLatin1Char('?'));
    if (q >= 0)
        rest.truncate(q);
    auto *response = new AmbientResponse(QUrl::fromPercentEncoding(rest.toUtf8()));
    m_pool.start(response);
    return response;
}

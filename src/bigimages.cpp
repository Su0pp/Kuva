// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "bigimages.h"
#include "colours.h"

#include "exif.h"

#include <QBuffer>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QMutex>
#include <QRunnable>
#include <QSet>
#include <QTransform>
#include <QUrl>

#include <algorithm>

namespace {

QImage applyOrientation(const QImage &img, int o)
{
    switch (o) {
    case 2: return img.transformed(QTransform().scale(-1, 1));
    case 3: return img.transformed(QTransform().rotate(180));
    case 4: return img.transformed(QTransform().scale(1, -1));
    case 5: return img.transformed(QTransform().rotate(90)).transformed(QTransform().scale(-1, 1));
    case 6: return img.transformed(QTransform().rotate(90));
    case 7: return img.transformed(QTransform().rotate(270)).transformed(QTransform().scale(-1, 1));
    case 8: return img.transformed(QTransform().rotate(270));
    default: return img;
    }
}

// Strip a "?…" suffix (cache buster) and decode the path.
QString pathFromId(QString id)
{
    const int q = id.indexOf(QLatin1Char('?'));
    if (q >= 0)
        id.truncate(q);
    return QUrl::fromPercentEncoding(id.toUtf8());
}

// --- The decoded full image for region requests: one at a time.
QMutex cacheMutex;
QString cachedPath;
QImage cachedImage;

QImage fullImage(const QString &path)
{
    // Held while decoding, so two tiles asking at once decode only once.
    QMutexLocker lock(&cacheMutex);
    if (path == cachedPath && !cachedImage.isNull())
        return cachedImage;
    cachedImage = QImage();
    cachedPath.clear();
    QImageReader reader(path);
    reader.setAutoTransform(true);
    QImage img = reader.read();
    if (img.isNull())
        return {};
    cachedPath = path;
    cachedImage = img;
    return img;
}

class Response : public QQuickImageResponse, public QRunnable
{
public:
    explicit Response(std::function<QImage()> work) : m_work(std::move(work)) { setAutoDelete(false); }
    void run() override
    {
        m_image = m_work();
        if (m_image.isNull())
            m_error = QStringLiteral("Nothing to show");
        emit finished();
    }
    QQuickTextureFactory *textureFactory() const override
    {
        return m_image.isNull() ? nullptr : QQuickTextureFactory::textureFactoryForImage(m_image);
    }
    QString errorString() const override { return m_error; }

private:
    std::function<QImage()> m_work;
    QImage m_image;
    QString m_error;
};

} // namespace

bool BigImages::isRaw(const QString &path)
{
    static const QSet<QString> raw = {
        QStringLiteral("dng"), QStringLiteral("arw"), QStringLiteral("cr2"), QStringLiteral("cr3"),
        QStringLiteral("nef"), QStringLiteral("nrw"), QStringLiteral("orf"), QStringLiteral("raf"),
        QStringLiteral("rw2"), QStringLiteral("pef"), QStringLiteral("srw"), QStringLiteral("raw"),
        QStringLiteral("3fr"), QStringLiteral("erf"), QStringLiteral("mrw"), QStringLiteral("x3f"),
    };
    return raw.contains(QFileInfo(path).suffix().toLower());
}

QImage BigImages::rawPreview(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    // Previews sit in the first part of the file in every format we know of.
    const QByteArray d = f.read(48 * 1024 * 1024);

    // Every JPEG start marker is a candidate; keep the one with the biggest picture.
    // Only the header is read for each, so random "FFD8FF" bytes in RAW data cost little.
    const QByteArray soi("\xFF\xD8\xFF", 3);
    qsizetype bestPos = -1;
    qint64 bestArea = 0;
    int tried = 0;
    for (qsizetype p = d.indexOf(soi); p >= 0 && tried < 64; p = d.indexOf(soi, p + 3), ++tried) {
        QByteArray head = QByteArray::fromRawData(d.constData() + p, d.size() - p);
        QBuffer buf(&head);
        buf.open(QIODevice::ReadOnly);
        QImageReader r(&buf, "jpeg");
        const QSize s = r.size();
        if (!s.isValid() || s.width() < 160 || s.height() < 120)
            continue;
        const qint64 area = qint64(s.width()) * s.height();
        if (area > bestArea) {
            bestArea = area;
            bestPos = p;
        }
    }
    if (bestPos < 0)
        return {};
    QByteArray jpeg = d.mid(bestPos);
    QBuffer buf(&jpeg);
    buf.open(QIODevice::ReadOnly);
    QImageReader r(&buf, "jpeg");
    r.setAutoTransform(false); // the RAW's orientation applies, not the preview's
    QImage img = r.read();
    if (img.isNull())
        return {};
    return applyOrientation(img, Exif::read(path).value(QStringLiteral("orientation"), 1).toInt());
}

PreviewProvider::PreviewProvider() { m_pool.setMaxThreadCount(2); }

QQuickImageResponse *PreviewProvider::requestImageResponse(const QString &id, const QSize &requested)
{
    const QString path = pathFromId(id);
    auto *r = new Response([path, requested] {
        QImage img = BigImages::rawPreview(path);
        if (!img.isNull() && requested.isValid() && (img.width() > requested.width() || img.height() > requested.height()))
            img = img.scaled(requested, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        return toSrgb(img);
    });
    m_pool.start(r);
    return r;
}

RegionProvider::RegionProvider() { m_pool.setMaxThreadCount(1); }

QQuickImageResponse *RegionProvider::requestImageResponse(const QString &id, const QSize &)
{
    const int slash = id.indexOf(QLatin1Char('/'));
    const QStringList n = id.left(slash).split(QLatin1Char(','));
    const QString path = pathFromId(id.mid(slash + 1));
    QRect rect;
    QSize out;
    if (n.size() == 6) {
        rect = QRect(n[0].toInt(), n[1].toInt(), n[2].toInt(), n[3].toInt());
        out = QSize(n[4].toInt(), n[5].toInt());
    }
    auto *r = new Response([path, rect, out] {
        if (rect.isEmpty() || out.isEmpty())
            return QImage();
        const QImage full = fullImage(path);
        if (full.isNull())
            return QImage();
        const QImage part = full.copy(rect.intersected(full.rect()));
        if (part.size() == out)
            return toSrgb(part);
        return toSrgb(part.scaled(out, Qt::IgnoreAspectRatio, Qt::SmoothTransformation));
    });
    m_pool.start(r);
    return r;
}

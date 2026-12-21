// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "imagestats.h"

#include "bigimages.h"
#include "scaledload.h"

#include <QColorSpace>
#include <QCoreApplication>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QPointer>
#include <QThreadPool>
#include <algorithm>
#include <array>
#include <vector>

namespace {

QImage load(const QString &path)
{
    if (BigImages::isRaw(path)) {
        const QImage preview = BigImages::rawPreview(path);
        if (!preview.isNull())
            return preview;
    }
    QImageReader reader(path);
    const QSize size = reader.size();
    const QByteArray format = reader.format();
    // JPEGs decode quicker at a smaller size and have no transparency to miss, vector
    // images have no size of their own, and huge images would take a lot of memory.
    // Everything else is read whole, so a single see-through pixel counts.
    const bool shrink = format == "jpeg" || format == "svg" || format == "svgz"
                        || qint64(size.width()) * size.height() > 100'000'000;
    if (shrink && size.isValid() && scalesWhileLoading(reader)
        && (format.startsWith("svg") || std::max(size.width(), size.height()) > 1024))
        reader.setScaledSize(size.scaled(1024, 1024, Qt::KeepAspectRatio));
    return reader.read();
}

QString profileName(const QColorSpace &cs)
{
    if (!cs.isValid())
        return {};
    // Qt's own names for the usual ones, so the same profile always reads the same.
    struct Known { QColorSpace::NamedColorSpace id; const char *name; };
    static const Known known[] = {
        { QColorSpace::SRgb, "sRGB" }, { QColorSpace::SRgbLinear, "Linear sRGB" }, { QColorSpace::AdobeRgb, "Adobe RGB" },
        { QColorSpace::DisplayP3, "Display P3" }, { QColorSpace::ProPhotoRgb, "ProPhoto RGB" },
    };
    for (const Known &k : known)
        if (cs == QColorSpace(k.id))
            return QString::fromLatin1(k.name);
    if (!cs.description().isEmpty())
        return cs.description();
    for (const Known &k : known)
        if (cs.primaries() != QColorSpace::Primaries::Custom && cs.primaries() == QColorSpace(k.id).primaries())
            return QString::fromLatin1(k.name);
    return QCoreApplication::translate("ImageStats", "Custom profile");
}

QString depthName(const QImage &img)
{
    auto tr = [](const char *s) { return QCoreApplication::translate("ImageStats", s); };
    switch (img.format()) {
    case QImage::Format_Mono:
    case QImage::Format_MonoLSB: return tr("1 bit (two colours)");
    case QImage::Format_Indexed8: return tr("8 bits (colour table)");
    case QImage::Format_Grayscale8: return tr("8 bits, greyscale");
    case QImage::Format_Grayscale16: return tr("16 bits, greyscale");
    default: break;
    }
    const QPixelFormat pf = img.pixelFormat();
    const int bits = pf.redSize();
    if (bits <= 0)
        return {};
    return (pf.typeInterpretation() == QPixelFormat::FloatingPoint ? tr("%1 bits per channel, float") : tr("%1 bits per channel")).arg(bits);
}

} // namespace

ImageStats::ImageStats(QObject *parent) : QObject(parent)
{
    // Holding an arrow key flips through images far quicker than they can be measured.
    m_delay.setSingleShot(true);
    m_delay.setInterval(180);
    connect(&m_delay, &QTimer::timeout, this, &ImageStats::run);
}

void ImageStats::setPath(const QString &path)
{
    if (path == m_path)
        return;
    m_path = path;
    emit pathChanged();
    refresh();
}

void ImageStats::refresh()
{
    ++m_generation;
    m_delay.stop();
    if (m_ready) {
        m_ready = false;
        emit changed();
    }
    if (!m_path.isEmpty())
        m_delay.start();
}

void ImageStats::run()
{
    QPointer<ImageStats> self(this);
    const int generation = m_generation;
    QThreadPool::globalInstance()->start([self, generation, path = m_path] {
        const Result r = measure(path);
        QMetaObject::invokeMethod(qApp, [self, generation, r] {
            if (!self || self->m_generation != generation)
                return;
            self->m_result = r;
            self->m_ready = true;
            emit self->changed();
        }, Qt::QueuedConnection);
    });
}

ImageStats::Result ImageStats::measure(const QString &path)
{
    Result r;
    const QImage loaded = load(path);
    if (loaded.isNull())
        return r;
    r.profile = profileName(loaded.colorSpace());
    const QString ext = QFileInfo(path).suffix().toLower();
    if (!BigImages::isRaw(path) && !ext.startsWith(QLatin1String("svg")))
        r.depth = depthName(loaded);

    const QImage img = loaded.convertToFormat(loaded.hasAlphaChannel() ? QImage::Format_ARGB32 : QImage::Format_RGB32);
    std::array<std::array<quint32, 256>, 3> count{};
    for (int y = 0; y < img.height(); ++y) {
        const QRgb *row = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            const QRgb p = row[x];
            const int a = loaded.hasAlphaChannel() ? qAlpha(p) : 255;
            if (a < 255)
                r.transparent = true;
            if (a == 0)  // nothing to see, so no colour either
                continue;
            ++count[0][size_t(qRed(p))];
            ++count[1][size_t(qGreen(p))];
            ++count[2][size_t(qBlue(p))];
        }
    }
    std::array<std::array<double, bins>, 3> h{};
    std::vector<double> all;
    for (size_t c = 0; c < 3; ++c)
        for (size_t b = 0; b < size_t(bins); ++b) {
            h[c][b] = double(count[c][2 * b]) + count[c][2 * b + 1];
            all.push_back(h[c][b]);
        }
    // Measured against the highest bars but a few: a plain white background would
    // otherwise flatten everything else. Taller bars are cut off at the top.
    std::sort(all.begin(), all.end());
    double top = all[all.size() * 98 / 100];
    if (top <= 0)
        top = all.back();
    for (size_t c = 0; c < 3; ++c) {
        QVariantList channel;
        channel.reserve(bins);
        for (double v : h[c])
            channel << (top > 0 ? std::min(1.0, v / top) : 0.0);
        r.histogram << QVariant(channel);
    }
    return r;
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "colourpicker.h"

#include "bigimages.h"
#include "colours.h"

#include <QCoreApplication>
#include <QImageReader>
#include <QPointer>
#include <QThreadPool>
#include <algorithm>
#include <cmath>

ColourPicker::ColourPicker(QObject *parent) : QObject(parent) {}

void ColourPicker::setPath(const QString &path)
{
    if (path == m_path)
        return;
    m_path = path;
    emit pathChanged();
    refresh();
}

void ColourPicker::refresh()
{
    const int generation = ++m_generation;
    if (!m_image.isNull()) {
        m_image = {};
        emit readyChanged();
    }
    if (m_path.isEmpty())
        return;
    QPointer<ColourPicker> self(this);
    QThreadPool::globalInstance()->start([self, generation, path = m_path] {
        QImageReader reader(path);
        reader.setAutoTransform(true);
        // Vector images have no pixels of their own: plenty of them, then.
        if (reader.format().startsWith("svg"))
            reader.setScaledSize(reader.size().scaled(2048, 2048, Qt::KeepAspectRatio));
        QImage img = reader.read();
        if (img.isNull())
            img = BigImages::rawPreview(path);
        img = toSrgb(img);
        QMetaObject::invokeMethod(qApp, [self, generation, img] {
            if (!self || self->m_generation != generation)
                return;
            self->m_image = img;
            emit self->readyChanged();
        }, Qt::QueuedConnection);
    });
}

QColor ColourPicker::at(double fx, double fy) const
{
    if (m_image.isNull() || fx < 0 || fy < 0 || fx > 1 || fy > 1)
        return Qt::transparent;
    return m_image.pixelColor(std::min(int(fx * m_image.width()), m_image.width() - 1),
                              std::min(int(fy * m_image.height()), m_image.height() - 1));
}

QVariantList ColourPicker::around(double fx, double fy, int size) const
{
    QVariantList out;
    if (m_image.isNull())
        return out;
    const int cx = std::min(int(std::floor(fx * m_image.width())), m_image.width() - 1);
    const int cy = std::min(int(std::floor(fy * m_image.height())), m_image.height() - 1);
    out.reserve(size * size);
    for (int y = cy - size / 2; y < cy - size / 2 + size; ++y)
        for (int x = cx - size / 2; x < cx - size / 2 + size; ++x)
            out << (m_image.valid(x, y) ? m_image.pixelColor(x, y) : QColor(Qt::transparent));
    return out;
}

QString ColourPicker::text(const QColor &c, const QString &format)
{
    const bool clear = c.alpha() < 255;
    const QString alpha = QString::number(c.alphaF(), 'g', 2);
    if (format == QLatin1String("rgb")) {
        const QString v = QStringLiteral("%1, %2, %3").arg(c.red()).arg(c.green()).arg(c.blue());
        return clear ? QStringLiteral("rgba(%1, %2)").arg(v, alpha) : QStringLiteral("rgb(%1)").arg(v);
    }
    if (format == QLatin1String("hsl")) {
        // Greys have no hue; Qt says -1.
        const QString v = QStringLiteral("%1, %2%, %3%").arg(std::max(0, int(std::lround(c.hslHueF() * 360))) % 360)
                              .arg(std::lround(c.hslSaturationF() * 100)).arg(std::lround(c.lightnessF() * 100));
        return clear ? QStringLiteral("hsla(%1, %2)").arg(v, alpha) : QStringLiteral("hsl(%1)").arg(v);
    }
    const QString hex = c.name(QColor::HexRgb);
    return clear ? hex + QStringLiteral("%1").arg(c.alpha(), 2, 16, QLatin1Char('0')) : hex;
}

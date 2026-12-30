// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "markup.h"

#include "colours.h"

#include <QColorSpace>
#include <QFont>
#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QtMath>
#include <algorithm>
#include <cmath>

namespace Markup {

namespace {

double num(const QVariantMap &m, const char *key) { return m.value(QLatin1String(key)).toDouble(); }
QString str(const QVariantMap &m, const char *key) { return m.value(QLatin1String(key)).toString(); }
bool isRedaction(const QString &t) { return t == QLatin1String("blur") || t == QLatin1String("pixelate"); }

// 3×3 tent blur (1 2 1), edges repeated. Matches shaders/blur.frag on the small image.
QImage tent(const QImage &src)
{
    QImage in = src.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
    QImage out(in.size(), in.format());
    const int w = in.width(), h = in.height();
    for (int y = 0; y < h; ++y) {
        uchar *o = out.scanLine(y);
        for (int x = 0; x < w; ++x) {
            int acc[4] = { 0, 0, 0, 0 };
            for (int dy = -1; dy <= 1; ++dy) {
                const uchar *row = in.constScanLine(std::clamp(y + dy, 0, h - 1));
                for (int dx = -1; dx <= 1; ++dx) {
                    const int wgt = (dx ? 1 : 2) * (dy ? 1 : 2);
                    const uchar *p = row + 4 * std::clamp(x + dx, 0, w - 1);
                    for (int c = 0; c < 4; ++c) acc[c] += p[c] * wgt;
                }
            }
            for (int c = 0; c < 4; ++c) o[4 * x + c] = uchar((acc[c] + 8) / 16);
        }
    }
    return out;
}

QPainterPath penPath(const QVariantList &pts)
{
    QPainterPath path;
    const int n = pts.size() / 2;
    if (n == 0)
        return path;
    auto pt = [&](int i) { return QPointF(pts.at(2 * i).toDouble(), pts.at(2 * i + 1).toDouble()); };
    path.moveTo(pt(0));
    if (n == 1) {
        path.lineTo(pt(0) + QPointF(0.01, 0));
        return path;
    }
    // Smoothed through the midpoints, like the Canvas preview.
    for (int i = 1; i < n - 1; ++i)
        path.quadTo(pt(i), (pt(i) + pt(i + 1)) / 2);
    path.lineTo(pt(n - 1));
    return path;
}

} // namespace

void brush(QImage &cutout, const QImage &original, const QVariantList &strokes)
{
    if (strokes.isEmpty())
        return;
    const QImage::Format format = cutout.depth() > 32 ? QImage::Format_RGBA64_Premultiplied : QImage::Format_ARGB32_Premultiplied;
    const QColorSpace space = cutout.colorSpace();
    cutout = cutout.convertToFormat(format);
    const QImage from = original.convertToFormat(format);
    QPainter p(&cutout);
    p.setRenderHint(QPainter::Antialiasing);
    // Puts exactly the brush's pixels there, see-through ones too.
    p.setCompositionMode(QPainter::CompositionMode_Source);
    for (const QVariant &v : strokes) {
        const QVariantMap m = v.toMap();
        const QBrush ink = str(m, "type") == QLatin1String("keep") ? QBrush(from) : QBrush(Qt::transparent);
        p.strokePath(penPath(m.value(QStringLiteral("points")).toList()),
                     QPen(ink, std::max(1.0, num(m, "width")), Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    }
    p.end();
    cutout.setColorSpace(space);
}

bool hasAnnotations(const QVariantList &marks)
{
    for (const QVariant &v : marks)
        if (!isRedaction(v.toMap().value(QStringLiteral("type")).toString()))
            return true;
    return false;
}

// Darkens everything outside the spotlights. On a layer of its own, so ones that overlap
// simply join, as on the preview's canvas.
static void spotlights(QPainter &p, const QSize &size, const QVariantList &marks, const QPointF &offset)
{
    double dim = 0;
    for (const QVariant &v : marks)
        if (str(v.toMap(), "type") == QLatin1String("spotlight"))
            dim = std::max(dim, num(v.toMap(), "dim"));
    if (dim <= 0)
        return;
    QImage shade(size, QImage::Format_ARGB32_Premultiplied);
    shade.fill(QColor::fromRgbF(0, 0, 0, float(std::min(dim, 1.0))));
    QPainter s(&shade);
    s.setRenderHint(QPainter::Antialiasing);
    s.translate(-offset);
    s.setCompositionMode(QPainter::CompositionMode_DestinationOut);
    s.setPen(Qt::NoPen);
    s.setBrush(Qt::black);
    for (const QVariant &v : marks) {
        const QVariantMap m = v.toMap();
        if (str(m, "type") != QLatin1String("spotlight"))
            continue;
        const QRectF r(num(m, "x"), num(m, "y"), num(m, "w"), num(m, "h"));
        const double corner = std::min(r.width(), r.height()) * 0.08;
        if (m.value(QStringLiteral("round")).toBool()) s.drawEllipse(r);
        else s.drawRoundedRect(r, corner, corner);
    }
    s.end();
    p.drawImage(offset, shade);
}

void redact(QImage &img, const QVariantList &marks)
{
    for (const QVariant &v : marks) {
        const QVariantMap m = v.toMap();
        const QString type = str(m, "type");
        if (!isRedaction(type))
            continue;
        const QRect r = QRectF(num(m, "x"), num(m, "y"), num(m, "w"), num(m, "h")).toAlignedRect().intersected(img.rect());
        if (r.width() < 2 || r.height() < 2)
            continue;
        const double block = std::max(2.0, num(m, "block"));
        const QSize small(std::max(1, int(std::ceil(r.width() / block))), std::max(1, int(std::ceil(r.height() / block))));
        const QImage part = img.copy(r);
        QImage done;
        if (type == QLatin1String("pixelate")) {
            done = part.scaled(small, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                       .scaled(r.size(), Qt::IgnoreAspectRatio, Qt::FastTransformation);
        } else {
            done = tent(part.scaled(small, Qt::IgnoreAspectRatio, Qt::SmoothTransformation))
                       .scaled(r.size(), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        }
        QPainter p(&img);
        p.setCompositionMode(QPainter::CompositionMode_Source);
        p.drawImage(r.topLeft(), done);
    }
}

void annotate(QImage &img, const QVariantList &marks, const QPointF &offset)
{
    if (!hasAnnotations(marks))
        return;
    // Paint in colour, keeping 16-bit images 16-bit.
    switch (img.format()) {
    case QImage::Format_ARGB32_Premultiplied: case QImage::Format_RGB32:
    case QImage::Format_RGBA64_Premultiplied: case QImage::Format_RGBX64:
        break;
    default:
        img = img.convertToFormat(img.depth() > 32 || img.format() == QImage::Format_Grayscale16
                                  ? QImage::Format_RGBA64_Premultiplied : QImage::Format_ARGB32_Premultiplied);
    }
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setRenderHint(QPainter::TextAntialiasing);
    p.translate(-offset);
    spotlights(p, img.size(), marks, offset);

    int step = 0;
    for (const QVariant &v : marks) {
        const QVariantMap m = v.toMap();
        const QString type = str(m, "type");
        const QColor color = fromSrgb(QColor(str(m, "color")), img.colorSpace());
        const double w = std::max(0.5, num(m, "width"));
        QPen pen(color, w, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
        if (type == QLatin1String("pen")) {
            p.setPen(pen);
            p.setBrush(Qt::NoBrush);
            p.drawPath(penPath(m.value(QStringLiteral("points")).toList()));
        } else if (type == QLatin1String("highlighter")) {
            QColor ink = color;
            ink.setAlphaF(0.4f);
            // One stroke for the whole line, so crossing itself doesn't darken it.
            p.setPen(QPen(ink, w, Qt::SolidLine, Qt::FlatCap, Qt::RoundJoin));
            p.setBrush(Qt::NoBrush);
            p.drawPath(penPath(m.value(QStringLiteral("points")).toList()));
        } else if (type == QLatin1String("step")) {
            const double d = std::max(2.0, num(m, "size"));
            const QPointF c(num(m, "x"), num(m, "y"));
            const bool light = color.lightnessF() > 0.5;
            const QColor dark(0x16, 0x16, 0x1e);
            QColor halo = light ? dark : QColor(Qt::white);
            halo.setAlphaF(0.55f);
            p.setPen(QPen(halo, d * 0.07));
            p.setBrush(Qt::NoBrush);
            p.drawEllipse(c, d * 0.535, d * 0.535);
            p.setPen(Qt::NoPen);
            p.setBrush(color);
            p.drawEllipse(c, d / 2, d / 2);
            // Measured at 100 px like the preview, then scaled.
            const QString number = QString::number(++step);
            QFont font(QStringLiteral("Google Sans"));
            font.setPixelSize(100);
            font.setWeight(QFont::Bold);
            const QFontMetricsF fm(font);
            QPainterPath digits;
            // Some fonts draw a glyph as overlapping shapes (the 4 in Google Sans).
            digits.setFillRule(Qt::WindingFill);
            digits.addText(QPointF(-fm.horizontalAdvance(number) / 2, fm.tightBoundingRect(QStringLiteral("0")).height() / 2), font, number);
            const double k = d * (number.size() > 1 ? 0.5 : 0.62) / 100;
            p.save();
            p.translate(c);
            p.scale(k, k);
            p.setBrush(light ? dark : QColor(Qt::white));
            p.drawPath(digits);
            p.restore();
        } else if (type == QLatin1String("line")) {
            p.setPen(pen);
            p.drawLine(QPointF(num(m, "x1"), num(m, "y1")), QPointF(num(m, "x2"), num(m, "y2")));
        } else if (type == QLatin1String("arrow")) {
            const QPointF a(num(m, "x1"), num(m, "y1")), b(num(m, "x2"), num(m, "y2"));
            const QPointF d = b - a;
            const double len = std::hypot(d.x(), d.y());
            if (len < 0.5)
                continue;
            const QPointF u = d / len, n(-u.y(), u.x());
            const double head = std::min(w * 4.5, len * 0.6), half = head * 0.58;
            const QPointF base = b - u * head;
            p.setPen(pen);
            p.drawLine(a, b - u * head * 0.8);
            QPainterPath tri;
            tri.moveTo(b);
            tri.lineTo(base + n * half);
            tri.lineTo(base - n * half);
            tri.closeSubpath();
            p.setPen(QPen(color, w * 0.6, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p.setBrush(color);
            p.drawPath(tri);
        } else if (type == QLatin1String("box") || type == QLatin1String("ellipse")) {
            const QString fill = str(m, "fill");
            QColor inside = color;
            if (fill == QLatin1String("soft")) inside.setAlphaF(0.3f);
            const bool filled = fill == QLatin1String("soft") || fill == QLatin1String("solid");
            const QRectF r = QRectF(num(m, "x"), num(m, "y"), num(m, "w"), num(m, "h")).normalized();
            auto draw = [&] {
                if (type == QLatin1String("ellipse")) p.drawEllipse(r);
                else p.drawRoundedRect(r, w * 1.5, w * 1.5);
            };
            if (filled) {
                p.setPen(Qt::NoPen);
                p.setBrush(inside);
                draw();
            }
            p.setPen(pen);
            p.setBrush(Qt::NoBrush);
            draw();
        } else if (type == QLatin1String("text")) {
            const QString text = str(m, "text");
            if (text.isEmpty())
                continue;
            QFont font(QStringLiteral("Google Sans"));
            font.setPixelSize(std::max(1, int(std::lround(num(m, "size")))));
            font.setWeight(QFont::Bold);
            const QFontMetricsF fm(font);
            QPainterPath path;
            path.setFillRule(Qt::WindingFill);
            path.addText(QPointF(num(m, "x"), num(m, "y") + fm.ascent()), font, text);
            // A soft halo keeps the text readable on busy pictures.
            const bool light = color.lightnessF() > 0.5;
            QColor halo = light ? QColor(0x16, 0x16, 0x1e) : QColor(Qt::white);
            halo.setAlphaF(0.55);
            p.setPen(QPen(halo, font.pixelSize() * 0.14, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p.setBrush(Qt::NoBrush);
            p.drawPath(path);
            p.setPen(Qt::NoPen);
            p.setBrush(color);
            p.drawPath(path);
        }
    }
}

} // namespace Markup

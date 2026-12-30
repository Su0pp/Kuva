// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "curves.h"

#include "adjust.h"
#include "thumbnails.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <algorithm>
#include <cmath>

static const std::array<QString, 4> kNames = { QStringLiteral("rgb"), QStringLiteral("r"), QStringLiteral("g"), QStringLiteral("b") };

ToneCurves ToneCurves::fromMap(const QVariantMap &adjust)
{
    ToneCurves t;
    const QVariantMap levels = adjust.value(QStringLiteral("levels")).toMap();
    const QVariantMap curves = adjust.value(QStringLiteral("curves")).toMap();
    auto unit = [](const QVariant &v) { return float(std::clamp(v.toDouble(), 0.0, 1.0)); };
    for (size_t i = 0; i < 4; ++i) {
        const QVariantList l = levels.value(kNames[i]).toList();
        if (l.size() == 5) {
            Levels &to = t.m_levels[i];
            to.black = unit(l[0]);
            to.gamma = float(std::clamp(l[1].toDouble(), 0.1, 10.0));
            to.white = std::max(unit(l[2]), to.black + 0.002f);
            to.lowest = unit(l[3]);
            to.highest = unit(l[4]);
            to.set = to.black != 0 || to.gamma != 1 || to.white != 1 || to.lowest != 0 || to.highest != 1;
            if (to.set) t.m_identity = false;
        }
        const QVariantList points = curves.value(kNames[i]).toList();
        Curve c;
        for (const QVariant &v : points) {
            const QVariantList p = v.toList();
            if (p.size() != 2)
                continue;
            const float x = unit(p[0]);
            if (!c.x.empty() && x < c.x.back() + 0.001f)
                continue;
            c.x.push_back(x);
            c.y.push_back(unit(p[1]));
        }
        const size_t n = c.x.size();
        if (n == 0 || (n == 2 && c.x[0] == 0 && c.y[0] == 0 && c.x[1] == 1 && c.y[1] == 1))
            continue;
        std::vector<float> step(n, 0.0f);
        for (size_t k = 0; k + 1 < n; ++k)
            step[k] = (c.y[k + 1] - c.y[k]) / (c.x[k + 1] - c.x[k]);
        c.slope.assign(n, 0.0f);
        if (n > 1) {
            c.slope[0] = step[0];
            c.slope[n - 1] = step[n - 2];
        }
        for (size_t k = 1; k + 1 < n; ++k)
            c.slope[k] = step[k - 1] * step[k] <= 0 ? 0 : (step[k - 1] + step[k]) / 2;
        for (size_t k = 0; k + 1 < n; ++k) {
            if (step[k] == 0) {
                c.slope[k] = c.slope[k + 1] = 0;
                continue;
            }
            const float a = c.slope[k] / step[k], b = c.slope[k + 1] / step[k], d = a * a + b * b;
            if (d > 9) {
                c.slope[k] = 3 / std::sqrt(d) * a * step[k];
                c.slope[k + 1] = 3 / std::sqrt(d) * b * step[k];
            }
        }
        t.m_curves[i] = std::move(c);
        t.m_identity = false;
    }
    return t;
}

float ToneCurves::level(int which, float v) const
{
    const Levels &l = m_levels[size_t(which)];
    if (!l.set)
        return v;
    v = std::clamp((v - l.black) / (l.white - l.black), 0.0f, 1.0f);
    return l.lowest + std::pow(v, 1 / l.gamma) * (l.highest - l.lowest);
}

float ToneCurves::curve(int which, float v) const
{
    const Curve &c = m_curves[size_t(which)];
    if (c.x.empty())
        return v;
    if (v <= c.x.front())
        return c.y.front();
    if (v >= c.x.back())
        return c.y.back();
    const size_t k = size_t(std::upper_bound(c.x.begin(), c.x.end(), v) - c.x.begin()) - 1;
    const float h = c.x[k + 1] - c.x[k], t = (v - c.x[k]) / h, t2 = t * t, t3 = t2 * t;
    return std::clamp((2 * t3 - 3 * t2 + 1) * c.y[k] + (t3 - 2 * t2 + t) * h * c.slope[k]
                          + (3 * t2 - 2 * t3) * c.y[k + 1] + (t3 - t2) * h * c.slope[k + 1], 0.0f, 1.0f);
}

float ToneCurves::at(int channel, float v) const
{
    v = curve(channel + 1, level(channel + 1, v));
    return curve(0, level(0, v));
}

// ---- For the panel ----

QVariantList Curves::line(const QVariantList &points, int n)
{
    const ToneCurves t = ToneCurves::fromMap({ { QStringLiteral("curves"), QVariantMap{ { kNames[0], points } } } });
    QVariantList out;
    out.reserve(n);
    for (int i = 0; i < n; ++i)
        out << t.curve(0, float(i) / float(std::max(1, n - 1)));
    return out;
}

// A small copy of the picture with the sliders applied, but no levels and curves. Sharpness
// goes by single pixels, which a small copy has none of.
QImage Curves::adjusted(const QString &path, const QVariantMap &adjust)
{
    if (path != m_path || m_thumb.isNull()) {
        m_path = path;
        m_thumb = Thumbnails::get(path, 256).convertToFormat(QImage::Format_RGBA8888);
    }
    QVariantMap sliders = adjust;
    for (const char *key : { "levels", "curves", "sharpness" })
        sliders.remove(QLatin1String(key));
    return applyAdjustments(m_thumb, Adjustments::fromMap(sliders)).convertToFormat(QImage::Format_RGBA8888);
}

QVariantList Curves::histogram(const QString &path, const QVariantMap &adjust)
{
    const QImage img = adjusted(path, adjust);
    if (img.isNull())
        return {};
    const ToneCurves t = ToneCurves::fromMap(adjust);
    constexpr int bins = 128;
    QVariantList out;
    for (int c = 0; c < 3; ++c) {
        std::array<double, 256> count{};
        for (int y = 0; y < img.height(); ++y) {
            const uchar *p = img.constScanLine(y);
            for (int x = 0; x < img.width(); ++x, p += 4)
                if (p[3] >= 128) ++count[p[c]];
        }
        std::array<double, bins> h{};
        for (int v = 0; v < 256; ++v) {
            // Spread over the two nearest bins, or stretched tones would come out as a comb.
            const float at = t.at(c, float(v) / 255) * (bins - 1);
            const int i = std::min(int(at), bins - 2);
            h[size_t(i)] += count[size_t(v)] * double(1 - (at - float(i)));
            h[size_t(i + 1)] += count[size_t(v)] * double(at - float(i));
        }
        std::array<double, bins> soft{};
        for (int i = 0; i < bins; ++i)
            soft[size_t(i)] = (h[size_t(std::max(0, i - 1))] + 2 * h[size_t(i)] + h[size_t(std::min(bins - 1, i + 1))]) / 4;
        // A few very common tones may run off the top.
        std::array<double, bins> sorted = soft;
        std::sort(sorted.begin(), sorted.end());
        const double top = std::max(sorted[bins - 4], sorted[bins - 1] / 4);
        QVariantList channel;
        for (double v : soft)
            channel << (top > 0 ? std::min(1.0, v / top) : 0.0);
        out << QVariant(channel);
    }
    return out;
}

QVariantList Curves::autoLevels(const QString &path, const QVariantMap &adjust, const QString &channel)
{
    const QImage img = adjusted(path, adjust);
    const ToneCurves t = ToneCurves::fromMap(adjust);
    std::array<qint64, 256> count{};
    qint64 all = 0;
    for (int c = 0; c < 3; ++c) {
        if (channel != kNames[0] && channel != kNames[size_t(c + 1)])
            continue;
        for (int y = 0; y < img.height(); ++y) {
            const uchar *p = img.constScanLine(y);
            for (int x = 0; x < img.width(); ++x, p += 4)
                if (p[3] >= 128) { ++count[size_t(std::lround(t.at(c, float(p[c]) / 255) * 255))]; ++all; }
        }
    }
    // Half a percent at each end may clip: single specks shouldn't decide.
    const qint64 spare = all / 200;
    int black = 0, white = 255;
    for (qint64 n = 0; black < 254 && (n += count[size_t(black)]) <= spare;) ++black;
    for (qint64 n = 0; white > black + 1 && (n += count[size_t(white)]) <= spare;) --white;
    if (all == 0 || white - black < 16) {   // empty, or one flat tone
        black = 0;
        white = 255;
    }
    return { black / 255.0, 1.0, white / 255.0, 0.0, 1.0 };
}

QString Curves::table(const QVariantMap &adjust)
{
    QVariantMap only;
    for (const char *key : { "levels", "curves" })
        if (adjust.contains(QLatin1String(key)))
            only.insert(QLatin1String(key), adjust.value(QLatin1String(key)));
    const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(only)).toJson(QJsonDocument::Compact);
    return QStringLiteral("image://curves/") + QString::fromLatin1(json.toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
}

QImage CurvesProvider::requestImage(const QString &id, QSize *size, const QSize &)
{
    const ToneCurves t = ToneCurves::fromMap(
        QJsonDocument::fromJson(QByteArray::fromBase64(id.toLatin1(), QByteArray::Base64UrlEncoding)).object().toVariantMap());
    QImage img(256, 1, QImage::Format_RGB32);
    auto *p = reinterpret_cast<QRgb *>(img.scanLine(0));
    for (int v = 0; v < 256; ++v) {
        auto out = [&](int c) { return int(std::lround(t.at(c, float(v) / 255) * 255)); };
        p[v] = qRgb(out(0), out(1), out(2));
    }
    if (size)
        *size = img.size();
    return img;
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "adjust.h"

#include <QColorSpace>

#include <algorithm>
#include <cmath>
#include <limits>
#include <thread>
#include <vector>

Adjustments Adjustments::fromMap(const QVariantMap &map)
{
    auto get = [&](const char *key) {
        return float(std::clamp(map.value(QLatin1String(key)).toDouble(), -100.0, 100.0) / 100.0);
    };
    Adjustments a;
    a.exposure = get("exposure");
    a.brightness = get("brightness");
    a.contrast = get("contrast");
    a.saturation = get("saturation");
    a.warmth = get("warmth");
    return a;
}

bool Adjustments::isIdentity() const
{
    return exposure == 0 && brightness == 0 && contrast == 0 && saturation == 0 && warmth == 0;
}

namespace {

// The per-channel part of the shader: exposure, warmth, brightness, contrast.
float channel(float c, float exposure, float warmGain, float brightness, float contrast)
{
    float lin = std::pow(c, 2.2f) * std::exp2(exposure * 2.0f) * warmGain;
    c = std::clamp(std::pow(std::max(lin, 0.0f), 1.0f / 2.2f), 0.0f, 1.0f);
    c = std::pow(c, std::exp2(-brightness));
    if (contrast >= 0)
        c = c + (c * c * (3 - 2 * c) - c) * contrast;
    else
        c = c + (0.5f - c) * (-contrast * 0.7f);
    return c;
}

template <typename T>
void run(QImage &img, const Adjustments &a)
{
    constexpr int levels = int(std::numeric_limits<T>::max()) + 1;
    constexpr float top = float(levels - 1);
    const float gains[3] = { 1 + 0.2f * a.warmth, 1 + 0.03f * a.warmth, 1 - 0.2f * a.warmth };
    // A table per channel; values stay 0..1 here.
    std::vector<float> lut(3 * levels);
    for (int ch = 0; ch < 3; ++ch)
        for (int v = 0; v < levels; ++v)
            lut[ch * levels + v] = channel(v / top, a.exposure, gains[ch], a.brightness, a.contrast);

    const float sat = 1 + a.saturation;
    const int w = img.width(), h = img.height();
    auto rows = [&](int from, int to) {
        for (int y = from; y < to; ++y) {
            T *p = reinterpret_cast<T *>(img.scanLine(y));
            for (int x = 0; x < w; ++x, p += 4) {
                const float r = lut[p[0]], g = lut[levels + p[1]], b = lut[2 * levels + p[2]];
                const float l = 0.2126f * r + 0.7152f * g + 0.0722f * b;
                auto out = [&](float c) {
                    return T(std::lround(std::clamp(l + (c - l) * sat, 0.0f, 1.0f) * top));
                };
                p[0] = out(r); p[1] = out(g); p[2] = out(b);
            }
        }
    };
    // Bands of rows on all cores.
    const int n = std::clamp(int(std::thread::hardware_concurrency()), 1, 16);
    std::vector<std::thread> threads;
    for (int i = 1; i < n; ++i)
        threads.emplace_back(rows, h * i / n, h * (i + 1) / n);
    rows(0, h / n);
    for (auto &t : threads)
        t.join();
}

} // namespace

QImage applyAdjustments(const QImage &image, const Adjustments &a)
{
    if (a.isIdentity() || image.isNull())
        return image;
    // Straight (not premultiplied) RGBA, so the colours are worked on as they are.
    const bool deep = image.depth() > 32 || image.format() == QImage::Format_Grayscale16;
    QImage img = image.convertToFormat(deep ? QImage::Format_RGBA64 : QImage::Format_RGBA8888);
    if (deep)
        run<quint16>(img, a);
    else
        run<quint8>(img, a);
    img.setColorSpace(image.colorSpace());
    return img;
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "adjust.h"

#include <QColorSpace>

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <memory>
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
    a.highlights = get("highlights");
    a.shadows = get("shadows");
    a.sharpness = get("sharpness");
    a.curves = ToneCurves::fromMap(map);
    return a;
}

bool Adjustments::isIdentity() const
{
    return exposure == 0 && brightness == 0 && contrast == 0 && saturation == 0 && warmth == 0
           && highlights == 0 && shadows == 0 && sharpness == 0 && curves.isIdentity();
}

namespace {

// Each function here has a twin in the shader.

// Exposure, warmth, brightness: per channel, so they fit in a table.
float channel(float c, float exposure, float warmGain, float brightness)
{
    float lin = std::pow(c, 2.2f) * std::exp2(exposure * 2.0f) * warmGain;
    c = std::clamp(std::pow(std::max(lin, 0.0f), 1.0f / 2.2f), 0.0f, 1.0f);
    return std::pow(c, std::exp2(-brightness));
}

float withContrast(float c, float contrast)
{
    if (contrast >= 0)
        return c + (c * c * (3 - 2 * c) - c) * contrast;
    return c + (0.5f - c) * (-contrast * 0.7f);
}

// Lifts or lowers the dark and the light end; black, white and the order of tones stay.
float tone(float l, float shadows, float highlights)
{
    const float d = 1 - l;
    return l + shadows * (shadows > 0 ? 1.9f : 0.95f) * l * d * d * d
             + highlights * (highlights > 0 ? 0.95f : 1.9f) * d * l * l * l;
}

float luma(float r, float g, float b) { return 0.2126f * r + 0.7152f * g + 0.0722f * b; }

// The blurred luma of an image (weighted by alpha, so see-through parts don't count), a
// row at a time: three samples `reach` apart each way, weighing 1 2 1.
template <typename T>
class BlurredLuma
{
public:
    BlurredLuma(const QImage &img, float reach)
        : m_img(img), m_w(img.width()), m_h(img.height()), m_reach(reach)
    {
        for (auto &r : m_rows)
            r.resize(size_t(m_w) * 2);
        m_out.resize(size_t(m_w));
    }
    const std::vector<float> &row(int y)
    {
        const float up = float(y) - m_reach, down = float(y) + m_reach;
        const int u = int(std::floor(up)), d = int(std::floor(down));
        const float uf = up - float(u), df = down - float(d);
        const float *a = across(u), *b = across(u + 1), *c = across(y), *e = across(d), *f = across(d + 1);
        for (size_t x = 0; x < size_t(m_w); ++x) {
            auto mix = [&](size_t i) {
                return 0.25f * (a[i] * (1 - uf) + b[i] * uf) + 0.5f * c[i] + 0.25f * (e[i] * (1 - df) + f[i] * df);
            };
            const float alpha = mix(2 * x + 1);
            m_out[x] = alpha > 0 ? mix(2 * x) / alpha : 0;
        }
        return m_out;
    }

private:
    static constexpr int kept = 24;  // more rows than the reach spans
    // One row blurred sideways: luma times alpha, and alpha.
    const float *across(int y)
    {
        y = std::clamp(y, 0, m_h - 1);
        std::vector<float> &out = m_rows[size_t(y % kept)];
        if (m_tags[size_t(y % kept)] == y)
            return out.data();
        m_tags[size_t(y % kept)] = y;
        constexpr float top = float(std::numeric_limits<T>::max());
        const T *p = reinterpret_cast<const T *>(m_img.constScanLine(y));
        m_line.resize(size_t(m_w) * 2);
        for (size_t x = 0; x < size_t(m_w); ++x, p += 4) {
            const float alpha = p[3] / top;
            m_line[2 * x] = luma(p[0], p[1], p[2]) / top * alpha;
            m_line[2 * x + 1] = alpha;
        }
        const int whole = int(std::floor(m_reach));
        const float part = m_reach - float(whole);
        for (int x = 0; x < m_w; ++x) {
            const size_t l0 = size_t(std::max(0, x - whole)), l1 = size_t(std::max(0, x - whole - 1));
            const size_t r0 = size_t(std::min(m_w - 1, x + whole)), r1 = size_t(std::min(m_w - 1, x + whole + 1));
            for (size_t i = 0; i < 2; ++i)
                out[2 * size_t(x) + i] = 0.5f * m_line[2 * size_t(x) + i]
                    + 0.25f * (m_line[2 * l0 + i] * (1 - part) + m_line[2 * l1 + i] * part)
                    + 0.25f * (m_line[2 * r0 + i] * (1 - part) + m_line[2 * r1 + i] * part);
        }
        return out.data();
    }

    const QImage &m_img;
    int m_w, m_h;
    float m_reach;
    std::array<std::vector<float>, kept> m_rows;
    std::array<int, kept> m_tags = [] { std::array<int, kept> t{}; t.fill(-1); return t; }();
    std::vector<float> m_line, m_out;
};

template <typename T>
void run(QImage &img, const Adjustments &a, float reach)
{
    constexpr int levels = int(std::numeric_limits<T>::max()) + 1;
    constexpr float top = float(levels - 1);
    const float gains[3] = { 1 + 0.2f * a.warmth, 1 + 0.03f * a.warmth, 1 - 0.2f * a.warmth };
    // A table per channel; values stay 0..1 here.
    std::vector<float> lut(size_t(3 * levels));
    for (int ch = 0; ch < 3; ++ch)
        for (int v = 0; v < levels; ++v)
            lut[size_t(ch * levels + v)] = channel(v / top, a.exposure, gains[ch], a.brightness);

    const float sat = 1 + a.saturation;
    const float sharp = a.sharpness > 0 ? 2.2f * a.sharpness : a.sharpness;
    // Levels and curves, as a table as well; read between its entries.
    const bool curved = !a.curves.isIdentity();
    constexpr int fine = levels > 256 ? 16384 : 1024;
    std::vector<float> bent(curved ? size_t(3 * (fine + 1)) : 0);
    if (curved)
        for (int ch = 0; ch < 3; ++ch)
            for (int v = 0; v <= fine; ++v)
                bent[size_t(ch * (fine + 1) + v)] = a.curves.at(ch, float(v) / fine);
    const bool tones = a.shadows != 0 || a.highlights != 0;
    const int w = img.width(), h = img.height();
    // Sharpness looks at neighbours, which have to be the original ones.
    const QImage before = sharp != 0 ? img : QImage();
    img.detach();
    uchar *bits = img.bits();
    const qsizetype stride = img.bytesPerLine();
    auto rows = [&](int from, int to) {
        std::unique_ptr<BlurredLuma<T>> blurred;
        if (sharp != 0)
            blurred = std::make_unique<BlurredLuma<T>>(before, reach);
        // The table between two entries, for values that aren't whole after sharpening.
        auto at = [&](int ch, float v) {
            v = std::clamp(v, 0.0f, top);
            const int i = std::min(int(v), levels - 2);
            const float *t = lut.data() + ch * levels + i;
            return t[0] + (t[1] - t[0]) * (v - float(i));
        };
        for (int y = from; y < to; ++y) {
            T *p = reinterpret_cast<T *>(bits + y * stride);
            const float *soft = blurred ? blurred->row(y).data() : nullptr;
            for (int x = 0; x < w; ++x, p += 4) {
                float r, g, b;
                if (soft) {
                    const float d = std::clamp((luma(p[0], p[1], p[2]) / top - soft[x]) * sharp, -0.25f, 0.25f) * top;
                    r = at(0, p[0] + d); g = at(1, p[1] + d); b = at(2, p[2] + d);
                } else {
                    r = lut[p[0]]; g = lut[size_t(levels + p[1])]; b = lut[size_t(2 * levels + p[2])];
                }
                if (tones) {
                    const float l = luma(r, g, b);
                    const float k = tone(l, a.shadows, a.highlights) / std::max(l, 0.0001f);
                    r = std::min(r * k, 1.0f); g = std::min(g * k, 1.0f); b = std::min(b * k, 1.0f);
                }
                if (a.contrast != 0) {
                    r = withContrast(r, a.contrast); g = withContrast(g, a.contrast); b = withContrast(b, a.contrast);
                }
                const float l = luma(r, g, b);
                auto out = [&](int ch, float c) {
                    c = std::clamp(l + (c - l) * sat, 0.0f, 1.0f);
                    if (curved) {
                        const float at = c * fine;
                        const int i = std::min(int(at), fine - 1);
                        const float *t = bent.data() + ch * (fine + 1) + i;
                        c = t[0] + (t[1] - t[0]) * (at - float(i));
                    }
                    return T(std::lround(c * top));
                };
                p[0] = out(0, r); p[1] = out(1, g); p[2] = out(2, b);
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

float sharpnessReach(int longest)
{
    return std::clamp(float(longest) / 2500.0f, 1.0f, 8.0f);
}

QImage applyAdjustments(const QImage &image, const Adjustments &a, int longest)
{
    if (a.isIdentity() || image.isNull())
        return image;
    // Straight (not premultiplied) RGBA, so the colours are worked on as they are.
    const bool deep = image.depth() > 32 || image.format() == QImage::Format_Grayscale16;
    QImage img = image.convertToFormat(deep ? QImage::Format_RGBA64 : QImage::Format_RGBA8888);
    const float reach = sharpnessReach(longest > 0 ? longest : std::max(image.width(), image.height()));
    if (deep)
        run<quint16>(img, a, reach);
    else
        run<quint8>(img, a, reach);
    img.setColorSpace(image.colorSpace());
    return img;
}

QVariantMap autoAdjustments(const QImage &image)
{
    const QImage img = image.convertToFormat(QImage::Format_RGBA8888);
    std::vector<float> l;
    l.reserve(size_t(img.width()) * size_t(img.height()));
    double colour = 0;
    for (int y = 0; y < img.height(); ++y) {
        const uchar *p = img.constScanLine(y);
        for (int x = 0; x < img.width(); ++x, p += 4) {
            if (p[3] < 128)
                continue;
            l.push_back(luma(p[0], p[1], p[2]) / 255);
            const int hi = std::max({ p[0], p[1], p[2] }), lo = std::min({ p[0], p[1], p[2] });
            colour += hi > 0 ? double(hi - lo) / hi : 0;
        }
    }
    if (l.size() < 16)
        return {};
    std::sort(l.begin(), l.end());
    auto part = [&](double f) { return l[size_t(f * double(l.size() - 1))]; };
    auto below = [&](float v) { return double(std::lower_bound(l.begin(), l.end(), v) - l.begin()) / double(l.size()); };
    colour /= double(l.size());
    // One flat tone over much of it: a screenshot, a drawing or a document, not a photo.
    // Those are as light or dark as they were meant to be.
    for (float v = 0; v <= 1; v += 1 / 255.0f)
        if (below(v + 1.5f / 255) - below(v - 1.5f / 255) > 0.4)
            return {};

    Adjustments a;
    // Too dark altogether: bring the brightest parts close to white. Only part of the
    // way, so an evening stays an evening.
    const float white = std::max(part(0.99), 0.05f);
    if (white < 0.93f)
        a.exposure = std::min(0.4f, 0.7f * std::log2(std::pow(0.96f / white, 2.2f)) / 2);
    auto exposed = [&](float v) { return std::min(1.0f, std::pow(std::pow(v, 2.2f) * std::exp2(2 * a.exposure), 1 / 2.2f)); };
    // The middle, halfway towards medium grey.
    const float mid = std::clamp(exposed(part(0.5)), 0.03f, 0.97f);
    const float goal = mid + (0.46f - mid) * 0.5f;
    a.brightness = std::clamp(0.6f * -std::log2(std::log(goal) / std::log(mid)), -0.2f, 0.35f);
    // A flat, hazy picture gets contrast.
    const float range = exposed(part(0.95)) - exposed(part(0.05));
    a.contrast = std::clamp((0.72f - range) * 0.8f, 0.0f, 0.4f);
    // Much of it very light or very dark: bring some detail back there.
    a.highlights = -float(std::clamp((1 - below(0.9f) - 0.04) * 1.5, 0.0, 0.5));
    a.shadows = float(std::clamp((below(0.12f) - 0.08) * 1.1, 0.0, 0.4));
    // Pale, but not a black and white photo.
    if (colour > 0.04 && colour < 0.3)
        a.saturation = float(0.15 * (0.3 - colour) / 0.26);

    QVariantMap out;
    auto put = [&](const char *key, float v) {
        const int n = int(std::lround(v * 100));
        if (std::abs(n) >= 3)
            out.insert(QLatin1String(key), n);
    };
    put("exposure", a.exposure);
    put("brightness", a.brightness);
    put("contrast", a.contrast);
    put("highlights", a.highlights);
    put("shadows", a.shadows);
    put("saturation", a.saturation);
    return out;
}

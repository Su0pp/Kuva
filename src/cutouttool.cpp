// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "cutouttool.h"

#include "colours.h"

#include <onnxruntime_c_api.h>

#include <QColorSpace>
#include <QCoreApplication>
#include <QImageReader>
#include <QImageWriter>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <limits>
#include <numeric>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

constexpr int kSide = 1024;     // what the model looks at

const OrtApi *engine()
{
    void *lib = nullptr;
    for (const char *name : { "libonnxruntime.so.1", "libonnxruntime.so" })
        if (!lib) lib = dlopen(name, RTLD_NOW | RTLD_LOCAL);
    if (!lib)
        return nullptr;
    using GetBase = const OrtApiBase *(*)();
    const auto base = reinterpret_cast<GetBase>(dlsym(lib, "OrtGetApiBase"));
    return base ? base()->GetApi(ORT_API_VERSION) : nullptr;
}

// One channel, w × h.
struct Plane
{
    int w = 0, h = 0;
    std::vector<float> v;
    Plane() = default;
    Plane(int width, int height) : w(width), h(height), v(size_t(width) * size_t(height)) {}
    float *row(int y) { return v.data() + size_t(y) * size_t(w); }
    const float *row(int y) const { return v.data() + size_t(y) * size_t(w); }
    float at(float x, float y) const    // between its pixels' middles
    {
        x = std::clamp(x, 0.0f, float(w - 1));
        y = std::clamp(y, 0.0f, float(h - 1));
        const int x0 = int(x), y0 = int(y), x1 = std::min(x0 + 1, w - 1), y1 = std::min(y0 + 1, h - 1);
        const float fx = x - float(x0), fy = y - float(y0);
        const float *a = row(y0), *b = row(y1);
        return (a[x0] * (1 - fx) + a[x1] * fx) * (1 - fy) + (b[x0] * (1 - fx) + b[x1] * fx) * fy;
    }
};

// Mean over (2r + 1)², smaller at the edges.
Plane blurred(const Plane &in, int r)
{
    Plane tmp(in.w, in.h), out(in.w, in.h);
    for (int y = 0; y < in.h; ++y) {
        const float *s = in.row(y);
        float *d = tmp.row(y);
        double sum = 0;
        for (int x = 0; x < std::min(r, in.w); ++x) sum += s[x];
        for (int x = 0; x < in.w; ++x) {
            if (x + r < in.w) sum += s[x + r];
            if (x - r - 1 >= 0) sum -= s[x - r - 1];
            d[x] = float(sum / (std::min(x + r, in.w - 1) - std::max(x - r, 0) + 1));
        }
    }
    std::vector<double> sums(size_t(in.w), 0.0);
    for (int y = 0; y < std::min(r, in.h); ++y)
        for (int x = 0; x < in.w; ++x) sums[size_t(x)] += tmp.row(y)[x];
    for (int y = 0; y < in.h; ++y) {
        const float *add = y + r < in.h ? tmp.row(y + r) : nullptr;
        const float *sub = y - r - 1 >= 0 ? tmp.row(y - r - 1) : nullptr;
        const double n = std::min(y + r, in.h - 1) - std::max(y - r, 0) + 1;
        float *d = out.row(y);
        for (int x = 0; x < in.w; ++x) {
            if (add) sums[size_t(x)] += add[x];
            if (sub) sums[size_t(x)] -= sub[x];
            d[x] = float(sums[size_t(x)] / n);
        }
    }
    return out;
}

template <typename F>
Plane combine(const Plane &a, const Plane &b, F f)
{
    Plane out(a.w, a.h);
    for (size_t i = 0; i < out.v.size(); ++i) out.v[i] = f(a.v[i], b.v[i]);
    return out;
}

struct Failure : std::runtime_error { using std::runtime_error::runtime_error; };

// How much each place belongs to the subject, 0 to 1; kSide × kSide whatever the shape.
Plane subject(const OrtApi *ort, const char *model, const QImage &srgb)
{
    auto check = [ort](OrtStatus *s) {
        if (!s) return;
        const std::string what = ort->GetErrorMessage(s);
        ort->ReleaseStatus(s);
        throw Failure(what);
    };
    // (Nothing is released: the process is about to end.)
    OrtEnv *env = nullptr;
    OrtSessionOptions *options = nullptr;
    OrtSession *session = nullptr;
    check(ort->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "kuva", &env));
    check(ort->CreateSessionOptions(&options));
    check(ort->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL));
    // Its memory pool keeps more than it uses.
    check(ort->DisableCpuMemArena(options));
    check(ort->CreateSession(env, model, options, &session));

    const QImage in = srgb.scaled(kSide, kSide, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB888);
    int top = 1;
    for (int y = 0; y < kSide; ++y)
        top = std::max(top, int(*std::max_element(in.constScanLine(y), in.constScanLine(y) + 3 * kSide)));
    constexpr size_t area = size_t(kSide) * kSide;
    std::vector<float> data(3 * area);
    for (int y = 0; y < kSide; ++y) {
        const uchar *p = in.constScanLine(y);
        for (int x = 0; x < kSide; ++x)
            for (size_t c = 0; c < 3; ++c)
                data[c * area + size_t(y * kSide + x)] = float(*p++) / float(top) - 0.5f;
    }

    OrtMemoryInfo *memory = nullptr;
    OrtAllocator *alloc = nullptr;
    OrtValue *input = nullptr, *output = nullptr;
    const int64_t shape[] = { 1, 3, kSide, kSide };
    char *inName = nullptr, *outName = nullptr;
    check(ort->CreateCpuMemoryInfo(OrtDeviceAllocator, OrtMemTypeDefault, &memory));
    check(ort->GetAllocatorWithDefaultOptions(&alloc));
    check(ort->SessionGetInputName(session, 0, alloc, &inName));
    check(ort->SessionGetOutputName(session, 0, alloc, &outName));
    check(ort->CreateTensorWithDataAsOrtValue(memory, data.data(), data.size() * sizeof(float), shape, 4,
                                              ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &input));
    check(ort->Run(session, nullptr, &inName, &input, 1, &outName, 1, &output));

    OrtTensorTypeAndShapeInfo *info = nullptr;
    size_t count = 0;
    float *result = nullptr;
    check(ort->GetTensorTypeAndShape(output, &info));
    check(ort->GetTensorShapeElementCount(info, &count));
    check(ort->GetTensorMutableData(output, reinterpret_cast<void **>(&result)));
    if (count != area)
        throw Failure("Unexpected model output");
    Plane mask(kSide, kSide);
    std::copy(result, result + area, mask.v.begin());
    return mask;
}

// The model sees a small picture; this finds the exact edges in the full one, and takes the
// old background's colour out of what is half see-through, such as hair.
template <typename T>
void cut(QImage &img, const QImage &small, Plane mask)
{
    const int w = small.width(), h = small.height();
    Plane alpha(w, h), light(w, h);
    std::array<Plane, 3> colour{ Plane(w, h), Plane(w, h), Plane(w, h) };
    for (int y = 0; y < h; ++y) {
        const uchar *p = small.constScanLine(y);
        for (int x = 0; x < w; ++x, p += 4) {
            alpha.row(y)[x] = mask.at((float(x) + 0.5f) * float(mask.w) / float(w) - 0.5f, (float(y) + 0.5f) * float(mask.h) / float(h) - 0.5f);
            for (size_t c = 0; c < 3; ++c) colour[c].row(y)[x] = float(p[c]) / 255;
            light.row(y)[x] = 0.299f * colour[0].row(y)[x] + 0.587f * colour[1].row(y)[x] + 0.114f * colour[2].row(y)[x];
        }
    }
    // Guided filter: nearby, alpha is taken as a times the light plus b.
    const int r = std::max(2, std::max(w, h) / 256);
    auto times = [](float a, float b) { return a * b; };
    const Plane meanI = blurred(light, r), meanP = blurred(alpha, r);
    const Plane meanII = blurred(combine(light, light, times), r), meanIP = blurred(combine(light, alpha, times), r);
    Plane a(w, h), b(w, h);
    for (size_t i = 0; i < a.v.size(); ++i) {
        a.v[i] = (meanIP.v[i] - meanI.v[i] * meanP.v[i]) / (meanII.v[i] - meanI.v[i] * meanI.v[i] + 1e-3f);
        b.v[i] = meanP.v[i] - a.v[i] * meanI.v[i];
    }
    a = blurred(a, r);
    b = blurred(b, r);

    // What colour the subject and the background have around each place, going by the parts
    // that are surely one or the other.
    const int far = std::max(4, std::max(w, h) / 50);
    Plane isFore(w, h), isBack(w, h);
    for (size_t i = 0; i < alpha.v.size(); ++i) {
        isFore.v[i] = std::clamp((alpha.v[i] - 0.85f) * 10, 0.0f, 1.0f);
        isBack.v[i] = std::clamp((0.15f - alpha.v[i]) * 10, 0.0f, 1.0f);
    }
    const Plane foreSum = blurred(isFore, far), backSum = blurred(isBack, far);
    std::array<Plane, 3> fore, back;
    auto mean = [](float sum, float n) { return n > 1e-4f ? sum / n : 0; };
    for (size_t c = 0; c < 3; ++c) {
        fore[c] = combine(blurred(combine(colour[c], isFore, times), far), foreSum, mean);
        back[c] = combine(blurred(combine(colour[c], isBack, times), far), backSum, mean);
    }
    // How uneven those surroundings are: on foliage or gravel a single pixel's colour says little.
    auto spread = [&](const Plane &where, const Plane &sum) {
        const Plane one = combine(blurred(combine(light, where, times), far), sum, mean);
        const Plane two = combine(blurred(combine(combine(light, light, times), where, times), far), sum, mean);
        return combine(two, one, [](float t, float o) { return std::max(0.0f, t - o * o); });
    };
    const Plane uneven = combine(spread(isBack, backSum), spread(isFore, foreSum), [](float x, float y) { return 14 * x + 2 * y; });

    constexpr float top = float(std::numeric_limits<T>::max());
    const float sx = float(w) / float(img.width()), sy = float(h) / float(img.height());
    for (int y = 0; y < img.height(); ++y) {
        T *p = reinterpret_cast<T *>(img.scanLine(y));
        const float my = (float(y) + 0.5f) * sy - 0.5f;
        for (int x = 0; x < img.width(); ++x, p += 4) {
            const float mx = (float(x) + 0.5f) * sx - 0.5f;
            const float l = (0.299f * p[0] + 0.587f * p[1] + 0.114f * p[2]) / top;
            // Nearly in and nearly out are in and out.
            float o = std::clamp((a.at(mx, my) * l + b.at(mx, my) - 0.04f) / 0.92f, 0.0f, 1.0f);
            if (o > 0 && o < 1 && foreSum.at(mx, my) > 0.004f && backSum.at(mx, my) > 0.004f) {
                // Where the two colours differ, how far this one is from the background to the
                // subject tells more about a hair than the model can.
                float f[3], g[3], along = 0, apart = 0;
                for (size_t c = 0; c < 3; ++c) {
                    f[c] = fore[c].at(mx, my);
                    g[c] = back[c].at(mx, my);
                    along += (p[c] / top - g[c]) * (f[c] - g[c]);
                    apart += (f[c] - g[c]) * (f[c] - g[c]);
                }
                const float unsure = std::min(1.0f, 4 * o * (1 - o) * 1.5f);
                const float seen = std::clamp((along / (apart + 1e-4f) - 0.12f) / 0.7f, 0.0f, 1.0f);
                o += (seen - o) * unsure * apart / (apart + 0.03f + uneven.at(mx, my));
                for (size_t c = 0; c < 3 && o > 0; ++c) {
                    // The background's share taken out; where little is left, the subject's colour.
                    const float now = p[c] / top, clean = std::clamp((now - (1 - o) * g[c]) / o, 0.0f, 1.0f);
                    const float trust = std::min(1.0f, o * 1.6f);
                    p[c] = T(std::lround((f[c] + (clean - f[c]) * trust) * top));
                }
            }
            p[3] = T(std::lround(p[3] * o));
            if (p[3] == 0) p[0] = p[1] = p[2] = 0;
        }
    }
}

int work(const char *model, const QString &from, const QString &to)
{
    const OrtApi *ort = engine();
    if (!ort)
        return CutoutTool::NoEngine;
    QImageReader::setAllocationLimit(2048);
    QImageReader reader(from);
    reader.setDecideFormatFromContent(true);
    reader.setAutoTransform(true);
    QImage img = reader.read();
    if (img.isNull())
        throw Failure(reader.errorString().toStdString());
    const bool deep = img.depth() > 32 || img.format() == QImage::Format_Grayscale16;

    // A smaller copy to find the edges in; the full picture is only touched at the end.
    QImage small = img.width() > 2048 || img.height() > 2048 ? img.scaled(2048, 2048, Qt::KeepAspectRatio, Qt::SmoothTransformation) : img;
    small = toSrgb(small).convertToFormat(QImage::Format_RGBA8888);
    Plane mask = subject(ort, model, small);
    // Hardly sure of anything: there is no subject.
    const float most = *std::max_element(mask.v.begin(), mask.v.end());
    const double sum = std::accumulate(mask.v.begin(), mask.v.end(), 0.0) / double(mask.v.size());
    std::fprintf(stderr, "subject: %.3f at most, %.4f of the picture\n", double(most), sum);
    if (most < 0.5f || sum < 0.0005)
        return CutoutTool::NoSubject;

    const QColorSpace space = img.colorSpace();
    small = (small.size() == img.size() ? img : img.scaled(small.size(), Qt::IgnoreAspectRatio, Qt::SmoothTransformation)).convertToFormat(QImage::Format_RGBA8888);
    img = img.convertToFormat(deep ? QImage::Format_RGBA64 : QImage::Format_RGBA8888);
    if (deep) cut<quint16>(img, small, std::move(mask));
    else cut<quint8>(img, small, std::move(mask));
    img.setColorSpace(space);

    QImageWriter writer(to, "png");
    writer.setCompression(1);
    if (!writer.write(img))
        throw Failure(writer.errorString().toStdString());
    return CutoutTool::Done;
}

} // namespace

bool CutoutTool::run(int argc, char **argv, int *code)
{
    if (argc < 3 || std::strcmp(argv[1], "--cut-out") != 0)
        return false;
    if (argc == 3) {
        *code = engine() ? Done : NoEngine;
        return true;
    }
    *code = Failed;
    if (argc != 5)
        return true;
    QCoreApplication app(argc, argv);
    try {
        *code = work(argv[2], QString::fromLocal8Bit(argv[3]), QString::fromLocal8Bit(argv[4]));
    } catch (const std::exception &e) {
        std::fprintf(stderr, "%s\n", e.what());
    }
    return true;
}

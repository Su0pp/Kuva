// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "cutouttool.h"

#include "colours.h"

#include <onnxruntime_c_api.h>

#include <QColorSpace>
#include <QCoreApplication>
#include <QFile>
#include <QImageReader>
#include <QImageWriter>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QPainterPath>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <limits>
#include <memory>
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

// (Nothing is released: the process is about to end.)
class Model
{
public:
    Model(const OrtApi *api, const QByteArray &path);
    // How much each place belongs to the subject, 0 to 1; kSide × kSide whatever the shape.
    Plane subject(const QImage &srgb) const;

private:
    void check(OrtStatus *s) const
    {
        if (!s) return;
        const std::string what = ort->GetErrorMessage(s);
        ort->ReleaseStatus(s);
        throw Failure(what);
    }
    const OrtApi *ort;
    OrtSession *session = nullptr;
};

Model::Model(const OrtApi *api, const QByteArray &path) : ort(api)
{
    OrtEnv *env = nullptr;
    OrtSessionOptions *options = nullptr;
    check(ort->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "kuva", &env));
    check(ort->CreateSessionOptions(&options));
    check(ort->SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL));
    // Its memory pool keeps more than it uses.
    check(ort->DisableCpuMemArena(options));
    check(ort->CreateSession(env, path.constData(), options, &session));
}

Plane Model::subject(const QImage &srgb) const
{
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
    const int far = std::max(4, std::max(w, h) / 22);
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

QImage shrunk(const QImage &img)
{
    return img.width() > 2048 || img.height() > 2048 ? img.scaled(2048, 2048, Qt::KeepAspectRatio, Qt::SmoothTransformation) : img;
}

// A loop as drawn, smoothed through the middles between its points.
QPainterPath loopPath(const QJsonArray &points)
{
    QList<QPointF> p;
    for (qsizetype i = 0; i + 1 < points.size(); i += 2)
        p << QPointF(points.at(i).toDouble(), points.at(i + 1).toDouble());
    QPainterPath path;
    path.setFillRule(Qt::WindingFill);
    if (p.size() < 3)
        return path;
    path.moveTo((p.last() + p.first()) / 2);
    for (qsizetype i = 0; i < p.size(); ++i)
        path.quadTo(p.at(i), (p.at(i) + p.at((i + 1) % p.size())) / 2);
    path.closeSubpath();
    return path;
}

// 1 inside the loop, over `area` of the picture.
Plane inside(const QPainterPath &loop, const QRect &area, const QSize &size)
{
    QImage img(size, QImage::Format_Grayscale8);
    img.fill(Qt::black);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.scale(double(size.width()) / area.width(), double(size.height()) / area.height());
    p.translate(-area.topLeft());
    p.fillPath(loop, Qt::white);
    p.end();
    Plane out(size.width(), size.height());
    for (int y = 0; y < out.h; ++y)
        for (int x = 0; x < out.w; ++x) out.row(y)[x] = float(img.constScanLine(y)[x]) / 255;
    return out;
}

// The loop's surroundings: `margin` (of its longer side) more on each side, and never a
// narrow strip, which the model would see out of shape.
QRect around(const QRectF &loop, double margin, const QRect &picture)
{
    const double side = std::max(loop.width(), loop.height());
    const double dx = margin * side + std::max(0.0, (0.75 * side - loop.width()) / 2);
    const double dy = margin * side + std::max(0.0, (0.75 * side - loop.height()) / 2);
    return loop.adjusted(-dx, -dy, dx, dy).toAlignedRect().intersected(picture);
}

// Takes away the pieces of a mask that are apart from the main one and lie mostly outside
// the loop: neighbours it brushed against. False when there is nothing worth keeping.
bool dropNeighbours(Plane &mask, const Plane &loop)
{
    const int w = mask.w, h = mask.h;
    std::vector<int> label(mask.v.size(), 0);
    struct Piece { double in = 0, all = 0; };
    std::vector<Piece> pieces(1);
    std::vector<int> todo;
    for (int start = 0; start < w * h; ++start) {
        if (label[size_t(start)] || mask.v[size_t(start)] < 0.4f) continue;
        const int id = int(pieces.size());
        pieces.emplace_back();
        todo.assign(1, start);
        label[size_t(start)] = id;
        while (!todo.empty()) {
            const int i = todo.back(), x = i % w;
            todo.pop_back();
            pieces.back().all += double(mask.v[size_t(i)]);
            pieces.back().in += double(mask.v[size_t(i)] * loop.v[size_t(i)]);
            for (const int n : { x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i - w, i + w })
                if (n >= 0 && n < w * h && !label[size_t(n)] && mask.v[size_t(n)] >= 0.4f) { label[size_t(n)] = id; todo.push_back(n); }
        }
    }
    double area = 0;
    for (float v : loop.v) area += double(v);
    size_t main = 0;
    for (size_t i = 1; i < pieces.size(); ++i)
        if (pieces[i].in > pieces[main].in) main = i;
    if (pieces[main].in < 0.02 * area)
        return false;
    // Their soft edges go along, but not into what stays.
    Plane gone(w, h), stays(w, h);
    for (size_t i = 0; i < label.size(); ++i) {
        const size_t id = size_t(label[i]);
        if (id == 0) continue;
        const bool keep = id == main || pieces[id].in > 0.6 * pieces[id].all;
        (keep ? stays : gone).v[i] = 1;
    }
    const Plane near = blurred(gone, 8), nearStays = blurred(stays, 8);
    for (size_t i = 0; i < label.size(); ++i)
        if (gone.v[i] > 0 || (stays.v[i] == 0 && near.v[i] > nearStays.v[i])) mask.v[i] = 0;
    return true;
}

// What is inside the loop. False: nothing stood out, all of it was kept.
template <typename T>
bool cutAround(QImage &img, const QImage &srgb, const QPainterPath &loop, const Model *model, QRect *done)
{
    const QRectF box = loop.boundingRect();
    const QRect area = model ? around(box, 0.15, img.rect()) : box.toAlignedRect().adjusted(-1, -1, 1, 1).intersected(img.rect());
    *done = area;
    if (area.width() < 2 || area.height() < 2)
        throw Failure("Nothing inside the loop");
    QImage part = img.copy(area);
    bool found = false;
    if (model) {
        // The close view tells what belongs to it, a wider one how firmly: up close, what
        // touches the edge of the view comes out faint.
        const double sx = double(srgb.width()) / img.width(), sy = double(srgb.height()) / img.height();
        auto view = [&](const QRect &r) {
            // From the full picture when the smaller copy has too little of it.
            return std::max(r.width() * sx, r.height() * sy) >= kSide || sx >= 1
                ? srgb.copy(QRectF(r.x() * sx, r.y() * sy, r.width() * sx, r.height() * sy).toAlignedRect())
                : toSrgb(img.copy(r));
        };
        Plane mask = model->subject(view(area));
        const QRect wide = around(box, 0.5, img.rect());
        const Plane firm = model->subject(view(wide));
        for (int y = 0; y < mask.h; ++y)
            for (int x = 0; x < mask.w; ++x) {
                const float px = float(area.x()) + (float(x) + 0.5f) / kSide * float(area.width());
                const float py = float(area.y()) + (float(y) + 0.5f) / kSide * float(area.height());
                const float f = firm.at((px - float(wide.x())) / float(wide.width()) * kSide - 0.5f, (py - float(wide.y())) / float(wide.height()) * kSide - 0.5f);
                float &m = mask.row(y)[x];
                const float t = std::clamp((m - 0.05f) / 0.3f, 0.0f, 1.0f);
                m = std::max(m, f * t * t * (3 - 2 * t));

            }
        // There is something here, or it wouldn't have been drawn around: what is faint gets
        // firmer, but not at the edges, where faint means hair.
        const Plane nearby = blurred(mask, 14);
        for (size_t i = 0; i < mask.v.size(); ++i) {
            const float t = std::clamp((nearby.v[i] - 0.4f) / 0.25f, 0.0f, 1.0f);
            mask.v[i] += (std::clamp((mask.v[i] - 0.06f) / 0.6f, 0.0f, 1.0f) - mask.v[i]) * t;
        }
        found = dropNeighbours(mask, inside(loop, area, QSize(kSide, kSide)));
        if (found)
            cut<T>(part, shrunk(part).convertToFormat(QImage::Format_RGBA8888), std::move(mask));
    }
    const Plane shape = inside(loop, area, area.size());
    for (int y = 0; y < part.height(); ++y) {
        T *p = reinterpret_cast<T *>(part.scanLine(y));
        const float *s = shape.row(y);
        for (int x = 0; x < part.width(); ++x, p += 4) {
            p[3] = T(std::lround(float(p[3]) * s[x]));
            if (p[3] == 0) p[0] = p[1] = p[2] = 0;
        }
    }
    img = part;
    return found || !model;
}

// Puts `part` on `base` at `at`, each pixel from whichever shows more.
template <typename T>
void merge(QImage &base, const QImage &part, QPoint at)
{
    for (int y = 0; y < part.height(); ++y) {
        const T *p = reinterpret_cast<const T *>(part.constScanLine(y));
        T *b = reinterpret_cast<T *>(base.scanLine(y + at.y())) + 4 * at.x();
        for (int x = 0; x < part.width(); ++x, p += 4, b += 4)
            if (p[3] > b[3]) std::copy(p, p + 4, b);
    }
}

QImage readImage(const QString &path)
{
    QImageReader reader(path);
    reader.setDecideFormatFromContent(true);
    reader.setAutoTransform(true);
    const QImage img = reader.read();
    if (img.isNull())
        throw Failure(reader.errorString().toStdString());
    return img;
}

int work(const QJsonObject &job)
{
    const QPainterPath loop = loopPath(job.value(QLatin1String("loop")).toArray());
    const bool exact = job.value(QLatin1String("exact")).toBool() && !loop.isEmpty();
    const OrtApi *ort = exact ? nullptr : engine();
    if (!ort && !exact)
        return CutoutTool::NoEngine;
    QImageReader::setAllocationLimit(2048);
    QImage img = readImage(job.value(QLatin1String("picture")).toString());
    const bool deep = img.depth() > 32 || img.format() == QImage::Format_Grayscale16;
    const QImage::Format format = deep ? QImage::Format_RGBA64 : QImage::Format_RGBA8888;
    const QColorSpace space = img.colorSpace();
    // A smaller copy for the model; the full picture is only touched at the end.
    const QImage srgb = exact ? QImage() : toSrgb(shrunk(img)).convertToFormat(QImage::Format_RGBA8888);
    std::unique_ptr<Model> model;
    if (!exact)
        model = std::make_unique<Model>(ort, QFile::encodeName(job.value(QLatin1String("model")).toString()));

    int code = CutoutTool::Done;
    if (loop.isEmpty()) {
        Plane mask = model->subject(srgb);
        // Hardly sure of anything: there is no subject.
        const float most = *std::max_element(mask.v.begin(), mask.v.end());
        const double sum = std::accumulate(mask.v.begin(), mask.v.end(), 0.0) / double(mask.v.size());
        if (most < 0.5f || sum < 0.0005)
            return CutoutTool::NoSubject;
        const QImage small = shrunk(img).convertToFormat(QImage::Format_RGBA8888);
        img = img.convertToFormat(format);
        if (deep) cut<quint16>(img, small, std::move(mask));
        else cut<quint8>(img, small, std::move(mask));
    } else {
        const QString basePath = job.value(QLatin1String("base")).toString();
        const QSize size = img.size();
        QRect at;
        img = img.convertToFormat(format);
        img.setColorSpace(space);
        const bool found = deep ? cutAround<quint16>(img, srgb, loop, model.get(), &at) : cutAround<quint8>(img, srgb, loop, model.get(), &at);
        if (!found)
            code = CutoutTool::KeptLoop;
        QImage whole;
        if (basePath.isEmpty()) {
            whole = QImage(size, format);
            whole.fill(Qt::transparent);
        } else {
            whole = readImage(basePath).convertToFormat(format);
            if (whole.size() != size)
                throw Failure("The earlier result has another size");
        }
        if (deep) merge<quint16>(whole, img, at.topLeft());
        else merge<quint8>(whole, img, at.topLeft());
        img = whole;
    }
    img.setColorSpace(space);

    QImageWriter writer(job.value(QLatin1String("out")).toString(), "png");
    writer.setCompression(1);
    if (!writer.write(img))
        throw Failure(writer.errorString().toStdString());
    return code;
}

} // namespace

bool CutoutTool::run(int argc, char **argv, int *code)
{
    if (argc != 3 || std::strcmp(argv[1], "--cut-out") != 0)
        return false;
    if (std::strcmp(argv[2], "check") == 0) {
        *code = engine() ? Done : NoEngine;
        return true;
    }
    *code = Failed;
    QCoreApplication app(argc, argv);
    QFile in;
    if (!in.open(stdin, QIODevice::ReadOnly))
        return true;
    try {
        *code = work(QJsonDocument::fromJson(in.readAll()).object());
    } catch (const std::exception &e) {
        std::fprintf(stderr, "%s\n", e.what());
    }
    return true;
}

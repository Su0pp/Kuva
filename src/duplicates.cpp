// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "duplicates.h"

#include "imagelist.h"
#include "thumbnails.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QMutex>
#include <QPainter>
#include <QPointer>
#include <QThread>
#include <algorithm>
#include <cmath>
#include <numeric>

Duplicates::Duplicates(QObject *parent) : QObject(parent)
{
    m_pool.setMaxThreadCount(std::max(1, QThread::idealThreadCount() - 1));
}

Duplicates::~Duplicates()
{
    cancel();
    m_pool.waitForDone();
}

Duplicates::Sig Duplicates::read(const QString &path)
{
    auto s = std::make_shared<Signature>();
    const QFileInfo fi(path);
    s->path = path;
    s->mtime = fi.lastModified().toMSecsSinceEpoch();
    s->bytes = fi.size();
    const QImage thumb = Thumbnails::get(path, 256);
    if (thumb.isNull())
        return s;
    const QVariantMap info = ImageList::headerInfo(path);
    s->width = info.value(QStringLiteral("width")).toInt();
    s->height = info.value(QStringLiteral("height")).toInt();
    if (s->width <= 0 || s->height <= 0) {
        s->width = thumb.width();
        s->height = thumb.height();
    }
    // See-through parts on mid grey, so a logo and its shape in a solid colour differ.
    QImage flat(thumb.size(), QImage::Format_RGB32);
    flat.fill(QColor(128, 128, 128));
    {
        QPainter p(&flat);
        p.drawImage(0, 0, thumb);
    }
    const QImage grid = flat.scaled(side, side, Qt::IgnoreAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
    std::array<double, 3> sum{};
    for (int y = 0; y < side; ++y) {
        const QRgb *row = reinterpret_cast<const QRgb *>(grid.constScanLine(y));
        for (int x = 0; x < side; ++x) {
            const int v[3] = { qRed(row[x]), qGreen(row[x]), qBlue(row[x]) };
            for (size_t c = 0; c < 3; ++c) {
                s->fine[size_t(y * side + x) * 3 + c] = quint8(v[c]);
                sum[c] += v[c];
            }
        }
    }
    constexpr int half = side / 2;
    for (size_t c = 0; c < 3; ++c)
        s->mean[c] = float(sum[c] / (side * side));
    double fv = 0, cv = 0;
    for (size_t i = 0; i < s->fine.size(); ++i) {
        const double d = s->fine[i] - s->mean[i % 3];
        fv += d * d;
    }
    for (int y = 0; y < half; ++y)
        for (int x = 0; x < half; ++x)
            for (size_t c = 0; c < 3; ++c) {
                auto at = [&](int px, int py) { return float(s->fine[size_t(py * side + px) * 3 + c]); };
                const float v = (at(2 * x, 2 * y) + at(2 * x + 1, 2 * y) + at(2 * x, 2 * y + 1) + at(2 * x + 1, 2 * y + 1)) / 4 - s->mean[c];
                s->coarse[size_t(y * half + x) * 3 + c] = v;
                cv += double(v) * v;
            }
    s->fineVar = float(fv / double(s->fine.size()));
    s->coarseVar = float(cv / double(s->coarse.size()));
    s->ok = true;
    return s;
}

bool Duplicates::alike(const Signature &a, const Signature &b, int level)
{
    if (!a.hash.isEmpty() && a.hash == b.hash)
        return true;
    if (level == 0 || !a.ok || !b.ok)
        return false;
    // The same shape, give or take the rounding when something was scaled down.
    const double ra = double(a.width) / a.height, rb = double(b.width) / b.height;
    if (std::abs(ra - rb) > 0.03 * std::max(ra, rb))
        return false;
    // Differences count relative to how much is going on in the picture: two dark
    // screenshots are not the same just because both are nearly black.
    if (level == 1) {
        for (size_t c = 0; c < 3; ++c)
            if (std::abs(a.mean[c] - b.mean[c]) > 6)
                return false;
        qint32 sum = 0;
        int most = 0;
        for (size_t i = 0; i < a.fine.size(); ++i) {
            const int d = int(a.fine[i]) - int(b.fine[i]);
            sum += d * d;
            most = std::max(most, std::abs(d));
        }
        const double mse = double(sum) / double(a.fine.size());
        return mse <= 40 && most <= 40 && mse <= 0.012 * ((a.fineVar + b.fineVar) / 2 + 8);
    }
    for (size_t c = 0; c < 3; ++c)
        if (std::abs(a.mean[c] - b.mean[c]) > 24)
            return false;
    float sum = 0;
    for (size_t i = 0; i < a.coarse.size(); ++i) {
        const float d = a.coarse[i] - b.coarse[i];
        sum += d * d;
    }
    const double mse = double(sum) / double(a.coarse.size());
    const double var = (a.coarseVar + b.coarseVar) / 2;
    return mse <= (var < 80 ? 0.03 : 0.16) * (var + 4);
}

QVariantList Duplicates::group(const QList<Sig> &all, int level)
{
    // Each image joins the first group whose first member it is like. (Not "like any
    // member": in a long series that would chain quite different pictures together.)
    QList<QList<Sig>> found;
    for (const Sig &s : all) {
        bool placed = false;
        for (QList<Sig> &g : found) {
            if (alike(*g.first(), *s, level)) {
                g << s;
                placed = true;
                break;
            }
        }
        if (!placed)
            found << QList<Sig>{ s };
    }
    QVariantList out;
    for (QList<Sig> &g : found) {
        if (g.size() < 2)
            continue;
        std::stable_sort(g.begin(), g.end(), [](const Sig &a, const Sig &b) {
            const qint64 pa = qint64(a->width) * a->height, pb = qint64(b->width) * b->height;
            if (pa != pb) return pa > pb;
            if (a->bytes != b->bytes) return a->bytes > b->bytes;
            return a->mtime < b->mtime;
        });
        bool identical = true;
        QVariantList images;
        for (const Sig &s : std::as_const(g)) {
            identical = identical && !s->hash.isEmpty() && s->hash == g.first()->hash;
            images << QVariantMap{ { QStringLiteral("path"), s->path }, { QStringLiteral("width"), s->width },
                                   { QStringLiteral("height"), s->height }, { QStringLiteral("bytes"), s->bytes } };
        }
        out << QVariantMap{ { QStringLiteral("identical"), identical }, { QStringLiteral("images"), images } };
    }
    return out;
}

void Duplicates::setLevel(int level)
{
    level = std::clamp(level, 0, 2);
    if (level == m_level)
        return;
    m_level = level;
    emit levelChanged();
    if (!m_busy && !m_paths.isEmpty())
        find(m_paths);
}

void Duplicates::cancel()
{
    ++m_generation;
    if (m_stop)
        *m_stop = true;
    m_stop.reset();
    if (m_busy) {
        m_busy = false;
        emit busyChanged();
    }
}

void Duplicates::find(const QStringList &paths)
{
    cancel();
    m_paths = paths;
    QHash<QString, Sig> keep;
    QStringList todo;
    for (const QString &p : paths) {
        const Sig s = m_known.value(p);
        const QFileInfo fi(p);
        if (s && s->bytes == fi.size() && s->mtime == fi.lastModified().toMSecsSinceEpoch())
            keep.insert(p, s);
        else
            todo << p;
    }
    m_known = keep;
    m_stop = std::make_shared<std::atomic<bool>>(false);
    const int generation = m_generation;
    m_done = 0;
    m_total = int(todo.size());
    m_busy = true;
    emit busyChanged();
    emit progress();
    if (todo.isEmpty()) {
        compare(generation);
        return;
    }
    QPointer<Duplicates> self(this);
    for (const QString &p : std::as_const(todo)) {
        m_pool.start([self, stop = m_stop, generation, p] {
            if (*stop)
                return;
            const Sig s = read(p);
            QMetaObject::invokeMethod(qApp, [self, generation, s] {
                if (!self || self->m_generation != generation)
                    return;
                self->m_known.insert(s->path, s);
                ++self->m_done;
                emit self->progress();
                if (self->m_done == self->m_total)
                    self->compare(generation);
            }, Qt::QueuedConnection);
        });
    }
}

void Duplicates::compare(int generation)
{
    QList<Sig> all;
    for (const QString &p : std::as_const(m_paths))
        if (const Sig s = m_known.value(p))
            all << s;
    QPointer<Duplicates> self(this);
    m_pool.start([self, stop = m_stop, generation, all, level = m_level] {
        // Only files of the same size can be identical. (Nothing else runs in the pool
        // now, so the signatures are safe to complete here.)
        static QMutex oneAtATime;  // a cancelled look may still be finishing its last file
        const QMutexLocker lock(&oneAtATime);
        QHash<qint64, int> sizes;
        for (const Sig &s : all)
            ++sizes[s->bytes];
        for (const Sig &s : all) {
            if (*stop)
                return;
            if (s->hash.isEmpty() && s->bytes > 0 && sizes.value(s->bytes) > 1) {
                QFile f(s->path);
                QCryptographicHash h(QCryptographicHash::Sha1);
                if (f.open(QIODevice::ReadOnly) && h.addData(&f))
                    s->hash = h.result();
            }
        }
        const QVariantList groups = group(all, level);
        QMetaObject::invokeMethod(qApp, [self, generation, groups] {
            if (!self || self->m_generation != generation)
                return;
            self->m_groups = groups;
            self->m_busy = false;
            self->m_stop.reset();
            emit self->groupsChanged();
            emit self->busyChanged();
        }, Qt::QueuedConnection);
    });
}

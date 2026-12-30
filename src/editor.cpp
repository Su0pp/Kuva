// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "editor.h"

#include "adjust.h"
#include "exif.h"
#include "markup.h"
#include "thumbnails.h"

#include <QBuffer>
#include <QClipboard>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QImageWriter>
#include <QPointer>
#include <QSaveFile>
#include <QThreadPool>
#include <QTransform>
#include <QPainter>
#include <QColorSpace>

#include <algorithm>

namespace {

QByteArray writerFormat(const QString &path)
{
    QByteArray ext = QFileInfo(path).suffix().toLower().toLatin1();
    if (ext == "jpg" || ext == "jpe" || ext == "jfif")
        ext = "jpeg";
    if (ext == "tif")
        ext = "tiff";
    return QImageWriter::supportedImageFormats().contains(ext) ? ext : QByteArray();
}

// The original's metadata as JPEG APP1 segments: EXIF (normalized for the new pixels,
// location removed if asked) and XMP. JPEG sources give both; other sources their EXIF.
QByteArray metadataSegments(const QByteArray &original, const QString &path, QSize size, const QString &mode)
{
    if (mode == QLatin1String("none"))
        return {};
    const bool noLocation = mode == QLatin1String("nolocation");
    auto segment = [](const QByteArray &body) {
        QByteArray seg;
        if (body.size() + 2 > 0xFFFF)
            return seg;
        seg += "\xFF\xE1";
        seg += char((body.size() + 2) >> 8);
        seg += char((body.size() + 2) & 0xFF);
        seg += body;
        return seg;
    };
    auto exifSegment = [&](QByteArray tiff) {
        tiff = Exif::normalizedForSave(tiff, size);
        if (noLocation)
            tiff = Exif::withoutLocation(tiff);
        return segment(QByteArray("Exif\0\0", 6) + tiff);
    };

    QByteArray segments;
    if (original.startsWith("\xFF\xD8")) {
        qsizetype p = 2;
        while (p + 4 <= original.size() && uchar(original.at(p)) == 0xFF) {
            const uchar marker = uchar(original.at(p + 1));
            if (marker == 0xDA || marker == 0xD9)
                break;
            const int len = (uchar(original.at(p + 2)) << 8) | uchar(original.at(p + 3));
            if (marker == 0xE1) {
                const QByteArray body = original.mid(p + 4, len - 2);
                if (body.startsWith(QByteArray("Exif\0\0", 6)))
                    segments += exifSegment(body.mid(6));
                else if (!(noLocation && body.contains("GPS"))) // XMP can repeat the location
                    segments += segment(body);
            }
            p += 2 + len;
        }
    } else {
        const QByteArray tiff = Exif::tiffBlock(path);
        if (!tiff.isEmpty())
            segments += exifSegment(tiff);
    }
    return segments;
}

// Puts metadata segments right after SOI (Qt's own JFIF APP0 is dropped, so EXIF comes first).
QByteArray withSegments(const QByteArray &encoded, const QByteArray &segments)
{
    if (segments.isEmpty() || !encoded.startsWith("\xFF\xD8"))
        return encoded;
    qsizetype rest = 2;
    if (encoded.size() > 6 && uchar(encoded.at(2)) == 0xFF && uchar(encoded.at(3)) == 0xE0)
        rest = 4 + ((uchar(encoded.at(4)) << 8) | uchar(encoded.at(5)));
    return QByteArray("\xFF\xD8", 2) + segments + encoded.mid(rest);
}

// The picture turned a little about its middle, in a frame of the same size. The corners
// left empty are always cropped away.
QImage tilted(const QImage &img, double degrees)
{
    const bool deep = img.depth() > 32;
    const bool alpha = img.hasAlphaChannel();
    const QImage::Format format = deep ? (alpha ? QImage::Format_RGBA64_Premultiplied : QImage::Format_RGBX64)
                                       : (alpha ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32);
    const QImage src = img.convertToFormat(format);
    QImage out(img.size(), format);
    out.setColorSpace(img.colorSpace());
    out.fill(alpha ? Qt::transparent : Qt::black);
    QPainter p(&out);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.translate(img.width() / 2.0, img.height() / 2.0);
    p.rotate(degrees);
    p.translate(-img.width() / 2.0, -img.height() / 2.0);
    p.drawImage(0, 0, src);
    return out;
}

QImage applyEdits(QImage img, int rotation, bool flipH, bool flipV, double tilt, const QRectF &crop,
                  const QVariantList &marks, QString *error)
{
    // Same order as the viewer: mirror in the image's own axes, rotate, straighten, crop.
    if (flipH || flipV) {
#if QT_VERSION >= QT_VERSION_CHECK(6, 9, 0)
        // mirrored() is deprecated from Qt 6.9 on.
        Qt::Orientations dirs;
        if (flipH) dirs |= Qt::Horizontal;
        if (flipV) dirs |= Qt::Vertical;
        img = img.flipped(dirs);
#else
        img = img.mirrored(flipH, flipV);
#endif
    }
    const int rot = ((rotation % 360) + 360) % 360;
    if (rot)
        img = img.transformed(QTransform().rotate(rot));
    if (tilt != 0)
        img = tilted(img, tilt);
    Markup::redact(img, marks);
    if (!crop.isEmpty()) {
        const QRect r = crop.toAlignedRect().intersected(img.rect());
        if (r.isEmpty()) {
            *error = QObject::tr("The crop is outside the image.");
            return {};
        }
        img = img.copy(r);
    }
    return img;
}

bool isJpegData(const QByteArray &d) { return d.startsWith("\xFF\xD8\xFF"); }

QString uniqueCopyPath(const QString &path, const QString &ext)
{
    const QFileInfo fi(path);
    const QString base = fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName() + QStringLiteral("-edited");
    QString out = base + QLatin1Char('.') + ext;
    for (int n = 2; QFileInfo::exists(out); ++n)
        out = base + QStringLiteral("-%1.").arg(n) + ext;
    return out;
}

} // namespace

// Formats that keep see-through parts.
static bool keepsAlpha(const QByteArray &format)
{
    static const QList<QByteArray> list = { "png", "webp", "tiff", "avif", "jxl", "heif", "heic", "jp2" };
    return list.contains(format);
}

bool Editor::canReplace(const QString &path, bool transparent) const
{
    if (transparent && !keepsAlpha(writerFormat(path)))
        return false;
    return !writerFormat(path).isEmpty() && QFileInfo(path).isWritable();
}

QString Editor::copyPath(const QString &path, bool transparent) const
{
    const QByteArray fmt = writerFormat(path);
    return uniqueCopyPath(path, fmt.isEmpty() || (transparent && !keepsAlpha(fmt)) ? QStringLiteral("png") : QFileInfo(path).suffix());
}

void Editor::copyText(const QString &text) const
{
    QGuiApplication::clipboard()->setText(text);
}

bool Editor::isLosslessJpeg(const QString &path)
{
    const QString ext = QFileInfo(path).suffix().toLower();
    if (ext != QLatin1String("jpg") && ext != QLatin1String("jpeg") && ext != QLatin1String("jpe")
        && ext != QLatin1String("jfif"))
        return false;
    QFile f(path);
    return f.open(QIODevice::ReadOnly) && isJpegData(f.read(3)) && QFileInfo(path).isWritable();
}

bool Editor::fileExists(const QString &path) const
{
    return QFileInfo::exists(path);
}

QVariantList Editor::exportFormats() const
{
    struct F { const char *id; const char *label; const char *ext; bool lossy; };
    static const F all[] = {
        { "jpeg", "JPEG", "jpg", true }, { "png", "PNG", "png", false }, { "webp", "WebP", "webp", true },
        { "avif", "AVIF", "avif", true }, { "jxl", "JPEG XL", "jxl", true }, { "tiff", "TIFF", "tif", false },
    };
    const QList<QByteArray> writable = QImageWriter::supportedImageFormats();
    QVariantList out;
    for (const F &f : all) {
        if (!writable.contains(QByteArray(f.id)))
            continue;
        out << QVariantMap{ { QStringLiteral("id"), QString::fromLatin1(f.id) },
                            { QStringLiteral("label"), QString::fromLatin1(f.label) },
                            { QStringLiteral("ext"), QString::fromLatin1(f.ext) },
                            { QStringLiteral("lossy"), f.lossy } };
    }
    return out;
}

struct Editor::Job
{
    QString path, target;
    int rotation = 0;
    bool flipH = false, flipV = false;
    double tilt = 0;
    QRectF crop;
    Adjustments adjust;
    QVariantList marks;
    bool transparent = false;
    QString cutout;         // read instead of `path` for the pixels, when not empty
    QVariantList strokes;   // keeping and erasing, on top of that
    bool replace = false;
    QByteArray format;      // empty: from the target's extension
    int longest = 0;        // 0: original size
    int quality = 95;
    QString metadata = QStringLiteral("keep");
    bool lossless = false;  // only change the JPEG orientation tag
};

void Editor::setCutout(Job &job, const QVariantMap &c)
{
    job.transparent = !c.isEmpty();
    job.cutout = c.value(QStringLiteral("file")).toString();
    job.strokes = c.value(QStringLiteral("marks")).toList();
}

void Editor::save(const QString &path, int rotation, bool flipH, bool flipV, double tilt, const QRectF &crop,
                  const QVariantMap &adjust, const QVariantList &marks, const QVariantMap &cutout, bool replace)
{
    Job job;
    job.path = path;
    job.rotation = rotation;
    job.flipH = flipH;
    job.flipV = flipV;
    job.tilt = tilt;
    job.crop = crop;
    job.adjust = Adjustments::fromMap(adjust);
    job.marks = marks;
    setCutout(job, cutout);
    job.replace = replace;
    job.quality = m_quality;
    job.lossless = tilt == 0 && crop.isEmpty() && job.adjust.isIdentity() && marks.isEmpty() && !job.transparent && isLosslessJpeg(path);
    job.target = replace ? path : (job.lossless ? uniqueCopyPath(path, QFileInfo(path).suffix()) : copyPath(path, job.transparent));
    start(job, 0);
}

void Editor::rotateLossless(const QString &path, int rotation, bool flipH, bool flipV)
{
    Job job;
    job.path = job.target = path;
    job.rotation = rotation;
    job.flipH = flipH;
    job.flipV = flipV;
    job.replace = true;
    job.lossless = true;
    start(job, 1);
}

Editor::Job Editor::exportJob(const QVariantMap &o)
{
    Job job;
    job.path = o.value(QStringLiteral("path")).toString();
    job.target = o.value(QStringLiteral("target")).toString();
    job.format = o.value(QStringLiteral("format")).toString().toLatin1();
    job.longest = o.value(QStringLiteral("longest")).toInt();
    job.quality = o.value(QStringLiteral("quality"), 90).toInt();
    job.metadata = o.value(QStringLiteral("metadata"), QStringLiteral("keep")).toString();
    job.rotation = o.value(QStringLiteral("rotation")).toInt();
    job.flipH = o.value(QStringLiteral("flipH")).toBool();
    job.flipV = o.value(QStringLiteral("flipV")).toBool();
    job.tilt = o.value(QStringLiteral("tilt")).toDouble();
    job.crop = o.value(QStringLiteral("crop")).toRectF();
    job.adjust = Adjustments::fromMap(o.value(QStringLiteral("adjust")).toMap());
    job.marks = o.value(QStringLiteral("marks")).toList();
    setCutout(job, o.value(QStringLiteral("cutout")).toMap());
    job.replace = job.target == job.path;
    return job;
}

QVariantMap Editor::autoAdjust(const QString &path) const
{
    return autoAdjustments(Thumbnails::get(path, 256));
}

void Editor::exportImage(const QVariantMap &o)
{
    start(exportJob(o), 2);
}

bool Editor::exportNow(const QVariantMap &o, QString *error)
{
    return process(exportJob(o), error);
}

bool Editor::rotateNow(const QString &path, int rotation, QString *error)
{
    Job job;
    job.path = job.target = path;
    job.rotation = rotation;
    job.replace = true;
    job.lossless = true;
    return process(job, error);
}

bool Editor::process(const Job &job, QString *error)
{
    QFile in(job.path);
    if (!in.open(QIODevice::ReadOnly)) { *error = tr("Can't read the original."); return false; }
    const QByteArray original = in.readAll();
    in.close();

    QByteArray bytes;
    if (job.lossless) {
        // Only the orientation tag changes; the compressed image stays as it is.
        if (!isJpegData(original)) { *error = tr("Not a JPEG file."); return false; }
        bytes = original;
        const int o = Exif::composeOrientation(Exif::jpegOrientation(bytes), job.rotation, job.flipH, job.flipV);
        if (!Exif::setJpegOrientation(bytes, o)) { *error = tr("Couldn't update the orientation."); return false; }
    } else {
        QBuffer buf;
        buf.setData(original);
        buf.open(QIODevice::ReadOnly);
        QImageReader reader(&buf);
        reader.setAutoTransform(true);
        QImage img = reader.read();
        if (img.isNull()) { *error = reader.errorString(); return false; }
        if (job.transparent) {
            const QImage whole = img;
            if (!job.cutout.isEmpty() && !img.load(job.cutout)) {
                *error = tr("The picture without its background is gone; remove it again.");
                return false;
            }
            Markup::brush(img, whole, job.strokes);
        }
        const int longest = std::max(img.width(), img.height());
        img = applyEdits(img, job.rotation, job.flipH, job.flipV, job.tilt, job.crop, job.marks, error);
        if (img.isNull()) return false;
        img = applyAdjustments(img, job.adjust, longest);
        Markup::annotate(img, job.marks, job.crop.isEmpty() ? QPointF() : QPointF(job.crop.toAlignedRect().topLeft()));
        if (job.longest > 0 && std::max(img.width(), img.height()) > job.longest)
            img = img.scaled(job.longest, job.longest, Qt::KeepAspectRatio, Qt::SmoothTransformation);

        QByteArray fmt = job.format.isEmpty() ? writerFormat(job.target) : job.format;
        if (fmt.isEmpty()) fmt = "png";
        // JPEG has no transparency: flatten on white rather than black.
        if (fmt == "jpeg" && img.hasAlphaChannel()) {
            QImage flat(img.size(), QImage::Format_RGB32);
            flat.setColorSpace(img.colorSpace());
            flat.fill(Qt::white);
            QPainter p(&flat);
            p.drawImage(0, 0, img);
            p.end();
            img = flat;
        }
        QBuffer encoded;
        encoded.open(QIODevice::WriteOnly);
        QImageWriter writer(&encoded, fmt);
        if (fmt == "jpeg" || fmt == "webp" || fmt == "avif" || fmt == "jxl" || fmt == "heif")
            writer.setQuality(job.quality);
        if (fmt == "png")
            writer.setCompression(50); // of 100; below 11 Qt doesn't compress at all
        if (!writer.write(img)) { *error = writer.errorString(); return false; }
        bytes = encoded.data();
        if (fmt == "jpeg")
            bytes = withSegments(bytes, metadataSegments(original, job.path, img.size(), job.metadata));
    }

    QSaveFile out(job.target);
    if (!out.open(QIODevice::WriteOnly)) { *error = out.errorString(); return false; }
    if (job.replace)
        out.setPermissions(QFileInfo(job.path).permissions());
    out.write(bytes);
    if (!out.commit()) { *error = out.errorString(); return false; }
    // Its cached thumbnails may carry the same date (to the second) as the new file.
    if (job.replace)
        Thumbnails::forget(job.target);
    return true;
}

void Editor::start(const Job &job, int kind)
{
    if (m_busy)
        return;
    m_busy = true;
    emit busyChanged();

    QPointer<Editor> self(this);
    QThreadPool::globalInstance()->start([self, job, kind] {
        QString error;
        const bool ok = process(job, &error);

        const QString target = job.target;
        const bool lossless = job.lossless;
        QMetaObject::invokeMethod(qApp, [self, ok, target, error, kind, lossless] {
            if (!self)
                return;
            self->m_busy = false;
            emit self->busyChanged();
            const QString message = ok ? (lossless ? QStringLiteral("lossless") : QString()) : error;
            if (kind == 0) emit self->saved(ok, target, message);
            else if (kind == 1) emit self->rotated(ok, target, message);
            else emit self->exported(ok, target, message);
        }, Qt::QueuedConnection);
    });
}

#include "editor.h"

#include "exif.h"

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

// Re-inserts the original's EXIF (normalized) and XMP segments after SOI.
QByteArray withJpegMetadata(const QByteArray &encoded, const QByteArray &original, QSize size)
{
    if (!encoded.startsWith("\xFF\xD8") || !original.startsWith("\xFF\xD8"))
        return encoded;
    QByteArray segments;
    qsizetype p = 2;
    while (p + 4 <= original.size() && uchar(original.at(p)) == 0xFF) {
        const uchar marker = uchar(original.at(p + 1));
        if (marker == 0xDA || marker == 0xD9)
            break;
        const int len = (uchar(original.at(p + 2)) << 8) | uchar(original.at(p + 3));
        if (marker == 0xE1) {
            QByteArray body = original.mid(p + 4, len - 2);
            if (body.startsWith(QByteArray("Exif\0\0", 6))) {
                const QByteArray tiff = Exif::normalizedForSave(body.mid(6), size);
                body = QByteArray("Exif\0\0", 6) + tiff;
            }
            if (body.size() + 2 <= 0xFFFF) {
                segments += "\xFF\xE1";
                segments += char((body.size() + 2) >> 8);
                segments += char((body.size() + 2) & 0xFF);
                segments += body;
            }
        }
        p += 2 + len;
    }
    if (segments.isEmpty())
        return encoded;
    // Drop Qt's own JFIF APP0 so EXIF comes first, as the spec wants.
    qsizetype rest = 2;
    if (encoded.size() > 6 && uchar(encoded.at(2)) == 0xFF && uchar(encoded.at(3)) == 0xE0)
        rest = 4 + ((uchar(encoded.at(4)) << 8) | uchar(encoded.at(5)));
    return QByteArray("\xFF\xD8", 2) + segments + encoded.mid(rest);
}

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

bool Editor::canReplace(const QString &path) const
{
    return !writerFormat(path).isEmpty() && QFileInfo(path).isWritable();
}

QString Editor::copyPath(const QString &path) const
{
    const QByteArray fmt = writerFormat(path);
    return uniqueCopyPath(path, fmt.isEmpty() ? QStringLiteral("png") : QFileInfo(path).suffix());
}

void Editor::copyText(const QString &text) const
{
    QGuiApplication::clipboard()->setText(text);
}

void Editor::save(const QString &path, int rotation, bool flipH, bool flipV, const QRectF &crop, bool replace)
{
    if (m_busy)
        return;
    m_busy = true;
    emit busyChanged();

    QPointer<Editor> self(this);
    const QString target = replace ? path : copyPath(path);
    const int quality = m_quality;
    QThreadPool::globalInstance()->start([=] {
        QString error;
        QSize outSize;
        bool ok = false;
        do {
            QFile in(path);
            if (!in.open(QIODevice::ReadOnly)) { error = tr("Can't read the original."); break; }
            const QByteArray original = in.readAll();
            in.close();

            QBuffer buf;
            buf.setData(original);
            buf.open(QIODevice::ReadOnly);
            QImageReader reader(&buf);
            reader.setAutoTransform(true);
            QImage img = reader.read();
            if (img.isNull()) { error = reader.errorString(); break; }

            // Same order as the viewer: mirror in the image's own axes, then rotate.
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
            if (!crop.isEmpty()) {
                const QRect r = crop.toAlignedRect().intersected(img.rect());
                if (r.isEmpty()) { error = tr("The crop is outside the image."); break; }
                img = img.copy(r);
            }
            outSize = img.size();

            QByteArray fmt = writerFormat(target);
            if (fmt.isEmpty()) fmt = "png";
            QBuffer encoded;
            encoded.open(QIODevice::WriteOnly);
            QImageWriter writer(&encoded, fmt);
            if (fmt == "jpeg" || fmt == "webp" || fmt == "avif" || fmt == "jxl" || fmt == "heif")
                writer.setQuality(quality);
            if (fmt == "png")
                writer.setCompression(6);
            if (!writer.write(img)) { error = writer.errorString(); break; }

            QByteArray bytes = encoded.data();
            if (fmt == "jpeg")
                bytes = withJpegMetadata(bytes, original, outSize);

            QSaveFile out(target);
            if (!out.open(QIODevice::WriteOnly)) { error = out.errorString(); break; }
            if (replace)
                out.setPermissions(QFileInfo(path).permissions());
            out.write(bytes);
            if (!out.commit()) { error = out.errorString(); break; }
            ok = true;
        } while (false);

        QMetaObject::invokeMethod(qApp, [self, ok, target, error, outSize] {
            if (!self)
                return;
            self->m_busy = false;
            emit self->busyChanged();
            emit self->saved(ok, target, ok ? QString() : error);
        }, Qt::QueuedConnection);
    });
}

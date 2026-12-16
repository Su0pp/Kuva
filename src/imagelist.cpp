#include "imagelist.h"

#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QLocale>
#include <QSet>
#include <algorithm>

namespace {

// "img2" < "img10", case-insensitive; doesn't depend on ICU like QCollator's numeric mode.
bool naturalLess(const QString &a, const QString &b)
{
    int i = 0, j = 0;
    while (i < a.size() && j < b.size()) {
        const QChar ca = a.at(i), cb = b.at(j);
        if (ca.isDigit() && cb.isDigit()) {
            int si = i, sj = j;
            while (si < a.size() && a.at(si) == QLatin1Char('0')) ++si;
            while (sj < b.size() && b.at(sj) == QLatin1Char('0')) ++sj;
            int ei = si, ej = sj;
            while (ei < a.size() && a.at(ei).isDigit()) ++ei;
            while (ej < b.size() && b.at(ej).isDigit()) ++ej;
            if (ei - si != ej - sj)
                return ei - si < ej - sj;
            const int c = QStringView(a).mid(si, ei - si).compare(QStringView(b).mid(sj, ej - sj));
            if (c != 0)
                return c < 0;
            i = ei; j = ej;
            continue;
        }
        const int c = QString::compare(QString(ca), QString(cb), Qt::CaseInsensitive);
        if (c != 0) {
            // Letters by locale-aware order so ä/ö sort sensibly.
            return QString::localeAwareCompare(QString(ca).toLower(), QString(cb).toLower()) < 0;
        }
        ++i; ++j;
    }
    if ((a.size() - i) != (b.size() - j))
        return (a.size() - i) < (b.size() - j);
    return a < b;
}

// Formats that need a plugin Qt doesn't ship (kimageformats). They are listed even
// when it's missing, so the viewer can say what to install instead of skipping them.
const QSet<QString> &pluginFormats()
{
    static const QSet<QString> s = {
        QStringLiteral("avif"), QStringLiteral("heic"), QStringLiteral("heif"), QStringLiteral("jxl"),
        QStringLiteral("qoi"), QStringLiteral("psd"), QStringLiteral("xcf"), QStringLiteral("exr"),
        QStringLiteral("hdr"), QStringLiteral("kra"), QStringLiteral("ora"), QStringLiteral("jxr"),
        QStringLiteral("jp2"), QStringLiteral("dds"),
        // camera RAW (kimageformats built with LibRaw)
        QStringLiteral("dng"), QStringLiteral("arw"), QStringLiteral("cr2"), QStringLiteral("cr3"),
        QStringLiteral("nef"), QStringLiteral("nrw"), QStringLiteral("orf"), QStringLiteral("raf"),
        QStringLiteral("rw2"), QStringLiteral("pef"), QStringLiteral("srw"), QStringLiteral("raw"),
    };
    return s;
}

const QSet<QString> &supported()
{
    static const QSet<QString> exts = [] {
        QSet<QString> s;
        for (const QByteArray &f : QImageReader::supportedImageFormats())
            s.insert(QString::fromLatin1(f).toLower());
        // Formats Qt reads under another name, or through plugins it lists by type.
        if (s.contains(QStringLiteral("jpeg")) || s.contains(QStringLiteral("jpg")))
            s << QStringLiteral("jpg") << QStringLiteral("jpeg") << QStringLiteral("jpe") << QStringLiteral("jfif");
        if (s.contains(QStringLiteral("tiff")) || s.contains(QStringLiteral("tif")))
            s << QStringLiteral("tif") << QStringLiteral("tiff");
        if (s.contains(QStringLiteral("heif")) || s.contains(QStringLiteral("heic")))
            s << QStringLiteral("heic") << QStringLiteral("heif");
        if (s.contains(QStringLiteral("svg")))
            s << QStringLiteral("svgz");
        // Not photos; keep them out of the slideshow.
        s.remove(QStringLiteral("pdf"));
        s.remove(QStringLiteral("ani"));
        return s;
    }();
    return exts;
}

const QSet<QString> &extensions()
{
    static const QSet<QString> exts = supported() + pluginFormats();
    return exts;
}

// Formats that can hold transparency; used when the header doesn't say.
bool mayHaveAlpha(const QString &ext)
{
    static const QSet<QString> s = {
        QStringLiteral("png"), QStringLiteral("webp"), QStringLiteral("gif"), QStringLiteral("svg"),
        QStringLiteral("svgz"), QStringLiteral("tif"), QStringLiteral("tiff"), QStringLiteral("avif"),
        QStringLiteral("heic"), QStringLiteral("heif"), QStringLiteral("jxl"), QStringLiteral("ico"),
        QStringLiteral("cur"), QStringLiteral("icns"), QStringLiteral("tga"), QStringLiteral("qoi"),
        QStringLiteral("psd"), QStringLiteral("xcf"), QStringLiteral("kra"), QStringLiteral("ora"),
        QStringLiteral("exr"), QStringLiteral("jxr"), QStringLiteral("jp2"), QStringLiteral("dds"),
        QStringLiteral("xpm"),
    };
    return s.contains(ext);
}

} // namespace

ImageList::ImageList(QObject *parent)
    : QObject(parent)
{
    m_rescanTimer.setSingleShot(true);
    m_rescanTimer.setInterval(250);
    connect(&m_rescanTimer, &QTimer::timeout, this, [this] { rescan(currentPath()); });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_rescanTimer.start(); });
}

QString ImageList::toLocalPath(const QString &pathOrUrl)
{
    if (pathOrUrl.startsWith(QLatin1String("file:")))
        return QUrl(pathOrUrl).toLocalFile();
    return QDir::cleanPath(QDir::current().absoluteFilePath(pathOrUrl));
}

bool ImageList::isImage(const QString &pathOrUrl) const
{
    const QFileInfo fi(toLocalPath(pathOrUrl));
    return fi.isFile() && extensions().contains(fi.suffix().toLower());
}

QStringList ImageList::nameFilters() const
{
    QStringList globs;
    for (const QString &e : extensions())
        globs << QStringLiteral("*.") + e;
    globs.sort();
    return { tr("Images (%1)").arg(globs.join(QLatin1Char(' '))), tr("All files (*)") };
}

bool ImageList::open(const QString &pathOrUrl)
{
    const QFileInfo fi(toLocalPath(pathOrUrl));
    if (!fi.exists())
        return false;

    const QString dir = fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
    if (dir != m_folder) {
        if (!m_folder.isEmpty())
            m_watcher.removePath(m_folder);
        m_folder = dir;
        m_watcher.addPath(m_folder);
    }
    // A file Kuva can't list (wrong extension) is still shown if asked for by name.
    rescan(fi.isDir() ? QString() : fi.absoluteFilePath());
    return m_index >= 0;
}

void ImageList::rescan(const QString &keepPath)
{
    QDir dir(m_folder);
    QStringList files;
    const auto entries = dir.entryInfoList(QDir::Files | QDir::Readable | QDir::Hidden);
    const QString keepName = QFileInfo(keepPath).fileName();
    for (const QFileInfo &e : entries) {
        if (extensions().contains(e.suffix().toLower()) || e.fileName() == keepName)
            files << e.fileName();
    }
    std::sort(files.begin(), files.end(), naturalLess);

    int index = keepName.isEmpty() ? -1 : int(files.indexOf(keepName));
    if (index < 0 && !files.isEmpty()) {
        // The shown file went away: stay at the same position.
        index = std::clamp(m_index, 0, int(files.size()) - 1);
    }
    const QString oldPath = currentPath();
    m_files = files;
    m_index = files.isEmpty() ? -1 : index;
    emit listChanged();
    if (currentPath() != oldPath || keepPath.isEmpty()) {
        updateCurrentInfo();
        emit currentChanged();
    }
}

void ImageList::setCurrentIndex(int index)
{
    if (m_files.isEmpty())
        return;
    index = std::clamp(index, 0, int(m_files.size()) - 1);
    if (index == m_index)
        return;
    m_index = index;
    updateCurrentInfo();
    emit currentChanged();
}

void ImageList::next()
{
    if (!m_files.isEmpty())
        setCurrentIndex((m_index + 1) % m_files.size());
}

void ImageList::previous()
{
    if (!m_files.isEmpty())
        setCurrentIndex((m_index - 1 + m_files.size()) % m_files.size());
}

void ImageList::first() { setCurrentIndex(0); }
void ImageList::last() { setCurrentIndex(int(m_files.size()) - 1); }

QString ImageList::currentPath() const
{
    if (m_index < 0 || m_index >= m_files.size())
        return {};
    return m_folder + QLatin1Char('/') + m_files.at(m_index);
}

QUrl ImageList::currentUrl() const
{
    const QString p = currentPath();
    return p.isEmpty() ? QUrl() : QUrl::fromLocalFile(p);
}

QString ImageList::currentName() const
{
    return (m_index < 0 || m_index >= m_files.size()) ? QString() : m_files.at(m_index);
}

QUrl ImageList::urlAt(int offset) const
{
    if (m_files.size() < 2)
        return {};
    const int n = m_files.size();
    const int i = ((m_index + offset) % n + n) % n;
    return QUrl::fromLocalFile(m_folder + QLatin1Char('/') + m_files.at(i));
}

void ImageList::updateCurrentInfo()
{
    const QString p = currentPath();
    m_info.clear();
    if (p.isEmpty()) {
        m_size.clear();
        m_animated = false;
        return;
    }
    const QFileInfo fi(p);
    const QString ext = fi.suffix().toLower();
    m_size = QLocale().formattedDataSize(fi.size(), 1, QLocale::DataSizeTraditionalFormat);

    // Header only: nothing is decoded here.
    QImageReader reader(p);
    m_animated = reader.supportsAnimation() && reader.imageCount() != 1;
    QSize size = reader.size();
    if (size.isValid() && (reader.transformation() & QImageIOHandler::TransformationRotate90))
        size.transpose();
    const QImage::Format fmt = reader.imageFormat();
    const bool alpha = fmt != QImage::Format_Invalid ? QImage(1, 1, fmt).hasAlphaChannel() : mayHaveAlpha(ext);
    const bool vector = ext == QLatin1String("svg") || ext == QLatin1String("svgz");

    m_info.insert(QStringLiteral("width"), size.isValid() ? size.width() : 0);
    m_info.insert(QStringLiteral("height"), size.isValid() ? size.height() : 0);
    m_info.insert(QStringLiteral("alpha"), alpha);
    m_info.insert(QStringLiteral("vector"), vector);
    m_info.insert(QStringLiteral("format"), ext.toUpper());
}

QString ImageList::errorFor(const QUrl &url) const
{
    const QString p = url.toLocalFile();
    const QFileInfo fi(p);
    const QString ext = fi.suffix().toLower();
    if (!fi.exists())
        return tr("The file is gone.");
    if (!fi.isReadable())
        return tr("You don't have permission to read it.");
    if (pluginFormats().contains(ext) && !supported().contains(ext)) {
        return tr("%1 needs the KDE image format plugins. Install kimageformats (and libraw for camera RAW files), then reopen Kuva.")
            .arg(ext.toUpper());
    }
    QImageReader reader(p);
    if (!reader.canRead())
        return reader.errorString().isEmpty() ? tr("The file isn't a picture Kuva can read.") : reader.errorString() + QLatin1Char('.');
    reader.read();
    return reader.errorString().isEmpty() ? QString() : reader.errorString() + QLatin1Char('.');
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "imagelist.h"

#include "exif.h"

#ifdef __GLIBC__
#include <malloc.h>
#endif
#include "bigimages.h"

#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QLocale>
#include <QSet>
#include <QSettings>
#include <algorithm>

static QUrl versionedUrl(const QString &path, int rev);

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
    QSettings settings(QStringLiteral("kuva"), QStringLiteral("kuva"));
    m_sortKey = std::clamp(settings.value(QStringLiteral("browse/sortKey"), 0).toInt(), 0, 3);
    m_sortAscending = settings.value(QStringLiteral("browse/sortAscending"), true).toBool();

    // After the image changes and the old one's pixels are freed, hand the freed memory
    // back to the system: glibc otherwise keeps large freed blocks, and Kuva looks as big
    // as the largest image it has shown.
    m_trimTimer.setSingleShot(true);
    m_trimTimer.setInterval(2000);
    connect(&m_trimTimer, &QTimer::timeout, this, [] {
#ifdef __GLIBC__
        malloc_trim(0);
#endif
    });
    connect(this, &ImageList::currentChanged, &m_trimTimer, qOverload<>(&QTimer::start));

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
    QList<Entry> entries;
    const auto infos = dir.entryInfoList(QDir::Files | QDir::Readable | QDir::Hidden);
    const QString keepName = QFileInfo(keepPath).fileName();
    for (const QFileInfo &e : infos) {
        if (e.fileName() != keepName && !m_showHidden && e.fileName().startsWith(QLatin1Char('.')))
            continue;
        if (extensions().contains(e.suffix().toLower()) || e.fileName() == keepName)
            entries.append({ e.fileName(), e.suffix().toLower(), e.size(), e.lastModified().toMSecsSinceEpoch() });
    }
    m_entries = entries;
    applySort(keepName, keepPath.isEmpty());
}

void ImageList::applySort(const QString &keepName, bool forceCurrent)
{
    const int key = m_sortKey;
    const bool asc = m_sortAscending;
    // Ties always fall back to the name, in the same direction.
    std::stable_sort(m_entries.begin(), m_entries.end(), [key, asc](const Entry &a, const Entry &b) {
        const Entry &x = asc ? a : b;
        const Entry &y = asc ? b : a;
        switch (key) {
        case 1: if (x.size != y.size) return x.size < y.size; break;
        case 2: if (x.mtime != y.mtime) return x.mtime < y.mtime; break;
        case 3: if (x.suffix != y.suffix) return naturalLess(x.suffix, y.suffix); break;
        default: break;
        }
        return naturalLess(x.name, y.name);
    });

    QStringList files;
    files.reserve(m_entries.size());
    for (const Entry &e : std::as_const(m_entries))
        files << e.name;

    int index = keepName.isEmpty() ? -1 : int(files.indexOf(keepName));
    if (index < 0 && !files.isEmpty()) {
        // The shown file went away: stay at the same position.
        index = std::clamp(m_index, 0, int(files.size()) - 1);
    }
    const QString oldPath = currentPath();
    const bool listSame = files == m_files;
    m_files = files;
    m_index = files.isEmpty() ? -1 : index;
    if (!listSame || forceCurrent) {
        m_paths.clear();
        m_paths.reserve(files.size());
        for (const QString &f : std::as_const(files))
            m_paths << m_folder + QLatin1Char('/') + f;
        emit listChanged();
    }
    if (currentPath() != oldPath || forceCurrent) {
        updateCurrentInfo();
        emit currentChanged();
    } else if (!listSame) {
        emit currentChanged(); // same file, new index
    }
}

void ImageList::setSortKey(int key)
{
    key = std::clamp(key, 0, 3);
    if (key == m_sortKey)
        return;
    m_sortKey = key;
    QSettings(QStringLiteral("kuva"), QStringLiteral("kuva")).setValue(QStringLiteral("browse/sortKey"), key);
    emit sortChanged();
    if (!m_folder.isEmpty())
        applySort(currentName(), false);
}

void ImageList::setSortAscending(bool asc)
{
    if (asc == m_sortAscending)
        return;
    m_sortAscending = asc;
    QSettings(QStringLiteral("kuva"), QStringLiteral("kuva")).setValue(QStringLiteral("browse/sortAscending"), asc);
    emit sortChanged();
    if (!m_folder.isEmpty())
        applySort(currentName(), false);
}

QString ImageList::nameAt(int index) const
{
    return (index < 0 || index >= m_files.size()) ? QString() : m_files.at(index);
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

bool ImageList::next()
{
    if (m_files.isEmpty())
        return false;
    if (!m_wrap && m_index >= m_files.size() - 1)
        return false;
    setCurrentIndex((m_index + 1) % m_files.size());
    return true;
}

bool ImageList::previous()
{
    if (m_files.isEmpty())
        return false;
    if (!m_wrap && m_index <= 0)
        return false;
    setCurrentIndex((m_index - 1 + m_files.size()) % m_files.size());
    return true;
}

void ImageList::setShowHidden(bool on)
{
    if (on == m_showHidden)
        return;
    m_showHidden = on;
    emit optionsChanged();
    if (!m_folder.isEmpty())
        rescan(currentPath());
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
    return p.isEmpty() ? QUrl() : versionedUrl(p, m_fileRevision.value(p));
}

void ImageList::reloadCurrent()
{
    const QString p = currentPath();
    if (p.isEmpty())
        return;
    m_fileRevision[p] = ++m_revision;
    emit revisionChanged();
    QFileInfo fi(p);
    for (Entry &e : m_entries) {
        if (e.name == fi.fileName()) {
            e.size = fi.size();
            e.mtime = fi.lastModified().toMSecsSinceEpoch();
        }
    }
    updateCurrentInfo();
    emit listChanged();
    emit currentChanged();
}

void ImageList::filesChanged(const QStringList &paths)
{
    ++m_revision;
    for (const QString &p : paths)
        m_fileRevision[p] = m_revision;
    emit revisionChanged();
    const QString cur = currentPath();
    rescan(cur);
    emit listChanged();
    if (paths.contains(cur)) {
        updateCurrentInfo();
        emit currentChanged();
    }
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
    const QString p = m_folder + QLatin1Char('/') + m_files.at(i);
    return versionedUrl(p, m_fileRevision.value(p));
}

// What the header says, without decoding: width/height (after EXIF rotation; 0 if
// unknown), alpha, vector, raw, bytes, format.
// A "?r=N" query (ignored when the file is read) makes Qt's image cache load it afresh.
static QUrl versionedUrl(const QString &path, int rev)
{
    QUrl url = QUrl::fromLocalFile(path);
    if (rev > 0)
        url.setQuery(QStringLiteral("r=%1").arg(rev));
    return url;
}

QVariantMap ImageList::headerInfo(const QString &p, bool *animated)
{
    QVariantMap info;
    const QFileInfo fi(p);
    const QString ext = fi.suffix().toLower();
    QImageReader reader(p);
    if (animated)
        *animated = reader.supportsAnimation() && reader.imageCount() != 1;
    QSize size = reader.size();
    if (size.isValid() && (reader.transformation() & QImageIOHandler::TransformationRotate90))
        size.transpose();
    const QImage::Format fmt = reader.imageFormat();
    info.insert(QStringLiteral("width"), size.isValid() ? size.width() : 0);
    info.insert(QStringLiteral("height"), size.isValid() ? size.height() : 0);
    info.insert(QStringLiteral("alpha"), fmt != QImage::Format_Invalid ? QImage(1, 1, fmt).hasAlphaChannel() : mayHaveAlpha(ext));
    info.insert(QStringLiteral("vector"), ext == QLatin1String("svg") || ext == QLatin1String("svgz"));
    info.insert(QStringLiteral("raw"), BigImages::isRaw(p));
    info.insert(QStringLiteral("bytes"), fi.size());
    info.insert(QStringLiteral("format"), ext.toUpper());
    return info;
}

QVariantMap ImageList::entryAt(int index) const
{
    QVariantMap e;
    if (index < 0 || index >= m_files.size())
        return e;
    const QString p = m_folder + QLatin1Char('/') + m_files.at(index);
    bool animated = false;
    e.insert(QStringLiteral("info"), headerInfo(p, &animated));
    e.insert(QStringLiteral("animated"), animated);
    e.insert(QStringLiteral("path"), p);
    e.insert(QStringLiteral("name"), m_files.at(index));
    e.insert(QStringLiteral("url"), versionedUrl(p, m_fileRevision.value(p)));
    e.insert(QStringLiteral("index"), index);
    return e;
}

void ImageList::updateCurrentInfo()
{
    const QString p = currentPath();
    m_info.clear();
    m_details.clear();
    if (p.isEmpty()) {
        m_size.clear();
        m_animated = false;
        return;
    }
    const QFileInfo fi(p);
    const QString ext = fi.suffix().toLower();
    m_size = QLocale().formattedDataSize(fi.size(), 1, QLocale::DataSizeTraditionalFormat);

    m_info = headerInfo(p, &m_animated);

    m_details = Exif::read(p);
    m_details.insert(QStringLiteral("modified"), fi.lastModified().toString(Qt::ISODate));
    m_details.insert(QStringLiteral("folder"), fi.absolutePath());
    m_details.insert(QStringLiteral("bytes"), fi.size());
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

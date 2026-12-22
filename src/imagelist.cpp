// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "imagelist.h"

#include "exif.h"

#ifdef __GLIBC__
#include <malloc.h>
#endif
#include "bigimages.h"

#include <QCoreApplication>
#include <QDate>
#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QLocale>
#include <QMap>
#include <QPointer>
#include <QSet>
#include <QSettings>
#include <QThreadPool>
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

// Extensions that mean the same to someone looking for "JPEGs" or "RAW files".
QString typeOf(const QString &suffix)
{
    if (suffix == QLatin1String("jpeg") || suffix == QLatin1String("jpe") || suffix == QLatin1String("jfif"))
        return QStringLiteral("jpg");
    if (suffix == QLatin1String("tiff")) return QStringLiteral("tif");
    if (suffix == QLatin1String("heif")) return QStringLiteral("heic");
    if (suffix == QLatin1String("svgz")) return QStringLiteral("svg");
    if (BigImages::isRaw(QLatin1String("x.") + suffix)) return QStringLiteral("raw");
    return suffix;
}

// A filter map read once, for checking many files.
struct Matcher
{
    QStringList words;
    QSet<QString> types;
    qint64 since = 0;
    int year = 0, month = 0;

    explicit Matcher(const QVariantMap &f)
    {
        words = f.value(QStringLiteral("text")).toString().split(QLatin1Char(' '), Qt::SkipEmptyParts);
        const QStringList t = f.value(QStringLiteral("types")).toStringList();
        types = QSet<QString>(t.begin(), t.end());
        const int days = f.value(QStringLiteral("days")).toInt();
        if (days > 0)
            since = QDate::currentDate().addDays(1 - days).startOfDay().toMSecsSinceEpoch();
        year = f.value(QStringLiteral("year")).toInt();
        month = year > 0 ? f.value(QStringLiteral("month")).toInt() : 0;
    }
    bool everything() const { return words.isEmpty() && types.isEmpty() && since == 0 && year == 0; }
    bool matches(const QString &name, const QString &suffix, qint64 mtime) const
    {
        for (const QString &w : words)
            if (!name.contains(w, Qt::CaseInsensitive))
                return false;
        if (!types.isEmpty() && !types.contains(typeOf(suffix)))
            return false;
        if (mtime < since)
            return false;
        if (year > 0) {
            const QDate d = QDateTime::fromMSecsSinceEpoch(mtime).date();
            if (d.year() != year || (month > 0 && d.month() != month))
                return false;
        }
        return true;
    }
};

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

    // A file further down while subfolders are listed is in the list already.
    const bool inside = m_subfolders && fi.isFile() && fi.absoluteFilePath().startsWith(m_folder + QLatin1Char('/'));
    const QString dir = inside ? m_folder : fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
    if (dir != m_folder) {
        m_folder = dir;
        m_filter.clear();
        if (m_subfolders) {
            m_subfolders = false;
            emit optionsChanged();
        }
    }
    // A file Kuva can't list (wrong extension) is still shown if asked for by name.
    rescan(fi.isDir() ? QString() : fi.absoluteFilePath());
    return m_index >= 0;
}

QString ImageList::relative(const QString &path) const
{
    return path.startsWith(m_folder + QLatin1Char('/')) ? path.mid(m_folder.size() + 1) : QFileInfo(path).fileName();
}

ImageList::Scan ImageList::scan(const QString &folder, bool hidden, bool subfolders, const QString &keepName)
{
    Scan out;
    QStringList todo{ QString() };  // relative folders, each with a trailing "/"
    while (!todo.isEmpty() && out.entries.size() < 100'000) {
        const QString at = todo.takeLast();
        const QString abs = folder + QLatin1Char('/') + at;
        out.folders << QDir::cleanPath(abs);
        QDir::Filters what = QDir::Files | QDir::Readable | QDir::Hidden;
        if (subfolders)
            what |= QDir::Dirs | QDir::NoDotAndDotDot;
        const auto infos = QDir(abs).entryInfoList(what);
        for (const QFileInfo &e : infos) {
            const QString name = at + e.fileName();
            if (name != keepName && !hidden && e.fileName().startsWith(QLatin1Char('.')))
                continue;
            if (e.isDir()) {
                // Links could lead back up and round in circles.
                if (!e.isSymLink())
                    todo << name + QLatin1Char('/');
            } else if (extensions().contains(e.suffix().toLower()) || name == keepName) {
                out.entries.append({ name, e.suffix().toLower(), e.size(), e.lastModified().toMSecsSinceEpoch() });
            }
        }
    }
    return out;
}

void ImageList::rescan(const QString &keepPath)
{
    const int generation = ++m_scanGeneration;
    const QString keepName = relative(keepPath);
    if (!m_subfolders) {
        takeScan(scan(m_folder, m_showHidden, false, keepName), keepName, keepPath.isEmpty());
        return;
    }
    // Whole trees can take a while: look through them in the background.
    if (!m_scanning) {
        m_scanning = true;
        emit scanningChanged();
    }
    const bool jump = !keepPath.isEmpty() && keepPath != currentPath();
    QPointer<ImageList> self(this);
    QThreadPool::globalInstance()->start([self, generation, jump, keepName, folder = m_folder, hidden = m_showHidden] {
        const Scan found = scan(folder, hidden, true, keepName);
        QMetaObject::invokeMethod(qApp, [self, generation, jump, keepName, found] {
            if (!self || self->m_scanGeneration != generation)
                return;
            // Someone may have moved on to another image in the meantime.
            self->takeScan(found, jump ? keepName : self->relative(self->currentPath()), false);
        }, Qt::QueuedConnection);
    });
}

void ImageList::takeScan(const Scan &scan, const QString &keepName, bool forceCurrent)
{
    if (m_scanning) {
        m_scanning = false;
        emit scanningChanged();
    }
    const QStringList watched = m_watcher.directories();
    // Each watched folder costs a little; far more than this is not a photo collection.
    const QStringList wanted = scan.folders.mid(0, 2000);
    if (watched != wanted) {
        if (!watched.isEmpty())
            m_watcher.removePaths(watched);
        m_watcher.addPaths(wanted);
    }
    m_entries = scan.entries;
    applySort(keepName, forceCurrent);
}

void ImageList::setSubfolders(bool on)
{
    if (on == m_subfolders)
        return;
    m_subfolders = on;
    if (!on && m_scanning) {
        m_scanning = false;
        emit scanningChanged();
    }
    emit optionsChanged();
    if (!m_folder.isEmpty())
        rescan(currentPath());
}

QStringList ImageList::matching(const QVariantMap &filter) const
{
    const Matcher m(filter);
    if (m.everything())
        return m_allPaths;
    QStringList out;
    for (qsizetype i = 0; i < m_entries.size(); ++i) {
        const Entry &e = m_entries.at(i);
        if (m.matches(e.name, e.suffix, e.mtime))
            out << m_allPaths.at(i);
    }
    return out;
}

QVariantMap ImageList::facets() const
{
    QMap<QString, int> types;
    QMap<int, QMap<int, int>> dates;
    for (const Entry &e : m_entries) {
        ++types[typeOf(e.suffix)];
        const QDate d = QDateTime::fromMSecsSinceEpoch(e.mtime).date();
        ++dates[d.year()][d.month()];
    }
    QVariantList t, y;
    for (auto it = types.cbegin(); it != types.cend(); ++it)
        t << QVariantMap{ { QStringLiteral("id"), it.key() }, { QStringLiteral("label"), it.key().toUpper() }, { QStringLiteral("count"), it.value() } };
    std::stable_sort(t.begin(), t.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("count")).toInt() > b.toMap().value(QStringLiteral("count")).toInt();
    });
    for (auto it = dates.cbegin(); it != dates.cend(); ++it) {
        QVariantList months;
        int total = 0;
        for (auto m = it.value().cbegin(); m != it.value().cend(); ++m) {
            months << QVariantMap{ { QStringLiteral("month"), m.key() }, { QStringLiteral("count"), m.value() } };
            total += m.value();
        }
        y.prepend(QVariantMap{ { QStringLiteral("year"), it.key() }, { QStringLiteral("count"), total }, { QStringLiteral("months"), months } });
    }
    return { { QStringLiteral("types"), t }, { QStringLiteral("years"), y } };
}

void ImageList::browse(const QVariantMap &filter, const QString &path)
{
    m_filter = Matcher(filter).everything() ? QVariantMap() : filter;
    const QString old = currentPath();
    applySort(relative(path), false);
    if (currentPath() == old)
        emit listChanged(); // the filter may have changed without changing what is listed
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

    QStringList all, files;
    all.reserve(m_entries.size());
    for (const Entry &e : std::as_const(m_entries))
        all << m_folder + QLatin1Char('/') + e.name;
    auto collect = [&](const Matcher &m) {
        files.clear();
        for (const Entry &e : std::as_const(m_entries))
            if (m.matches(e.name, e.suffix, e.mtime))
                files << e.name;
        return keepName.isEmpty() ? -1 : int(files.indexOf(keepName));
    };
    int index = collect(Matcher(m_filter));
    // The filter must never hide the image being shown, nor leave nothing to show.
    if (!m_filter.isEmpty() && index < 0
        && (files.isEmpty() || all.contains(m_folder + QLatin1Char('/') + keepName))) {
        m_filter.clear();
        index = collect(Matcher(m_filter));
    }
    if (index < 0 && !files.isEmpty()) {
        // The shown file went away: stay at the same position.
        index = std::clamp(m_index, 0, int(files.size()) - 1);
    }
    const QString oldPath = currentPath();
    const bool listSame = files == m_files && all == m_allPaths;
    m_allPaths = all;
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
        applySort(relative(currentPath()), false);
}

void ImageList::setSortAscending(bool asc)
{
    if (asc == m_sortAscending)
        return;
    m_sortAscending = asc;
    QSettings(QStringLiteral("kuva"), QStringLiteral("kuva")).setValue(QStringLiteral("browse/sortAscending"), asc);
    emit sortChanged();
    if (!m_folder.isEmpty())
        applySort(relative(currentPath()), false);
}

QString ImageList::nameAt(int index) const
{
    return (index < 0 || index >= m_files.size()) ? QString() : m_files.at(index).section(QLatin1Char('/'), -1);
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
        if (e.name == m_files.at(m_index)) {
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
    return nameAt(m_index);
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

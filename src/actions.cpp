// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "actions.h"
#include "shellstate.h"

#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeData>
#include <QProcess>
#include <QSaveFile>
#include <QScreen>
#include <QStandardPaths>
#include <QUrl>
#include <QDateTime>

#include <sys/stat.h>
#include <unistd.h>
#include <cstdio>

namespace {

// Runs a short command; returns its output (stdout + stderr), or a null string if it
// couldn't start.
QString run(const QString &program, const QStringList &args, bool *ok = nullptr)
{
    QProcess p;
    p.setProcessChannelMode(QProcess::MergedChannels);
    p.start(program, args);
    if (!p.waitForStarted(2000)) {
        if (ok) *ok = false;
        return {};
    }
    p.waitForFinished(5000);
    if (ok) *ok = p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0;
    return QString::fromUtf8(p.readAll()).trimmed();
}

// Keeps NewShell's restore file in step: "MON|/path" lines, "" monitor = every monitor.
void recordForShell(const QString &path, const QString &monitor)
{
    const QString dir = ShellState::dir();
    QDir().mkpath(dir);
    const QString file = dir + QStringLiteral("/wallpapers");

    QStringList all, perMonitor;
    QFile in(file);
    if (!monitor.isEmpty() && in.open(QIODevice::ReadOnly | QIODevice::Text)) {
        for (const QString &line : QString::fromUtf8(in.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            const QString mon = line.section(QLatin1Char('|'), 0, 0);
            if (mon == monitor)
                continue;
            (mon.isEmpty() ? all : perMonitor) << line;
        }
    }
    // "Every monitor" first, so a single monitor's own choice is applied after it.
    (monitor.isEmpty() ? all : perMonitor) << monitor + QLatin1Char('|') + path;
    QSaveFile out(file);
    if (out.open(QIODevice::WriteOnly | QIODevice::Text)) {
        out.write((all + perMonitor).join(QLatin1Char('\n')).toUtf8() + '\n');
        out.commit();
    }
}

// awww, and swww as it was called before: the same program with the same options.
QStringList awww()
{
    QStringList found;
    for (const char *name : {"awww", "swww"})
        if (!QStandardPaths::findExecutable(QLatin1String(name)).isEmpty())
            found << QLatin1String(name);
    return found;
}

} // namespace

QStringList Actions::monitors() const
{
    QStringList names;
    // Hyprland's own names first: they are what hyprpaper and NewShell expect.
    if (!QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty()) {
        bool ok = false;
        const QString out = run(QStringLiteral("hyprctl"), {QStringLiteral("monitors"), QStringLiteral("-j")}, &ok);
        const QJsonArray arr = QJsonDocument::fromJson(out.toUtf8()).array();
        for (const QJsonValue &v : arr) {
            const QString n = v.toObject().value(QStringLiteral("name")).toString();
            if (!n.isEmpty())
                names << n;
        }
    }
    if (names.isEmpty()) {
        for (QScreen *s : QGuiApplication::screens())
            names << s->name();
    }
    return names;
}

QVariantList Actions::monitorSizes() const
{
    QVariantList list;
    for (const QScreen *s : QGuiApplication::screens()) {
        const QSizeF size = QSizeF(s->size()) * s->devicePixelRatio();
        list << QVariantMap{ { QStringLiteral("name"), s->name() },
                             { QStringLiteral("width"), qRound(size.width()) },
                             { QStringLiteral("height"), qRound(size.height()) } };
    }
    return list;
}

QString Actions::setWallpaper(const QString &path, const QString &monitor)
{
    const QString abs = QFileInfo(path).absoluteFilePath();
    if (!QFileInfo(abs).isFile())
        return tr("The file is gone.");
    const QStringList targets = monitor.isEmpty() ? monitors() : QStringList{monitor};

    if (!QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty()) {
        QString error;
        for (const QString &mon : targets) {
            const QString arg = mon + QLatin1Char(',') + abs;
            QString out = run(QStringLiteral("hyprctl"), {QStringLiteral("hyprpaper"), QStringLiteral("wallpaper"), arg});
            if (!out.contains(QLatin1String("ok"), Qt::CaseInsensitive)) {
                // Older hyprpaper wants the picture preloaded first.
                run(QStringLiteral("hyprctl"), {QStringLiteral("hyprpaper"), QStringLiteral("preload"), abs});
                out = run(QStringLiteral("hyprctl"), {QStringLiteral("hyprpaper"), QStringLiteral("wallpaper"), arg});
            }
            if (!out.contains(QLatin1String("ok"), Qt::CaseInsensitive))
                error = out.isEmpty() ? tr("hyprpaper didn't answer. Is it running?") : out;
        }
        if (error.isEmpty()) {
            recordForShell(abs, monitor);
            return {};
        }
        // hyprpaper not running: try awww below before giving up.
        if (awww().isEmpty())
            return error;
    }

    const QStringList tools = awww();
    QString error;
    for (const QString &tool : tools) {
        QStringList args{QStringLiteral("img"), abs, QStringLiteral("--transition-type"), QStringLiteral("grow")};
        if (!monitor.isEmpty())
            args << QStringLiteral("--outputs") << monitor;
        bool ok = false;
        const QString out = run(tool, args, &ok);
        if (ok) {
            recordForShell(abs, monitor);
            return {};
        }
        if (error.isEmpty())
            error = out.isEmpty() ? tr("%1 failed.").arg(tool) : out;
    }
    return tools.isEmpty() ? tr("No wallpaper tool found (hyprpaper or awww).") : error;
}

bool Actions::copyImage(const QString &path) const
{
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QImage img = reader.read();
    if (img.isNull())
        return false;
    auto *mime = new QMimeData;
    mime->setImageData(img);
    mime->setUrls({QUrl::fromLocalFile(QFileInfo(path).absoluteFilePath())});
    QGuiApplication::clipboard()->setMimeData(mime);
    return true;
}

// freedesktop.org trash: the home trash when the file is on the same drive, otherwise
// that drive's own .Trash-$uid at its top. (QFile::moveToTrash in older Qt can misplace
// files when the home trash doesn't exist yet, so this is done by hand.)
QString Actions::trash(const QString &path) const
{
    const QFileInfo fi(path);
    if (!fi.exists())
        return {};
    const QString abs = fi.absoluteFilePath();
    struct stat fileStat{};
    if (::lstat(QFile::encodeName(abs).constData(), &fileStat) != 0)
        return {};

    QString dataHome = qEnvironmentVariable("XDG_DATA_HOME");
    if (dataHome.isEmpty())
        dataHome = QDir::homePath() + QStringLiteral("/.local/share");
    QString trashDir = dataHome + QStringLiteral("/Trash");
    bool topdir = false;
    QDir().mkpath(dataHome);
    struct stat homeStat{};
    if (::stat(QFile::encodeName(dataHome).constData(), &homeStat) != 0 || homeStat.st_dev != fileStat.st_dev) {
        // Find the top of the file's drive: climb while the device stays the same.
        QString top = fi.absolutePath();
        while (top != QLatin1String("/")) {
            const QString up = QFileInfo(top).absolutePath();
            struct stat upStat{};
            if (::stat(QFile::encodeName(up).constData(), &upStat) != 0 || upStat.st_dev != fileStat.st_dev)
                break;
            top = up;
        }
        trashDir = (top == QLatin1String("/") ? QString() : top) + QStringLiteral("/.Trash-") + QString::number(::getuid());
        topdir = true;
    }
    const QString filesDir = trashDir + QStringLiteral("/files");
    const QString infoDir = trashDir + QStringLiteral("/info");
    if (!QDir().mkpath(filesDir) || !QDir().mkpath(infoDir))
        return {};
    ::chmod(QFile::encodeName(trashDir).constData(), 0700);

    // A free name: "name.ext", "name.2.ext", … (reserved by creating the .trashinfo first)
    const QString base = fi.completeBaseName(), suffix = fi.suffix();
    QString name = fi.fileName();
    QFile info;
    for (int n = 2; ; ++n) {
        info.setFileName(infoDir + QLatin1Char('/') + name + QStringLiteral(".trashinfo"));
        if (!QFileInfo::exists(filesDir + QLatin1Char('/') + name) && info.open(QIODevice::NewOnly | QIODevice::WriteOnly))
            break;
        if (n > 9999)
            return {};
        name = base + QLatin1Char('.') + QString::number(n) + (suffix.isEmpty() ? QString() : QLatin1Char('.') + suffix);
    }
    // Topdir trashes store the path relative to the drive's top.
    QString stored = abs;
    if (topdir) {
        const QString top = QFileInfo(trashDir).absolutePath();
        if (top != QLatin1String("/") && abs.startsWith(top + QLatin1Char('/')))
            stored = abs.mid(top.size() + 1);
    }
    info.write("[Trash Info]\nPath=" + QUrl::toPercentEncoding(stored, "/") + "\nDeletionDate="
               + QDateTime::currentDateTime().toString(Qt::ISODate).toUtf8() + "\n");
    info.close();

    const QString target = filesDir + QLatin1Char('/') + name;
    if (::rename(QFile::encodeName(abs).constData(), QFile::encodeName(target).constData()) != 0) {
        info.remove();
        return {};
    }
    return target;
}

bool Actions::untrash(const QString &trashedPath, const QString &originalPath) const
{
    if (QFileInfo::exists(originalPath) || !QFileInfo::exists(trashedPath))
        return false;
    QDir().mkpath(QFileInfo(originalPath).absolutePath());
    if (!QFile::rename(trashedPath, originalPath))
        return false;
    // ".../Trash/files/name" -> ".../Trash/info/name.trashinfo"
    const QFileInfo t(trashedPath);
    const QString info = QFileInfo(t.absolutePath()).absolutePath() + QStringLiteral("/info/")
                         + t.fileName() + QStringLiteral(".trashinfo");
    QFile::remove(info);
    return true;
}

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "batch.h"

#include "actions.h"
#include "editor.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMimeData>
#include <QPointer>
#include <QSet>
#include <QThread>
#include <QUrl>
#include <algorithm>

struct Batch::Run
{
    QString kind;
    QList<Task> tasks;
    QList<Outcome> outcomes;
    QStringList errors;
    QVariantMap extra;
    std::atomic<bool> cancelled{false};
    int left = 0;  // main thread only
};

namespace {

// Hands out names in one folder that neither exist nor were handed out before.
class FreeNames
{
public:
    explicit FreeNames(const QString &folder) : m_folder(folder) {}
    QString take(const QString &stem, const QString &ext)
    {
        const QString tail = ext.isEmpty() ? QString() : QLatin1Char('.') + ext;
        QString path = m_folder + QLatin1Char('/') + stem + tail;
        for (int n = 2; m_taken.contains(path) || QFileInfo::exists(path); ++n)
            path = m_folder + QLatin1Char('/') + stem + QLatin1Char('-') + QString::number(n) + tail;
        m_taken.insert(path);
        return path;
    }

private:
    QString m_folder;
    QSet<QString> m_taken;
};

// QFile copies (which moving to another drive also does) lose the date a photo was taken by.
void keepDate(const QString &path, const QDateTime &modified)
{
    QFile f(path);
    if (QFileInfo(path).lastModified() != modified && f.open(QIODevice::ReadWrite | QIODevice::ExistingOnly))
        f.setFileTime(modified, QFileDevice::FileModificationTime);
}

} // namespace

Batch::Batch(QObject *parent) : QObject(parent) {}

Batch::~Batch()
{
    cancel();
    m_pool.waitForDone();
}

bool Batch::start(const QString &kind, QList<Task> tasks, int threads, Work work, const QVariantMap &extra)
{
    if (m_run || tasks.isEmpty())
        return false;
    auto run = std::make_shared<Run>();
    run->kind = kind;
    run->tasks = std::move(tasks);
    const int n = int(run->tasks.size());
    run->outcomes = QList<Outcome>(n, Skipped);
    run->errors = QStringList(n, QString());
    run->tasks.detach();
    run->extra = extra;
    run->left = n;
    m_run = run;
    m_kind = kind;
    m_done = 0;
    m_total = n;
    emit busyChanged();
    emit progress();

    // Each worker only touches its own slots, through pointers taken here.
    Task *task = run->tasks.data();
    Outcome *outcome = run->outcomes.data();
    QString *error = run->errors.data();
    m_pool.setMaxThreadCount(threads);
    QPointer<Batch> self(this);
    for (int i = 0; i < n; ++i) {
        m_pool.start([self, run, work, t = task + i, o = outcome + i, e = error + i] {
            if (!run->cancelled)
                *o = work(*t, e);
            QMetaObject::invokeMethod(qApp, [self, run] {
                if (self)
                    self->taskFinished(run);
            }, Qt::QueuedConnection);
        });
    }
    return true;
}

void Batch::taskFinished(const std::shared_ptr<Run> &run)
{
    ++m_done;
    emit progress();
    if (--run->left > 0)
        return;

    int ok = 0, failed = 0, skipped = 0;
    QString firstError;
    QVariantList pairs;
    for (int i = 0; i < run->tasks.size(); ++i) {
        switch (run->outcomes.at(i)) {
        case Done:
            ++ok;
            pairs << QVariantMap{ { QStringLiteral("from"), run->tasks.at(i).from }, { QStringLiteral("to"), run->tasks.at(i).to } };
            break;
        case Failed:
            ++failed;
            if (firstError.isEmpty())
                firstError = run->errors.at(i);
            break;
        case Skipped:
            ++skipped;
            break;
        }
    }
    QVariantMap result = run->extra;
    result.insert(QStringLiteral("kind"), run->kind);
    result.insert(QStringLiteral("ok"), ok);
    result.insert(QStringLiteral("failed"), failed);
    result.insert(QStringLiteral("skipped"), skipped);
    result.insert(QStringLiteral("cancelled"), run->cancelled.load());
    result.insert(QStringLiteral("error"), firstError);
    result.insert(QStringLiteral("pairs"), pairs);
    m_run.reset();
    emit busyChanged();
    emit finished(result);
}

void Batch::cancel()
{
    if (m_run)
        m_run->cancelled = true;
}

bool Batch::trash(const QStringList &paths)
{
    QList<Task> tasks;
    for (const QString &p : paths)
        tasks << Task{ p, {} };
    return start(QStringLiteral("trash"), tasks, 1, [](Task &t, QString *error) {
        t.to = Actions().trash(t.from);
        if (!t.to.isEmpty())
            return Done;
        *error = tr("%1 couldn't be moved to the Trash").arg(QFileInfo(t.from).fileName());
        return Failed;
    });
}

bool Batch::rotate(const QStringList &paths, int degrees)
{
    QList<Task> tasks;
    for (const QString &p : paths)
        tasks << Task{ p, p };
    return start(QStringLiteral("rotate"), tasks, 1, [degrees](Task &t, QString *error) {
        if (!Editor::isLosslessJpeg(t.from))
            return Skipped;
        return Editor::rotateNow(t.from, degrees, error) ? Done : Failed;
    }, { { QStringLiteral("degrees"), degrees } });
}

bool Batch::transfer(const QStringList &paths, const QString &folder, bool move)
{
    const QString dir = QDir::cleanPath(folder);
    if (dir.isEmpty() || !QFileInfo(dir).isDir())
        return false;
    FreeNames names(dir);
    QList<Task> tasks;
    for (const QString &p : paths) {
        const QFileInfo fi(p);
        if (move && fi.absolutePath() == dir)
            continue;
        tasks << Task{ p, names.take(fi.completeBaseName(), fi.suffix()) };
    }
    return start(move ? QStringLiteral("move") : QStringLiteral("copy"), tasks, 1, [move](Task &t, QString *error) {
        const QDateTime modified = QFileInfo(t.from).lastModified();
        QFile f(t.from);
        if (!(move ? f.rename(t.to) : f.copy(t.to))) {
            *error = f.errorString();
            return Failed;
        }
        keepDate(t.to, modified);
        return Done;
    }, { { QStringLiteral("folder"), dir } });
}

bool Batch::exportAll(const QStringList &paths, const QVariantMap &options)
{
    const QString dir = QDir::cleanPath(options.value(QStringLiteral("folder")).toString());
    if (dir.isEmpty() || !QFileInfo(dir).isDir())
        return false;
    QString suffix = options.value(QStringLiteral("suffix")).toString();
    suffix.remove(QLatin1Char('/'));
    const QString ext = options.value(QStringLiteral("ext")).toString();
    FreeNames names(dir);
    QList<Task> tasks;
    for (const QString &p : paths)
        tasks << Task{ p, names.take(QFileInfo(p).completeBaseName() + suffix, ext) };
    // Every thread holds a whole decoded image, so not one per core.
    const int threads = std::clamp(QThread::idealThreadCount() / 2, 1, 4);
    return start(QStringLiteral("export"), tasks, threads, [options](Task &t, QString *error) {
        QVariantMap o = options;
        o.insert(QStringLiteral("path"), t.from);
        o.insert(QStringLiteral("target"), t.to);
        if (Editor::exportNow(o, error))
            return Done;
        *error = QFileInfo(t.from).fileName() + QStringLiteral(": ") + *error;
        return Failed;
    }, { { QStringLiteral("folder"), dir } });
}

bool Batch::restore(const QVariantList &pairs, bool fromTrash)
{
    QList<Task> tasks;
    for (const QVariant &v : pairs) {
        const QVariantMap m = v.toMap();
        tasks << Task{ m.value(QStringLiteral("to")).toString(), m.value(QStringLiteral("from")).toString() };
    }
    return start(QStringLiteral("restore"), tasks, 1, [fromTrash](Task &t, QString *error) {
        const QDateTime modified = QFileInfo(t.from).lastModified();
        const bool ok = fromTrash ? Actions().untrash(t.from, t.to)
                                  : !QFileInfo::exists(t.to) && QFile::rename(t.from, t.to);
        if (!ok) {
            *error = tr("%1 couldn't be put back").arg(QFileInfo(t.to).fileName());
            return Failed;
        }
        keepDate(t.to, modified);
        return Done;
    });
}

void Batch::copyFiles(const QStringList &paths) const
{
    QList<QUrl> urls;
    QByteArray gnome = "copy";
    for (const QString &p : paths) {
        urls << QUrl::fromLocalFile(p);
        gnome += '\n' + urls.last().toEncoded();
    }
    auto *mime = new QMimeData;
    mime->setUrls(urls);
    mime->setText(paths.join(QLatin1Char('\n')));
    // What Nautilus, Thunar and others look for when pasting files.
    mime->setData(QStringLiteral("x-special/gnome-copied-files"), gnome);
    QGuiApplication::clipboard()->setMimeData(mime);
}

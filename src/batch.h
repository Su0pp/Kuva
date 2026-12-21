// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QStringList>
#include <QThreadPool>
#include <QVariantList>
#include <QVariantMap>
#include <atomic>
#include <functional>
#include <memory>

// The same action on many files (the grid's selection), in the background and one batch
// at a time. Nothing is ever overwritten: a taken name gets a number ("photo-2.jpg").
class Batch : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // "trash", "rotate", "move", "copy", "export" or "restore"
    Q_PROPERTY(QString kind READ kind NOTIFY busyChanged)
    Q_PROPERTY(int done READ done NOTIFY progress)
    Q_PROPERTY(int total READ total NOTIFY busyChanged)

public:
    explicit Batch(QObject *parent = nullptr);
    ~Batch() override;

    bool busy() const { return m_run != nullptr; }
    QString kind() const { return m_kind; }
    int done() const { return m_done; }
    int total() const { return m_total; }

    // Each starts in the background and ends with finished(); false if one is running already.
    Q_INVOKABLE bool trash(const QStringList &paths);
    // Lossless; anything but a writable JPEG is skipped.
    Q_INVOKABLE bool rotate(const QStringList &paths, int degrees);
    // Files keep their modification date, also when moved to another drive.
    Q_INVOKABLE bool transfer(const QStringList &paths, const QString &folder, bool move);
    // options: format, ext, longest, quality, metadata (see Editor::exportImage), folder,
    // suffix (added to each name).
    Q_INVOKABLE bool exportAll(const QStringList &paths, const QVariantMap &options);
    // Undoes a trash or move from the `pairs` of its result.
    Q_INVOKABLE bool restore(const QVariantList &pairs, bool fromTrash);
    // The file being worked on is finished, the rest is left alone.
    Q_INVOKABLE void cancel();

    // Puts the files on the clipboard, for pasting in a file manager or a chat.
    Q_INVOKABLE void copyFiles(const QStringList &paths) const;

signals:
    void busyChanged();
    void progress();
    // kind, ok, failed, skipped (counts), cancelled, error (the first one), degrees,
    // folder, pairs: [{ from, to }] of what was done
    void finished(const QVariantMap &result);

private:
    enum Outcome { Done, Failed, Skipped };
    struct Task { QString from, to; };
    // Does one task; may change `to` to where the file really went.
    using Work = std::function<Outcome(Task &task, QString *error)>;
    struct Run;
    bool start(const QString &kind, QList<Task> tasks, int threads, Work work, const QVariantMap &extra = {});
    void taskFinished(const std::shared_ptr<Run> &run);

    std::shared_ptr<Run> m_run;
    QThreadPool m_pool;
    QString m_kind;
    int m_done = 0;
    int m_total = 0;
};

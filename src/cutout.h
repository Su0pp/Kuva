// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QTemporaryDir>
#include <memory>

#include <QJsonObject>

class QNetworkAccessManager;
class QNetworkReply;
class QProcess;

// Removes the background of a picture, on this computer. The work is done by a process of
// its own (cutouttool.h); this starts it, and downloads the model it needs when asked to.
// The result is a PNG in the cache folder, which goes away when Kuva closes.
class Cutout : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // "", "working" or "downloading"
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    // Of the download, 0 to 1.
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(bool hasModel READ hasModel NOTIFY modelChanged)
    Q_PROPERTY(int modelMegabytes READ modelMegabytes CONSTANT)

public:
    explicit Cutout(QObject *parent = nullptr);
    ~Cutout() override;

    QString state() const { return m_state; }
    double progress() const { return m_progress; }
    bool hasModel() const;
    int modelMegabytes() const;

    // Ends in finished(), failed(), needsEngine() or needsModel(). A new call replaces the last.
    Q_INVOKABLE void start(const QString &path);
    // The same, for what a loop is drawn around: [x0, y0, x1, y1, …] in the picture's own
    // pixels. `exact` keeps all that is inside; `base` is an earlier result to add it to.
    Q_INVOKABLE void startAround(const QString &path, const QVariantList &loop, bool exact, const QString &base);
    // The last thing asked for once more, such as after downloading the model.
    Q_INVOKABLE void retry();
    // Stops the work or the download.
    Q_INVOKABLE void cancel();
    // Ends in modelReady() or downloadFailed().
    Q_INVOKABLE void download();
    Q_INVOKABLE void removeModel();

signals:
    void stateChanged();
    void progressChanged();
    void modelChanged();
    // `keptLoop`: nothing stood out inside the loop, so all of it was kept.
    void finished(const QString &path, const QString &file, bool keptLoop);
    void failed(const QString &path, const QString &message);
    void needsEngine();
    void needsModel();
    void modelReady();
    void downloadFailed(const QString &message);

private:
    static QString modelPath();
    void setState(const QString &state);
    void begin();
    void run();
    QProcess *tool(const QStringList &args);

    QString m_state;
    double m_progress = 0;
    bool m_engineSeen = false;
    int m_count = 0;
    QPointer<QProcess> m_process;
    QPointer<QNetworkReply> m_reply;
    QNetworkAccessManager *m_network = nullptr;
    std::unique_ptr<QTemporaryDir> m_dir;
    QHash<QString, QString> m_done;     // picture (with its date and size) → result
    QString m_path;
    QJsonObject m_job;                  // what cutouttool is told
};

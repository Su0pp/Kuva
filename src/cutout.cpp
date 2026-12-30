// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "cutout.h"

#include "cutouttool.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>

// ISNet, trained for general use (https://github.com/xuebinqin/DIS), as ONNX by the rembg project.
static const char kUrl[] = "https://github.com/danielgatis/rembg/releases/download/v0.0.0/isnet-general-use.onnx";
static const char kSha256[] = "60920e99c45464f2ba57bee2ad08c919a52bbf852739e96947fbb4358c0d964a";
static constexpr qint64 kBytes = 178648008;

Cutout::Cutout(QObject *parent) : QObject(parent) {}

Cutout::~Cutout()
{
    if (m_process) {
        m_process->disconnect(this);
        m_process->kill();
        m_process->waitForFinished(1000);
    }
    if (m_reply)
        m_reply->disconnect(this);
}

QString Cutout::modelPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/kuva/models/isnet-general-use.onnx");
}

bool Cutout::hasModel() const { return QFileInfo(modelPath()).size() == kBytes; }
int Cutout::modelMegabytes() const { return int((kBytes + 500000) / 1000000); }

void Cutout::setState(const QString &state)
{
    if (m_state == state)
        return;
    m_state = state;
    emit stateChanged();
}

QProcess *Cutout::tool(const QStringList &args)
{
    auto *p = new QProcess(this);
    p->setProgram(QCoreApplication::applicationFilePath());
    p->setArguments(QStringList{ QStringLiteral("--cut-out") } + args);
    p->setStandardOutputFile(QProcess::nullDevice());
    connect(p, &QProcess::finished, p, &QObject::deleteLater);
    m_process = p;
    return p;
}

// Tells a picture from what it was before a change.
static QString keyOf(const QString &path)
{
    const QFileInfo fi(path);
    return path + QLatin1Char('|') + QString::number(fi.lastModified().toMSecsSinceEpoch()) + QLatin1Char('|') + QString::number(fi.size());
}

void Cutout::start(const QString &path)
{
    cancel();
    const QString done = m_done.value(keyOf(path));
    if (!done.isEmpty() && QFileInfo::exists(done)) {
        emit finished(path, done, false);
        return;
    }
    m_path = path;
    m_job = { { QStringLiteral("picture"), path } };
    begin();
}

void Cutout::startAround(const QString &path, const QVariantList &loop, bool exact, const QString &base)
{
    cancel();
    m_path = path;
    m_job = { { QStringLiteral("picture"), path }, { QStringLiteral("loop"), QJsonArray::fromVariantList(loop) },
              { QStringLiteral("exact"), exact }, { QStringLiteral("base"), base } };
    begin();
}

void Cutout::retry()
{
    if (m_path.isEmpty())
        return;
    cancel();
    begin();
}

void Cutout::begin()
{
    setState(QStringLiteral("working"));
    if (m_engineSeen || m_job.value(QLatin1String("exact")).toBool()) {
        run();
        return;
    }
    // Without the engine there is no point in downloading the model either.
    QProcess *p = tool({ QStringLiteral("check") });
    connect(p, &QProcess::finished, this, [this, p](int code, QProcess::ExitStatus status) {
        if (p != m_process) return;
        m_process = nullptr;
        if (status != QProcess::NormalExit || code != CutoutTool::Done) {
            setState(QString());
            emit needsEngine();
            return;
        }
        m_engineSeen = true;
        run();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart || p != m_process) return;
        m_process = nullptr;
        p->deleteLater();
        setState(QString());
        emit failed(m_path, p->errorString());
    });
    p->start();
}

void Cutout::run()
{
    if (!m_job.value(QLatin1String("exact")).toBool() && !hasModel()) {
        setState(QString());
        emit needsModel();
        return;
    }
    if (!m_dir) {
        const QString cache = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/kuva");
        QDir().mkpath(cache);
        // Left by a Kuva that didn't get to clean up.
        const QStringList old = QDir(cache).entryList({ QStringLiteral("cutout-*") }, QDir::Dirs | QDir::NoSymLinks);
        for (const QString &d : old)
            if (QFileInfo(cache + QLatin1Char('/') + d).lastModified() < QDateTime::currentDateTime().addDays(-2))
                QDir(cache + QLatin1Char('/') + d).removeRecursively();
        m_dir = std::make_unique<QTemporaryDir>(cache + QStringLiteral("/cutout-XXXXXX"));
    }
    const QString path = m_path;
    const QString key = m_job.contains(QLatin1String("loop")) ? QString() : keyOf(path);
    const QString out = m_dir->filePath(QString::number(++m_count) + QStringLiteral(".png"));
    QJsonObject job = m_job;
    job.insert(QStringLiteral("model"), modelPath());
    job.insert(QStringLiteral("out"), out);
    QProcess *p = tool({ QStringLiteral("run") });
    connect(p, &QProcess::finished, this, [this, p, path, key, out](int code, QProcess::ExitStatus status) {
        if (p != m_process) return;
        m_process = nullptr;
        setState(QString());
        const bool normal = status == QProcess::NormalExit;
        if (normal && (code == CutoutTool::Done || code == CutoutTool::KeptLoop) && QFileInfo(out).size() > 0) {
            if (!key.isEmpty()) m_done.insert(key, out);
            emit finished(path, out, code == CutoutTool::KeptLoop);
            return;
        }
        QFile::remove(out);
        if (code == CutoutTool::NoEngine && normal) {
            m_engineSeen = false;
            emit needsEngine();
        } else if (code == CutoutTool::NoSubject && normal) {
            emit failed(path, QString());
        } else {
            const QString said = QString::fromLocal8Bit(p->readAllStandardError()).trimmed().section(QLatin1Char('\n'), -1).left(120);
            // Killed from outside: nearly always for want of memory.
            emit failed(path, normal ? said : tr("it stopped unexpectedly, maybe out of memory"));
        }
    });
    p->start();
    p->write(QJsonDocument(job).toJson(QJsonDocument::Compact));
    p->closeWriteChannel();
}

void Cutout::cancel()
{
    if (m_process) {
        QProcess *p = m_process;
        m_process = nullptr;
        p->kill();
    }
    if (m_reply) {
        QNetworkReply *r = m_reply;
        m_reply = nullptr;
        r->abort();
    }
    setState(QString());
}

void Cutout::download()
{
    cancel();
    if (!m_network) {
        QNetworkProxyFactory::setUseSystemConfiguration(true);
        m_network = new QNetworkAccessManager(this);
        m_network->setTransferTimeout(30000);   // without a single byte
    }
    const QString target = modelPath();
    QDir().mkpath(QFileInfo(target).absolutePath());
    // Only put in place once it is complete and what it should be.
    auto file = std::make_shared<QSaveFile>(target);
    auto hash = std::make_shared<QCryptographicHash>(QCryptographicHash::Sha256);
    if (!file->open(QIODevice::WriteOnly)) {
        emit downloadFailed(file->errorString());
        return;
    }
    m_progress = 0;
    emit progressChanged();
    setState(QStringLiteral("downloading"));
    QNetworkRequest request{ QUrl(qEnvironmentVariable("KUVA_MODEL_URL", QLatin1String(kUrl))) };
    QNetworkReply *r = m_network->get(request);
    r->setReadBufferSize(4 * 1024 * 1024);
    m_reply = r;
    auto take = [r, file, hash] {
        const QByteArray part = r->readAll();
        hash->addData(part);
        return file->write(part) == part.size();
    };
    connect(r, &QNetworkReply::readyRead, this, [this, r, file, take] {
        if (r != m_reply) return;
        if (!take()) {      // the disk is full
            m_reply = nullptr;
            const QString why = file->errorString();
            r->abort();
            setState(QString());
            emit downloadFailed(why);
        }
    });
    connect(r, &QNetworkReply::downloadProgress, this, [this, r](qint64 got, qint64) {
        const double p = std::min(1.0, double(got) / double(kBytes));
        if (r != m_reply || (p < 1 && p - m_progress < 0.005)) return;
        m_progress = p;
        emit progressChanged();
    });
    connect(r, &QNetworkReply::finished, this, [this, r, file, hash, take] {
        r->deleteLater();
        if (r != m_reply) return;
        m_reply = nullptr;
        setState(QString());
        if (r->error() != QNetworkReply::NoError) {
            emit downloadFailed(r->errorString());
            return;
        }
        const bool written = take();
        if (hash->result().toHex() != QByteArray(kSha256)) {
            file->cancelWriting();
            emit downloadFailed(tr("the file isn't the one expected"));
        } else if (!written || !file->commit()) {
            emit downloadFailed(file->errorString());
        } else {
            emit modelChanged();
            emit modelReady();
        }
    });
}

void Cutout::removeModel()
{
    cancel();
    QFile::remove(modelPath());
    emit modelChanged();
}

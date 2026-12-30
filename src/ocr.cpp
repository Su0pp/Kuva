// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "ocr.h"

#include <QCoreApplication>
#include <QDir>
#include <QImage>
#include <QImageReader>
#include <QPainter>
#include <QPointer>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QThread>
#include <algorithm>
#include <cmath>

namespace {

struct Prepared
{
    QImage image;
    double scale = 1;  // prepared pixels per shown pixel
    QString error;
};

// What tesseract reads best: upright, no transparency, dark text on light, and text
// big enough (screenshots and other pictures up to 3200 px are doubled).
Prepared prepare(const QString &path)
{
    Prepared p;
    QImageReader reader(path);
    reader.setAutoTransform(true);
    QSize size = reader.size();
    if (reader.transformation() & QImageIOHandler::TransformationRotate90)
        size.transpose();
    const int longest = std::max(size.width(), size.height());
    if (longest > 6000) {
        p.scale = 6000.0 / longest;
        reader.setScaledSize(reader.size() * p.scale);
    }
    QImage img = reader.read();
    if (img.isNull()) {
        p.error = reader.errorString();
        return p;
    }
    if (p.scale == 1 && std::max(img.width(), img.height()) <= 3200) {
        p.scale = 2;
        img = img.scaled(img.size() * 2, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    }
    QImage flat(img.size(), QImage::Format_RGB32);
    flat.fill(Qt::white);
    {
        QPainter painter(&flat);
        painter.drawImage(0, 0, img);
    }
    QImage grey = flat.convertToFormat(QImage::Format_Grayscale8);
    // Mostly dark (a dark-theme screenshot): flip it so the text is dark.
    qint64 sum = 0;
    for (int y = 0; y < grey.height(); y += 4) {
        const uchar *row = grey.constScanLine(y);
        for (int x = 0; x < grey.width(); x += 4)
            sum += row[x];
    }
    const qint64 count = qint64((grey.height() + 3) / 4) * ((grey.width() + 3) / 4);
    if (count > 0 && sum / count < 110)
        grey.invertPixels();
    // Faint text (dim labels in an app, pencil on paper) is easily lost: take the most
    // common shade as the background, make it white and curve everything darker than it
    // further towards black.
    int hist[256] = {};
    for (int y = 0; y < grey.height(); y += 2) {
        const uchar *row = grey.constScanLine(y);
        for (int x = 0; x < grey.width(); x += 2)
            ++hist[row[x]];
    }
    const int bg = int(std::max_element(hist, hist + 256) - hist);
    if (bg >= 150) {
        uchar lut[256];
        for (int v = 0; v < 256; ++v)
            lut[v] = uchar(std::lround(255 * std::pow(std::min(1.0, v / double(bg)), 3.0)));
        for (int y = 0; y < grey.height(); ++y) {
            uchar *row = grey.scanLine(y);
            for (int x = 0; x < grey.width(); ++x)
                row[x] = lut[row[x]];
        }
    }
    p.image = grey;
    return p;
}

} // namespace

Ocr::Ocr(QObject *parent) : QObject(parent)
{
    refresh();
}

Ocr::~Ocr()
{
    if (m_cancel)
        *m_cancel = true;
}

void Ocr::refresh()
{
    m_exe = QStandardPaths::findExecutable(QStringLiteral("tesseract"));
    m_listed = false;
    emit availableChanged();
}

QStringList Ocr::languages()
{
    if (m_listed)
        return m_languages;
    m_listed = true;
    m_languages.clear();
    if (m_exe.isEmpty())
        return m_languages;
    // Quick (it only lists files), so done here.
    QProcess proc;
    proc.start(m_exe, { QStringLiteral("--list-langs") });
    if (proc.waitForFinished(5000)) {
        const QStringList lines = QString::fromUtf8(proc.readAllStandardOutput()).split(QLatin1Char('\n'));
        for (const QString &l : lines) {
            const QString code = l.trimmed();
            if (!code.isEmpty() && !code.contains(QLatin1Char(' ')) && !code.endsWith(QLatin1Char(':'))
                && code != QLatin1String("osd") && code != QLatin1String("equ"))
                m_languages << code;
        }
    }
    return m_languages;
}

void Ocr::setBusy(bool busy)
{
    if (m_busy != busy) {
        m_busy = busy;
        emit busyChanged();
    }
}

void Ocr::cancel()
{
    if (m_cancel)
        *m_cancel = true;
    m_cancel.reset();
    ++m_generation;
    setBusy(false);
}

void Ocr::recognize(const QString &path, const QStringList &langs)
{
    cancel();
    if (!available()) {
        emit failed(path, tr("tesseract isn't installed"));
        return;
    }
    QStringList use;
    for (const QString &l : langs)
        if (m_languages.contains(l))
            use << l;
    if (use.isEmpty())
        use << (m_languages.contains(QStringLiteral("eng")) ? QStringLiteral("eng") : m_languages.value(0));
    if (use.first().isEmpty()) {
        emit failed(path, tr("tesseract has no languages installed"));
        return;
    }

    auto cancelled = std::make_shared<std::atomic<bool>>(false);
    m_cancel = cancelled;
    const int generation = m_generation;
    const QString exe = m_exe;
    setBusy(true);

    QPointer<Ocr> self(this);
    QThread *thread = QThread::create([=]() {
        QVariantList words;
        QString error;
        Prepared p = prepare(path);
        QTemporaryFile tmp(QDir::tempPath() + QStringLiteral("/kuva-ocr-XXXXXX.png"));
        if (!p.error.isEmpty()) {
            error = p.error;
        } else if (!tmp.open() || !p.image.save(&tmp, "PNG")) {
            error = tr("Couldn't write a temporary file");
        } else {
            tmp.close();
            QProcess proc;
            proc.start(exe, { tmp.fileName(), QStringLiteral("stdout"), QStringLiteral("-l"),
                              use.join(QLatin1Char('+')), QStringLiteral("tsv") });
            proc.waitForStarted();
            while (!proc.waitForFinished(100)) {
                if (*cancelled || proc.state() == QProcess::NotRunning)
                    break;
            }
            if (*cancelled) {
                proc.kill();
                proc.waitForFinished(1000);
                return;
            }
            if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
                error = QString::fromUtf8(proc.readAllStandardError()).trimmed().section(QLatin1Char('\n'), -1);
                if (error.isEmpty())
                    error = tr("tesseract stopped");
            } else {
                // level page block par line word left top width height conf text
                const QList<QByteArray> rows = proc.readAllStandardOutput().split('\n');
                int lineNo = -1, parNo = -1, blockNo = -1;
                QString lastLine, lastPar, lastBlock;
                for (int i = 1; i < rows.size(); ++i) {
                    const QList<QByteArray> f = rows.at(i).split('\t');
                    if (f.size() < 12 || f.at(0) != "5")
                        continue;
                    const QString text = QString::fromUtf8(f.at(11)).trimmed();
                    const double conf = f.at(10).toDouble();
                    if (text.isEmpty() || conf < 0)
                        continue;
                    const QString block = QString::fromLatin1(f.at(1) + '.' + f.at(2));
                    const QString par = block + QLatin1Char('.') + QString::fromLatin1(f.at(3));
                    const QString line = par + QLatin1Char('.') + QString::fromLatin1(f.at(4));
                    if (block != lastBlock) { ++blockNo; lastBlock = block; }
                    if (par != lastPar) { ++parNo; lastPar = par; }
                    if (line != lastLine) { ++lineNo; lastLine = line; }
                    const double s = p.scale;
                    words.append(QVariantMap {
                        { QStringLiteral("x"), f.at(6).toDouble() / s },
                        { QStringLiteral("y"), f.at(7).toDouble() / s },
                        { QStringLiteral("w"), f.at(8).toDouble() / s },
                        { QStringLiteral("h"), f.at(9).toDouble() / s },
                        { QStringLiteral("text"), text },
                        { QStringLiteral("conf"), conf },
                        { QStringLiteral("line"), lineNo },
                        { QStringLiteral("par"), parNo },
                        { QStringLiteral("block"), blockNo },
                    });
                }
            }
        }
        if (*cancelled)
            return;
        QMetaObject::invokeMethod(qApp, [self, generation, path, words, error]() {
            if (!self || self->m_generation != generation)
                return;
            self->m_cancel.reset();
            self->setBusy(false);
            if (error.isEmpty())
                emit self->finished(path, words);
            else
                emit self->failed(path, error);
        });
    });
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    thread->start(QThread::LowPriority);
}

QString Ocr::join(const QVariantList &words) const
{
    QString out;
    int line = -1, par = -1;
    double bottom = 0, height = 0;
    for (const QVariant &v : words) {
        const QVariantMap w = v.toMap();
        const int l = w.value(QStringLiteral("line")).toInt(), p = w.value(QStringLiteral("par")).toInt();
        const double y = w.value(QStringLiteral("y")).toDouble(), h = w.value(QStringLiteral("h")).toDouble();
        if (!out.isEmpty()) {
            if (p != par)  // a new paragraph gets a blank line if there's a gap above it
                out += y - bottom > height * 1.2 ? QStringLiteral("\n\n") : QStringLiteral("\n");
            else
                out += l != line ? QStringLiteral("\n") : QStringLiteral(" ");
        }
        out += w.value(QStringLiteral("text")).toString();
        line = l;
        par = p;
        bottom = y + h;
        height = h;
    }
    return out;
}

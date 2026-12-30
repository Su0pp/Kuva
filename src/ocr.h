// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QStringList>
#include <QVariantList>
#include <atomic>
#include <memory>

// Reads the text in a picture with tesseract (an optional runtime dependency: without
// it `available` is false and nothing else happens). Results are word boxes in the
// pixels of the picture as shown (EXIF orientation applied):
//   { x, y, w, h, text, line, par, block, conf }
// in reading order; `line`, `par` and `block` number the lines, paragraphs and blocks.
class Ocr : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    Q_PROPERTY(QStringList languages READ languages NOTIFY availableChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit Ocr(QObject *parent = nullptr);
    ~Ocr() override;

    bool available() const { return !m_exe.isEmpty(); }
    // Installed language packs (tesseract's codes: eng, fin, deu…), without "osd".
    // (Asks tesseract the first time, so not before they are needed.)
    QStringList languages();
    bool busy() const { return m_busy; }

    // Looks for tesseract and its languages again.
    Q_INVOKABLE void refresh();
    // Reads `path` with `langs` (codes; empty or unknown ones fall back to English or the
    // first installed). Replies with finished() or failed(); a new call cancels the last.
    Q_INVOKABLE void recognize(const QString &path, const QStringList &langs);
    Q_INVOKABLE void cancel();
    // Words as plain text: spaces between words, a line break between lines and a blank
    // line between paragraphs.
    Q_INVOKABLE QString join(const QVariantList &words) const;

signals:
    void availableChanged();
    void busyChanged();
    void finished(const QString &path, const QVariantList &words);
    void failed(const QString &path, const QString &message);

private:
    void setBusy(bool busy);

    QString m_exe;
    QStringList m_languages;
    bool m_listed = false;
    bool m_busy = false;
    int m_generation = 0;
    std::shared_ptr<std::atomic<bool>> m_cancel;
};

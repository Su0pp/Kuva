// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QString>
#include <QTimer>
#include <QVariantList>

// What only the pixels tell about an image, for the details pane: the histogram, whether
// anything in it is really see-through, its colour profile and bit depth. Worked out in
// the background, and only while `path` is set.
class ImageStats : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    // True once the values below belong to `path`.
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    // Red, green and blue: three lists of `bins` heights, 0 to 1.
    Q_PROPERTY(QVariantList histogram READ histogram NOTIFY changed)
    Q_PROPERTY(bool transparent READ transparent NOTIFY changed)
    // Name of the embedded profile, "" for none.
    Q_PROPERTY(QString profile READ profile NOTIFY changed)
    Q_PROPERTY(QString depth READ depth NOTIFY changed)

public:
    static constexpr int bins = 128;
    struct Result {
        QVariantList histogram;
        bool transparent = false;
        QString profile;
        QString depth;
    };

    explicit ImageStats(QObject *parent = nullptr);
    QString path() const { return m_path; }
    void setPath(const QString &path);
    bool ready() const { return m_ready; }
    QVariantList histogram() const { return m_result.histogram; }
    bool transparent() const { return m_result.transparent; }
    QString profile() const { return m_result.profile; }
    QString depth() const { return m_result.depth; }
    // The file was rewritten: work it out again.
    Q_INVOKABLE void refresh();

    static Result measure(const QString &path);

signals:
    void pathChanged();
    void changed();

private:
    void run();

    QString m_path;
    Result m_result;
    bool m_ready = false;
    int m_generation = 0;
    QTimer m_delay;
};

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QHash>
#include <QQmlEngine>
#include <QStringList>
#include <QThreadPool>
#include <QVariantList>
#include <array>
#include <atomic>
#include <memory>

// Finds copies among a list of images by looking at them, so a resized, re-compressed or
// converted copy counts too. Every image is reduced to a small grid of colours (from its
// cached thumbnail, so a second look is quick), and the grids are compared.
class Duplicates : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int done READ done NOTIFY progress)
    Q_PROPERTY(int total READ total NOTIFY busyChanged)
    // How alike images have to be: 0 identical files, 1 the same picture (another size,
    // format or quality), 2 similar shots (a burst, small changes in framing or light).
    Q_PROPERTY(int level READ level WRITE setLevel NOTIFY levelChanged)
    // [{ identical, images: [{ path, width, height, bytes }] }]; in each group the one
    // with the most pixels comes first, then the biggest file, then the oldest.
    Q_PROPERTY(QVariantList groups READ groups NOTIFY groupsChanged)

public:
    static constexpr int side = 24;
    struct Signature {
        QString path;
        qint64 mtime = 0, bytes = 0;
        int width = 0, height = 0;
        bool ok = false;
        std::array<quint8, side * side * 3> fine{};
        std::array<float, side * side * 3 / 4> coarse{};  // 12 x 12, each channel's mean removed
        std::array<float, 3> mean{};
        float fineVar = 0, coarseVar = 0;
        QByteArray hash;  // only read when another file has the same size
    };
    using Sig = std::shared_ptr<Signature>;

    explicit Duplicates(QObject *parent = nullptr);
    ~Duplicates() override;

    bool busy() const { return m_busy; }
    int done() const { return m_done; }
    int total() const { return m_total; }
    int level() const { return m_level; }
    void setLevel(int level);
    QVariantList groups() const { return m_groups; }

    // Looks through these; images looked at before are only compared again.
    Q_INVOKABLE void find(const QStringList &paths);
    Q_INVOKABLE void cancel();

    static Sig read(const QString &path);
    static bool alike(const Signature &a, const Signature &b, int level);
    static QVariantList group(const QList<Sig> &all, int level);

signals:
    void busyChanged();
    void progress();
    void levelChanged();
    void groupsChanged();

private:
    void compare(int generation);

    QThreadPool m_pool;
    QHash<QString, Sig> m_known;
    QStringList m_paths;
    QVariantList m_groups;
    std::shared_ptr<std::atomic<bool>> m_stop;
    bool m_busy = false;
    int m_done = 0, m_total = 0, m_level = 1, m_generation = 0;
};

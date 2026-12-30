// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QImage>
#include <QObject>
#include <QPointF>
#include <QQmlEngine>
#include <QQuickImageProvider>
#include <QVariantMap>
#include <array>
#include <vector>

// Levels and curves: what the adjustments end with. From the viewer's edit:
//   levels   { rgb, r, g, b: [black, gamma, white, lowest, highest] }
//   curves   { rgb, r, g, b: [[x, y], …] }   sorted by x, everything from 0 to 1
// Missing ones change nothing. Each colour goes through its own levels and curve first,
// and then through the ones for all of them ("rgb").
class ToneCurves
{
public:
    static ToneCurves fromMap(const QVariantMap &adjust);
    bool isIdentity() const { return m_identity; }
    // 0 to 1 in and out; `channel` is 0, 1 or 2.
    float at(int channel, float v) const;
    // The curve alone, without the levels; `which` is 0 (rgb) to 3 (b).
    float curve(int which, float v) const;
    float level(int which, float v) const;

private:
    struct Levels { float black = 0, gamma = 1, white = 1, lowest = 0, highest = 1; bool set = false; };
    // Goes through every point and never past them in between (Fritsch-Carlson).
    struct Curve { std::vector<float> x, y, slope; };
    std::array<Levels, 4> m_levels;
    std::array<Curve, 4> m_curves;
    bool m_identity = true;
};

// For the panel in qml/CurvesCard.qml.
class Curves : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    // `n` heights along a curve given by its points.
    Q_INVOKABLE static QVariantList line(const QVariantList &points, int n);
    // How the picture's tones are spread after the adjustments given:
    // [red, green, blue], 128 heights from 0 to 1 each.
    Q_INVOKABLE QVariantList histogram(const QString &path, const QVariantMap &adjust);
    // Levels that stretch those tones from black to white.
    Q_INVOKABLE QVariantList autoLevels(const QString &path, const QVariantMap &adjust, const QString &channel);
    // The source of the table the preview's shader uses.
    Q_INVOKABLE static QString table(const QVariantMap &adjust);

private:
    QImage adjusted(const QString &path, const QVariantMap &adjust);
    QString m_path;
    QImage m_thumb;
};

// image://curves/…: 256 × 1 pixels, what each level of red, green and blue becomes.
class CurvesProvider : public QQuickImageProvider
{
public:
    CurvesProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;
};

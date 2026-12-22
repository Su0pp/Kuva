// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QColor>
#include <QImage>
#include <QObject>
#include <QQmlEngine>
#include <QVariantList>

// The exact colours of an image's pixels, from the file rather than the screen, so
// neither zoom nor smoothing changes them. As shown: converted to sRGB. The image is only
// held while `path` is set.
class ColourPicker : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    explicit ColourPicker(QObject *parent = nullptr);
    QString path() const { return m_path; }
    void setPath(const QString &path);
    bool ready() const { return !m_image.isNull(); }
    // The file was rewritten.
    Q_INVOKABLE void refresh();

    // Places are fractions of the width and height, 0 to 1.
    Q_INVOKABLE QColor at(double fx, double fy) const;
    // The `size` x `size` pixels around a place, row by row; clear beyond the edges.
    Q_INVOKABLE QVariantList around(double fx, double fy, int size) const;

    // "hex" (#rrggbb, with alpha at the end if there is any), "rgb" or "hsl", as in CSS.
    Q_INVOKABLE static QString text(const QColor &colour, const QString &format);

signals:
    void pathChanged();
    void readyChanged();

private:
    QString m_path;
    QImage m_image;
    int m_generation = 0;
};

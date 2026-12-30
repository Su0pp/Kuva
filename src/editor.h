// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QRectF>
#include <QVariantList>
#include <QVariantMap>

// Applies edits to the full-resolution file and writes the result, in the background:
// saving (over the original or as a copy), lossless JPEG rotation, and exporting.
//
// Edits are always: mirror the upright image in its own axes (flipH/flipV), turn it
// `rotation` degrees clockwise (any multiple of 90), straighten it (`tilt` degrees about the
// middle, in a frame that keeps its size), then crop (in the result's pixels; empty for none). Blur and pixelate markup go on before the crop; colour adjustments
// (adjust.h) and then the rest of the markup (markup.h) after it.
//
// Metadata: JPEG output keeps the source's EXIF (orientation reset, stale thumbnail
// dropped, size updated) and XMP, unless asked to remove the location or everything.
// Colour profiles are always kept.
class Editor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // Quality for JPEG / WebP / AVIF / JXL / HEIF when saving (setting).
    Q_PROPERTY(int quality MEMBER m_quality NOTIFY qualityChanged)

public:
    explicit Editor(QObject *parent = nullptr) : QObject(parent) {}
    bool busy() const { return m_busy; }

    // Can the edited image be written back in the file's own format? `transparent`: with
    // see-through parts, which JPEG and some others can't keep.
    Q_INVOKABLE bool canReplace(const QString &path, bool transparent = false) const;
    // The name "Save a copy" would use, e.g. "photo-edited.jpg".
    Q_INVOKABLE QString copyPath(const QString &path, bool transparent = false) const;
    // A JPEG Kuva can rotate and flip without re-encoding?
    Q_INVOKABLE static bool isLosslessJpeg(const QString &path);

    // `cutout`, when some of the background is gone: { file, marks }, the picture as cutout.h
    // left it (empty: whole) and the brush strokes on top (see Markup::brush).
    // Save the edits. A JPEG with only rotate/flip edits is saved losslessly: only its
    // orientation tag changes. Emits saved().
    Q_INVOKABLE void save(const QString &path, int rotation, bool flipH, bool flipV,
                          double tilt, const QRectF &crop, const QVariantMap &adjust, const QVariantList &marks,
                          const QVariantMap &cutout, bool replace);

    // Rotate/flip a JPEG in place without re-encoding. Emits rotated().
    Q_INVOKABLE void rotateLossless(const QString &path, int rotation, bool flipH, bool flipV);

    // Formats Kuva can export to: [{ id: "jpeg", label: "JPEG", ext: "jpg", lossy: true }, …]
    Q_INVOKABLE QVariantList exportFormats() const;

    // Export with options: path, target, format, longest (0 = original size), quality,
    // metadata ("keep", "nolocation", "none"), rotation, flipH, flipV, tilt, crop (rect), adjust (map), marks (list),
    // cutout (map). Emits exported().
    Q_INVOKABLE void exportImage(const QVariantMap &options);

    // The same work done right here (for Batch, on its own threads).
    static bool exportNow(const QVariantMap &options, QString *error);
    static bool rotateNow(const QString &path, int rotation, QString *error);

    // Adjustments that suit this image, or an empty map if it needs none.
    Q_INVOKABLE QVariantMap autoAdjust(const QString &path) const;
    Q_INVOKABLE void copyText(const QString &text) const;
    Q_INVOKABLE bool fileExists(const QString &path) const;

signals:
    void busyChanged();
    void qualityChanged();
    void saved(bool ok, const QString &path, const QString &message);
    void rotated(bool ok, const QString &path, const QString &message);
    void exported(bool ok, const QString &path, const QString &message);

private:
    struct Job;
    static void setCutout(Job &job, const QVariantMap &cutout);
    static Job exportJob(const QVariantMap &options);
    static bool process(const Job &job, QString *error);
    void start(const Job &job, int kind);

    bool m_busy = false;
    int m_quality = 95;
};

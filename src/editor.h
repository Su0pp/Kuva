#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QRectF>

// Applies edits (rotate, flip, crop) to the full-resolution file and saves it, in the
// background. JPEGs keep their EXIF/XMP (orientation reset, thumbnail dropped) and
// colour profile; other formats keep their colour profile.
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

    // Can the edited image be written back in the file's own format?
    Q_INVOKABLE bool canReplace(const QString &path) const;
    // The name "Save a copy" would use, e.g. "photo-edited.jpg".
    Q_INVOKABLE QString copyPath(const QString &path) const;
    // flipH/flipV mirror the upright image in its own axes, then it turns `rotation` degrees
    // clockwise (any multiple of 90); crop is in the result's pixels, empty for none.
    // Emits saved() when done.
    Q_INVOKABLE void save(const QString &path, int rotation, bool flipH, bool flipV,
                          const QRectF &crop, bool replace);
    Q_INVOKABLE void copyText(const QString &text) const;

signals:
    void busyChanged();
    void qualityChanged();
    void saved(bool ok, const QString &path, const QString &message);

private:
    bool m_busy = false;
    int m_quality = 95;
};

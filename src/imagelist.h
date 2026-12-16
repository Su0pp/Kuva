#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QQmlEngine>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

// The images in one folder, in natural order ("img2" before "img10"),
// and which of them is being shown.
class ImageList : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString folder READ folder NOTIFY listChanged)
    Q_PROPERTY(int count READ count NOTIFY listChanged)
    Q_PROPERTY(int currentIndex READ currentIndex WRITE setCurrentIndex NOTIFY currentChanged)
    Q_PROPERTY(QString currentPath READ currentPath NOTIFY currentChanged)
    Q_PROPERTY(QUrl currentUrl READ currentUrl NOTIFY currentChanged)
    Q_PROPERTY(QString currentName READ currentName NOTIFY currentChanged)
    Q_PROPERTY(QString currentSize READ currentSize NOTIFY currentChanged)
    Q_PROPERTY(bool currentAnimated READ currentAnimated NOTIFY currentChanged)
    Q_PROPERTY(QStringList nameFilters READ nameFilters CONSTANT)
    // width, height (after EXIF rotation; 0 if unknown), alpha, vector, format
    Q_PROPERTY(QVariantMap currentInfo READ currentInfo NOTIFY currentChanged)

public:
    explicit ImageList(QObject *parent = nullptr);

    QString folder() const { return m_folder; }
    int count() const { return m_files.size(); }
    int currentIndex() const { return m_index; }
    void setCurrentIndex(int index);
    QString currentPath() const;
    QUrl currentUrl() const;
    QString currentName() const;
    QString currentSize() const { return m_size; }
    bool currentAnimated() const { return m_animated; }
    QStringList nameFilters() const;
    QVariantMap currentInfo() const { return m_info; }
    // Why an image failed to load, in plain words.
    Q_INVOKABLE QString errorFor(const QUrl &url) const;

    // A file opens its folder at that file; a folder opens at its first image.
    Q_INVOKABLE bool open(const QString &pathOrUrl);
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void first();
    Q_INVOKABLE void last();
    // Url of the image `offset` steps away, wrapping; empty if there is none.
    Q_INVOKABLE QUrl urlAt(int offset) const;
    Q_INVOKABLE bool isImage(const QString &pathOrUrl) const;

signals:
    void listChanged();
    void currentChanged();

private:
    void rescan(const QString &keepPath);
    void updateCurrentInfo();
    static QString toLocalPath(const QString &pathOrUrl);

    QString m_folder;
    QStringList m_files; // file names inside m_folder
    int m_index = -1;
    QString m_size;
    bool m_animated = false;
    QVariantMap m_info;
    QFileSystemWatcher m_watcher;
    QTimer m_rescanTimer;
};

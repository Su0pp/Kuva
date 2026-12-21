// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QQmlEngine>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>
#include <QHash>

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
    // Full paths in display order, for the filmstrip and grid.
    Q_PROPERTY(QStringList paths READ paths NOTIFY listChanged)
    // 0 name, 1 size, 2 date modified, 3 type. Remembered.
    Q_PROPERTY(int sortKey READ sortKey WRITE setSortKey NOTIFY sortChanged)
    Q_PROPERTY(bool sortAscending READ sortAscending WRITE setSortAscending NOTIFY sortChanged)
    // EXIF and file details for the current image (see Exif::read), plus modified, folder.
    Q_PROPERTY(QVariantMap details READ details NOTIFY currentChanged)
    // Bumped when a file is rewritten in place, so cached images and thumbnails reload.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    // Settings: go round from the last image to the first (and back), and list images
    // whose names start with a dot.
    Q_PROPERTY(bool wrap MEMBER m_wrap NOTIFY optionsChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY optionsChanged)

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
    QStringList paths() const { return m_paths; }
    QVariantMap details() const { return m_details; }
    int revision() const { return m_revision; }
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool on);
    // The current file changed on disk (e.g. after saving edits over it): reload it.
    Q_INVOKABLE void reloadCurrent();
    // These files were rewritten in place: reload them and their thumbnails.
    Q_INVOKABLE void filesChanged(const QStringList &paths);
    // Re-read the folder now (after deleting or restoring a file), keeping the current one.
    Q_INVOKABLE void refresh() { if (!m_folder.isEmpty()) rescan(currentPath()); }
    int sortKey() const { return m_sortKey; }
    void setSortKey(int key);
    bool sortAscending() const { return m_sortAscending; }
    void setSortAscending(bool asc);
    Q_INVOKABLE QString nameAt(int index) const;
    // url, path, name, animated, index and info (as currentInfo) of any image in the list.
    Q_INVOKABLE QVariantMap entryAt(int index) const;
    static QVariantMap headerInfo(const QString &path, bool *animated = nullptr);
    // Why an image failed to load, in plain words.
    Q_INVOKABLE QString errorFor(const QUrl &url) const;

    // A file opens its folder at that file; a folder opens at its first image.
    Q_INVOKABLE bool open(const QString &pathOrUrl);
    // Return false at the end of the folder when wrap is off.
    Q_INVOKABLE bool next();
    Q_INVOKABLE bool previous();
    Q_INVOKABLE void first();
    Q_INVOKABLE void last();
    // Url of the image `offset` steps away, wrapping; empty if there is none.
    Q_INVOKABLE QUrl urlAt(int offset) const;
    Q_INVOKABLE bool isImage(const QString &pathOrUrl) const;

signals:
    void listChanged();
    void revisionChanged();
    void currentChanged();
    void sortChanged();
    void optionsChanged();

private:
    struct Entry {
        QString name;
        QString suffix;
        qint64 size = 0;
        qint64 mtime = 0;
    };
    void rescan(const QString &keepPath);
    void applySort(const QString &keepName, bool forceCurrent);
    void updateCurrentInfo();
    static QString toLocalPath(const QString &pathOrUrl);

    QString m_folder;
    QList<Entry> m_entries;
    QStringList m_files; // file names inside m_folder, in display order
    QStringList m_paths;
    int m_sortKey = 0;
    bool m_sortAscending = true;
    int m_index = -1;
    QString m_size;
    bool m_animated = false;
    QVariantMap m_info;
    QVariantMap m_details;
    int m_revision = 0;
    bool m_wrap = true;
    bool m_showHidden = false;
    QHash<QString, int> m_fileRevision;
    QFileSystemWatcher m_watcher;
    QTimer m_rescanTimer;
    QTimer m_trimTimer;
};

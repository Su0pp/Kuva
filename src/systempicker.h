// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QQmlEngine>
#include <QStringList>
#include <QVariantMap>

// The desktop's own file picker, asked for through xdg-desktop-portal, so whichever one is
// set up there gets used. qml/PathDialog.qml falls back to Qt's dialog on unavailable().
class SystemPicker : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit SystemPicker(QObject *parent = nullptr);
    ~SystemPicker() override;

    // One file, or a folder with `directory`. Filters are Qt style: "Images (*.png *.jpg)".
    // Asking again replaces a picker that is still open. `window` is the asking QWindow.
    Q_INVOKABLE void open(QObject *window, const QString &title, const QString &folder, bool directory,
                          const QStringList &nameFilters);
    // Encoded properly, unlike "file://" + path.
    Q_INVOKABLE static QUrl toUrl(const QString &path);
    Q_INVOKABLE static QString toPath(const QUrl &url);

signals:
    void picked(const QString &path);
    void unavailable();

private slots:
    void onResponse(uint code, const QVariantMap &results);

private:
    void listen(const QString &request);
    void stopListening();

    QString m_request;      // the open request's object path; empty when there is none
    int m_serial = 0;
    QElapsedTimer m_asked;
};

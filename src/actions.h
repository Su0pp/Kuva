// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QStringList>

// Things done with the current file: wallpaper, clipboard, trash.
class Actions : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Actions(QObject *parent = nullptr) : QObject(parent) {}

    // Connected monitors by name (DP-1, HDMI-A-1…).
    Q_INVOKABLE QStringList monitors() const;

    // Sets `path` as the wallpaper on `monitor` ("" = every monitor) through hyprpaper
    // (or swww), and records it in shell-new's state file so the shell restores it and
    // apps that follow the wallpaper's colours (Kansio) pick it up.
    // Returns "" on success, or what went wrong.
    Q_INVOKABLE QString setWallpaper(const QString &path, const QString &monitor);

    // The image itself (pixels) plus its file, so it pastes into editors, chats and
    // file managers alike.
    Q_INVOKABLE bool copyImage(const QString &path) const;

    // Moves to the freedesktop.org trash; returns where it went ("" on failure).
    Q_INVOKABLE QString trash(const QString &path) const;
    // Undoes trash(): moves it back and removes its .trashinfo.
    Q_INVOKABLE bool untrash(const QString &trashedPath, const QString &originalPath) const;
};

// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QSettings>

// Small persistent key/value store (~/.config/kuva/kuva.conf).
class Settings : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Settings(QObject *parent = nullptr)
        : QObject(parent), m_settings(QStringLiteral("kuva"), QStringLiteral("kuva")) {}

    Q_INVOKABLE QVariant value(const QString &key, const QVariant &fallback = {}) const
    {
        return m_settings.value(key, fallback);
    }
    Q_INVOKABLE void setValue(const QString &key, const QVariant &value)
    {
        m_settings.setValue(key, value);
    }

private:
    QSettings m_settings;
};

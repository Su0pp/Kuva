// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "systempicker.h"

#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QUrl>
#include <QWindow>

// A filter is a(sa(us)) on the bus: a name with (0 = glob, pattern) rules.
struct PickerRule { uint type = 0; QString pattern; };
struct PickerFilter { QString name; QList<PickerRule> rules; };
Q_DECLARE_METATYPE(PickerRule)
Q_DECLARE_METATYPE(PickerFilter)

static QDBusArgument &operator<<(QDBusArgument &a, const PickerRule &r)
{
    a.beginStructure(); a << r.type << r.pattern; a.endStructure(); return a;
}
static const QDBusArgument &operator>>(const QDBusArgument &a, PickerRule &r)
{
    a.beginStructure(); a >> r.type >> r.pattern; a.endStructure(); return a;
}
static QDBusArgument &operator<<(QDBusArgument &a, const PickerFilter &f)
{
    a.beginStructure(); a << f.name << f.rules; a.endStructure(); return a;
}
static const QDBusArgument &operator>>(const QDBusArgument &a, PickerFilter &f)
{
    a.beginStructure(); a >> f.name >> f.rules; a.endStructure(); return a;
}

static const QString kService = QStringLiteral("org.freedesktop.portal.Desktop");
static const QString kPath = QStringLiteral("/org/freedesktop/portal/desktop");
static const QString kRequest = QStringLiteral("org.freedesktop.portal.Request");

// Some pickers match globs case-sensitively: "*.jpg" becomes "*.[jJ][pP][gG]".
static QString anyCase(const QString &glob)
{
    QString out;
    for (const QChar c : glob) {
        if (c.toLower() == c.toUpper()) out += c;
        else out += QLatin1Char('[') + c.toLower() + c.toUpper() + QLatin1Char(']');
    }
    return out;
}

static QList<PickerFilter> toFilters(const QStringList &nameFilters)
{
    QList<PickerFilter> list;
    for (const QString &f : nameFilters) {
        const int open = f.lastIndexOf(QLatin1Char('(')), close = f.lastIndexOf(QLatin1Char(')'));
        if (open < 0 || close < open)
            continue;
        PickerFilter p;
        p.name = f.left(open).trimmed();
        const QStringList globs = f.mid(open + 1, close - open - 1).split(QLatin1Char(' '), Qt::SkipEmptyParts);
        for (const QString &g : globs)
            p.rules << PickerRule{ 0, anyCase(g) };
        list << p;
    }
    return list;
}

SystemPicker::SystemPicker(QObject *parent) : QObject(parent)
{
    qDBusRegisterMetaType<PickerRule>();
    qDBusRegisterMetaType<QList<PickerRule>>();
    qDBusRegisterMetaType<PickerFilter>();
    qDBusRegisterMetaType<QList<PickerFilter>>();
}

SystemPicker::~SystemPicker() { stopListening(); }

QUrl SystemPicker::toUrl(const QString &path) { return path.isEmpty() ? QUrl() : QUrl::fromLocalFile(path); }
QString SystemPicker::toPath(const QUrl &url) { return url.toLocalFile(); }

void SystemPicker::listen(const QString &request)
{
    m_request = request;
    QDBusConnection::sessionBus().connect(kService, request, kRequest, QStringLiteral("Response"),
                                          this, SLOT(onResponse(uint, QVariantMap)));
}

void SystemPicker::stopListening()
{
    if (m_request.isEmpty())
        return;
    QDBusConnection::sessionBus().disconnect(kService, m_request, kRequest, QStringLiteral("Response"),
                                             this, SLOT(onResponse(uint, QVariantMap)));
    m_request.clear();
}

void SystemPicker::open(QObject *window, const QString &title, const QString &folder, bool directory,
                        const QStringList &nameFilters)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        emit unavailable();
        return;
    }
    if (!m_request.isEmpty()) {
        bus.send(QDBusMessage::createMethodCall(kService, m_request, kRequest, QStringLiteral("Close")));
        stopListening();
    }

    // The request's path is known beforehand, so an answer can't slip by before the call returns.
    static int count = 0;
    const QString token = QStringLiteral("kuva%1_%2").arg(QCoreApplication::applicationPid()).arg(++count);
    QString sender = bus.baseService().mid(1);
    sender.replace(QLatin1Char('.'), QLatin1Char('_'));
    listen(QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token));

    QVariantMap options{ { QStringLiteral("handle_token"), token }, { QStringLiteral("modal"), true } };
    if (directory)
        options[QStringLiteral("directory")] = true;
    const QList<PickerFilter> filters = directory ? QList<PickerFilter>() : toFilters(nameFilters);
    if (!filters.isEmpty())
        options[QStringLiteral("filters")] = QVariant::fromValue(filters);
    if (!folder.isEmpty() && QFileInfo(folder).isDir())
        options[QStringLiteral("current_folder")] = QFile::encodeName(folder) + '\0';

    // Wayland would need the window exported first; without that the picker is a window of its own.
    QString parent;
    if (auto *w = qobject_cast<QWindow *>(window); w && QGuiApplication::platformName() == QLatin1String("xcb"))
        parent = QStringLiteral("x11:") + QString::number(w->winId(), 16);

    QDBusMessage call = QDBusMessage::createMethodCall(kService, kPath, QStringLiteral("org.freedesktop.portal.FileChooser"),
                                                       QStringLiteral("OpenFile"));
    call << parent << title << options;
    m_asked.start();
    const int serial = ++m_serial;
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, serial](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        if (serial != m_serial || m_request.isEmpty())
            return;     // replaced, or answered already
        const QDBusPendingReply<QDBusObjectPath> reply = *w;
        if (reply.isError()) {      // no portal, or none with a file picker
            qInfo("kuva: no system file picker (%s), using Qt's", qPrintable(reply.error().message()));
            stopListening();
            emit unavailable();
        } else if (reply.value().path() != m_request) {     // portals older than 0.9 choose their own path
            const QString path = reply.value().path();
            stopListening();
            listen(path);
        }
    });
}

void SystemPicker::onResponse(uint code, const QVariantMap &results)
{
    if (m_request.isEmpty())
        return;
    stopListening();
    if (code == 0) {
        const QString path = QUrl(results.value(QStringLiteral("uris")).toStringList().value(0)).toLocalFile();
        if (!path.isEmpty())
            emit picked(path);
    } else if (code == 2 && m_asked.elapsed() < 1000) {
        // 1 is a cancel. 2 means the picker failed, but some also send it when their window is
        // closed; nobody closes one this quickly.
        qInfo("kuva: the system file picker didn't start, using Qt's");
        emit unavailable();
    }
}

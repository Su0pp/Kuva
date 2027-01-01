// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include <QCommandLineParser>
#include <QGuiApplication>
#include <QIcon>
#include <QImageReader>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QTimer>

#ifdef __GLIBC__
#include <malloc.h>
#endif

#include "imagelist.h"
#include "thumbnails.h"
#include "bigimages.h"
#include "curves.h"
#include "cutouttool.h"

// The name, the version and the command line, for the app and for --version and --help.
static QStringList readArguments(QCoreApplication &app)
{
    app.setApplicationName(QStringLiteral("kuva"));
    app.setApplicationVersion(QStringLiteral(PROJECT_VERSION_STRING));

    QCommandLineParser cli;
    cli.setApplicationDescription(QStringLiteral("An image viewer"));
    cli.addHelpOption();
    cli.addVersionOption();
    cli.addPositionalArgument(QStringLiteral("file"), QStringLiteral("An image, or a folder of images."), QStringLiteral("[file]"));
    cli.process(app); // prints and quits for --version and --help
    return cli.positionalArguments();
}

// --version and --help only print something, so they should work without a screen too
// (over SSH, in a build). QGuiApplication aborts there.
static bool onlyPrints(int argc, char **argv)
{
    for (int i = 1; i < argc; ++i) {
        const QByteArrayView a(argv[i]);
        if (a == "--")
            return false;
        if (a == "--version" || a == "-v" || a == "--help" || a == "-h" || a == "--help-all")
            return true;
    }
    return false;
}

int main(int argc, char *argv[])
{
#ifdef __GLIBC__
    // Image buffers get memory of their own, which goes back to the system the moment they
    // are freed. Left to itself, glibc moves this limit up to 32 MB after the first big one
    // and then holds on to hundreds of megabytes while browsing photos.
    mallopt(M_MMAP_THRESHOLD, 1024 * 1024);
#endif

    int code = 0;
    if (CutoutTool::run(argc, argv, &code))
        return code;

    if (onlyPrints(argc, argv)) {
        QCoreApplication app(argc, argv);
        readArguments(app);
        return 0;
    }

    QGuiApplication app(argc, argv);
    const QStringList args = readArguments(app);
    app.setApplicationDisplayName(QStringLiteral("Kuva"));
    app.setDesktopFileName(QStringLiteral("kuva"));
    // Wayland docks take the icon from kuva.desktop; this covers X11 and window switchers.
    app.setWindowIcon(QIcon(QStringLiteral(":/Kuva/kuva.svg")));

    // Qt refuses images over 256 MB decoded by default; big panoramas need more.
    QImageReader::setAllocationLimit(2048);

    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("thumb"), new ThumbnailProvider);
    engine.addImageProvider(QStringLiteral("ambient"), new AmbientProvider);
    engine.addImageProvider(QStringLiteral("preview"), new PreviewProvider);
    engine.addImageProvider(QStringLiteral("curves"), new CurvesProvider);
    engine.addImageProvider(QStringLiteral("region"), new RegionProvider);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.load(QUrl(QStringLiteral("qrc:/Kuva/Main.qml")));

    if (!args.isEmpty()) {
        const int typeId = qmlTypeId("Kuva", 1, 0, "ImageList");
        auto *list = engine.singletonInstance<ImageList *>(typeId);
        if (list)
            list->open(args.first());
    }

    // For testing: KUVA_SNAPSHOT=/path.png [KUVA_SNAPSHOT_DELAY=ms] saves the window and quits.
    const QString snap = qEnvironmentVariable("KUVA_SNAPSHOT");
    if (!snap.isEmpty() && !engine.rootObjects().isEmpty()) {
        auto *win = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        const int delay = qEnvironmentVariableIntValue("KUVA_SNAPSHOT_DELAY");
        QTimer::singleShot(delay > 0 ? delay : 1500, &app, [win, snap] {
            if (win)
                win->grabWindow().save(snap);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}

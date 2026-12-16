// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "exif.h"

#include <QDateTime>
#include <QFile>
#include <QLocale>
#include <QObject>
#include <QtEndian>

#include <cmath>
#include <cstring>
#include <functional>

namespace {

// ------------------------------------------------------------------ TIFF walking

struct Tiff
{
    const QByteArray &d;
    bool le = true;

    bool ok(qint64 off, qint64 len) const { return off >= 0 && len >= 0 && off + len <= d.size(); }
    quint16 u16(qint64 off) const
    {
        if (!ok(off, 2)) return 0;
        const auto *p = reinterpret_cast<const uchar *>(d.constData() + off);
        return le ? qFromLittleEndian<quint16>(p) : qFromBigEndian<quint16>(p);
    }
    quint32 u32(qint64 off) const
    {
        if (!ok(off, 4)) return 0;
        const auto *p = reinterpret_cast<const uchar *>(d.constData() + off);
        return le ? qFromLittleEndian<quint32>(p) : qFromBigEndian<quint32>(p);
    }
};

struct Entry
{
    quint16 tag = 0;
    quint16 type = 0;
    quint32 count = 0;
    qint64 valueOff = 0; // where the value bytes are (inline or pointed to)
    qint64 entryOff = 0; // where the 12-byte entry starts
};

int typeSize(quint16 type)
{
    switch (type) {
    case 1: case 2: case 6: case 7: return 1;
    case 3: case 8: return 2;
    case 4: case 9: case 11: return 4;
    case 5: case 10: case 12: return 8;
    default: return 0;
    }
}

// Calls `fn` for each entry of the IFD at `off`; returns the next IFD's offset.
quint32 walkIfd(const Tiff &t, quint32 off, const std::function<void(const Entry &)> &fn)
{
    if (!t.ok(off, 2))
        return 0;
    const int n = t.u16(off);
    if (n > 1000 || !t.ok(off + 2, qint64(n) * 12 + 4))
        return 0;
    for (int i = 0; i < n; ++i) {
        Entry e;
        e.entryOff = off + 2 + i * 12;
        e.tag = t.u16(e.entryOff);
        e.type = t.u16(e.entryOff + 2);
        e.count = t.u32(e.entryOff + 4);
        const qint64 bytes = qint64(typeSize(e.type)) * e.count;
        e.valueOff = bytes <= 4 ? e.entryOff + 8 : t.u32(e.entryOff + 8);
        if (typeSize(e.type) == 0 || !t.ok(e.valueOff, bytes))
            continue;
        fn(e);
    }
    return t.u32(off + 2 + n * 12);
}

QString asString(const Tiff &t, const Entry &e)
{
    QByteArray b = t.d.mid(e.valueOff, e.count);
    const int nul = b.indexOf('\0');
    if (nul >= 0)
        b.truncate(nul);
    return QString::fromUtf8(b).trimmed();
}

double asNumber(const Tiff &t, const Entry &e, int index = 0)
{
    const qint64 at = e.valueOff + qint64(index) * typeSize(e.type);
    switch (e.type) {
    case 1: case 7: return uchar(t.d.at(at));
    case 3: return t.u16(at);
    case 8: return qint16(t.u16(at));
    case 4: return t.u32(at);
    case 9: return qint32(t.u32(at));
    case 5: { const double den = t.u32(at + 4); return den ? t.u32(at) / den : 0; }
    case 10: { const double den = qint32(t.u32(at + 4)); return den ? qint32(t.u32(at)) / den : 0; }
    default: return 0;
    }
}

QString trimNumber(double v, int decimals = 1)
{
    QString s = QString::number(v, 'f', decimals);
    if (s.contains(QLatin1Char('.'))) {
        while (s.endsWith(QLatin1Char('0'))) s.chop(1);
        if (s.endsWith(QLatin1Char('.'))) s.chop(1);
    }
    return s;
}

QString exposureText(double s)
{
    if (s <= 0)
        return {};
    if (s >= 1)
        return trimNumber(s, 1) + QStringLiteral(" s");
    return QStringLiteral("1/%1 s").arg(qRound(1.0 / s));
}

void parseTiff(const QByteArray &d, QVariantMap &out)
{
    if (d.size() < 8)
        return;
    Tiff t{d};
    if (d.startsWith("II*\0"))
        t.le = true;
    else if (d.startsWith(QByteArray("MM\0*", 4)))
        t.le = false;
    else
        return;

    quint32 exifIfd = 0, gpsIfd = 0;
    QString make, model;
    walkIfd(t, t.u32(4), [&](const Entry &e) {
        switch (e.tag) {
        case 0x010F: make = asString(t, e); break;
        case 0x0110: model = asString(t, e); break;
        case 0x0131: out.insert(QStringLiteral("software"), asString(t, e)); break;
        case 0x0112: out.insert(QStringLiteral("orientation"), int(asNumber(t, e))); break;
        case 0x013B: out.insert(QStringLiteral("artist"), asString(t, e)); break;
        case 0x8298: out.insert(QStringLiteral("copyright"), asString(t, e)); break;
        case 0x0132: if (!out.contains(QStringLiteral("taken"))) out.insert(QStringLiteral("modifiedExif"), asString(t, e)); break;
        case 0x8769: exifIfd = quint32(asNumber(t, e)); break;
        case 0x8825: gpsIfd = quint32(asNumber(t, e)); break;
        default: break;
        }
    });
    // "Canon Canon EOS R6" -> "Canon EOS R6"
    if (!make.isEmpty())
        out.insert(QStringLiteral("make"), make);
    if (!model.isEmpty()) {
        QString full = model;
        const QString firstWord = make.section(QLatin1Char(' '), 0, 0);
        if (!make.isEmpty() && !model.startsWith(firstWord, Qt::CaseInsensitive))
            full = make + QLatin1Char(' ') + model;
        out.insert(QStringLiteral("model"), full);
    }

    QString taken, offset, lensMake, lens;
    if (exifIfd) {
        walkIfd(t, exifIfd, [&](const Entry &e) {
            switch (e.tag) {
            case 0x829A: out.insert(QStringLiteral("exposure"), exposureText(asNumber(t, e))); break;
            case 0x829D: { const double f = asNumber(t, e); if (f > 0) out.insert(QStringLiteral("aperture"), QStringLiteral("f/") + trimNumber(f, 1)); break; }
            case 0x8827: { const double iso = asNumber(t, e); if (iso > 0) out.insert(QStringLiteral("iso"), QStringLiteral("ISO %1").arg(qRound(iso))); break; }
            case 0x9003: taken = asString(t, e); break;
            case 0x9011: offset = asString(t, e); break;
            case 0x9204: {
                const double ev = asNumber(t, e);
                out.insert(QStringLiteral("bias"), std::abs(ev) < 0.05 ? QStringLiteral("0 EV")
                           : (ev > 0 ? QStringLiteral("+") : QString()) + trimNumber(ev, 1) + QStringLiteral(" EV"));
                break;
            }
            case 0x9209: {
                const int f = int(asNumber(t, e));
                out.insert(QStringLiteral("flash"), (f & 1) ? QObject::tr("Fired") : QObject::tr("Didn't fire"));
                break;
            }
            case 0x920A: { const double mm = asNumber(t, e); if (mm > 0) out.insert(QStringLiteral("focal"), trimNumber(mm, 1) + QStringLiteral(" mm")); break; }
            case 0xA405: { const double mm = asNumber(t, e); if (mm > 0) out.insert(QStringLiteral("focal35"), trimNumber(mm, 0) + QStringLiteral(" mm")); break; }
            case 0xA403: out.insert(QStringLiteral("whiteBalance"), asNumber(t, e) == 0 ? QObject::tr("Auto") : QObject::tr("Manual")); break;
            case 0xA001: {
                const int cs = int(asNumber(t, e));
                out.insert(QStringLiteral("colorSpace"), cs == 1 ? QStringLiteral("sRGB") : cs == 2 ? QStringLiteral("Adobe RGB")
                                                      : QObject::tr("Uncalibrated"));
                break;
            }
            case 0xA433: lensMake = asString(t, e); break;
            case 0xA434: lens = asString(t, e); break;
            default: break;
            }
        });
    }
    if (!lens.isEmpty()) {
        if (!lensMake.isEmpty() && !lens.startsWith(lensMake, Qt::CaseInsensitive) && !lens.contains(lensMake, Qt::CaseInsensitive))
            lens = lensMake + QLatin1Char(' ') + lens;
        out.insert(QStringLiteral("lens"), lens);
    }
    if (!taken.isEmpty()) {
        // "2024:06:01 18:22:10" -> ISO
        QDateTime dt = QDateTime::fromString(taken, QStringLiteral("yyyy:MM:dd HH:mm:ss"));
        if (dt.isValid()) {
            out.insert(QStringLiteral("taken"), dt.toString(Qt::ISODate));
            if (!offset.isEmpty())
                out.insert(QStringLiteral("takenOffset"), offset);
        }
    }

    if (gpsIfd) {
        QString latRef, lonRef;
        double lat = qQNaN(), lon = qQNaN(), alt = qQNaN();
        bool altBelow = false;
        auto dms = [&](const Entry &e) {
            if (e.count < 3) return qQNaN();
            return asNumber(t, e, 0) + asNumber(t, e, 1) / 60.0 + asNumber(t, e, 2) / 3600.0;
        };
        walkIfd(t, gpsIfd, [&](const Entry &e) {
            switch (e.tag) {
            case 1: latRef = asString(t, e); break;
            case 2: lat = dms(e); break;
            case 3: lonRef = asString(t, e); break;
            case 4: lon = dms(e); break;
            case 5: altBelow = asNumber(t, e) == 1; break;
            case 6: alt = asNumber(t, e); break;
            default: break;
            }
        });
        if (!qIsNaN(lat) && !qIsNaN(lon) && !(lat == 0 && lon == 0)) {
            out.insert(QStringLiteral("latitude"), latRef == QLatin1String("S") ? -lat : lat);
            out.insert(QStringLiteral("longitude"), lonRef == QLatin1String("W") ? -lon : lon);
            if (!qIsNaN(alt))
                out.insert(QStringLiteral("altitude"), QStringLiteral("%1 m").arg(qRound(altBelow ? -alt : alt)));
        }
    }
}

// Finds "Exif\0\0" followed by a TIFF header anywhere in `d` (HEIF, AVIF, JXL…).
QByteArray scanForExif(const QByteArray &d)
{
    qsizetype from = 0;
    const QByteArray marker("Exif\0\0", 6);
    while ((from = d.indexOf(marker, from)) >= 0) {
        const QByteArray head = d.mid(from + 6, 4);
        if (head == QByteArray("II*\0", 4) || head == QByteArray("MM\0*", 4))
            return d.mid(from + 6);
        from += 6;
    }
    return {};
}

QByteArray pngExif(const QByteArray &d)
{
    qsizetype p = 8;
    while (p + 12 <= d.size()) {
        const quint32 len = qFromBigEndian<quint32>(reinterpret_cast<const uchar *>(d.constData() + p));
        const QByteArray type = d.mid(p + 4, 4);
        if (type == "eXIf")
            return d.mid(p + 8, len);
        if (type == "IDAT" || type == "IEND")
            break;
        p += 12 + qsizetype(len);
    }
    return {};
}

QByteArray webpExif(const QByteArray &d)
{
    qsizetype p = 12;
    while (p + 8 <= d.size()) {
        const quint32 len = qFromLittleEndian<quint32>(reinterpret_cast<const uchar *>(d.constData() + p + 4));
        if (d.mid(p, 4) == "EXIF") {
            QByteArray b = d.mid(p + 8, len);
            if (b.startsWith(QByteArray("Exif\0\0", 6)))
                b.remove(0, 6);
            return b;
        }
        p += 8 + qsizetype(len) + (len & 1);
    }
    return {};
}

} // namespace

namespace Exif {

QByteArray jpegExifBlock(const QByteArray &d)
{
    if (!d.startsWith("\xFF\xD8"))
        return {};
    qsizetype p = 2;
    while (p + 4 <= d.size()) {
        if (uchar(d.at(p)) != 0xFF)
            break;
        const uchar marker = uchar(d.at(p + 1));
        if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD7)) { p += 2; continue; }
        if (marker == 0xDA || marker == 0xD9)
            break; // image data starts: no more metadata
        const int len = (uchar(d.at(p + 2)) << 8) | uchar(d.at(p + 3));
        if (marker == 0xE1 && d.mid(p + 4, 6) == QByteArray("Exif\0\0", 6))
            return d.mid(p + 10, len - 8);
        p += 2 + len;
    }
    return {};
}

QByteArray tiffBlock(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QByteArray d = f.read(f.size() <= 24 * 1024 * 1024 ? f.size() : 8 * 1024 * 1024);
    QByteArray tiff;
    if (d.startsWith("\xFF\xD8"))
        tiff = jpegExifBlock(d);
    else if (d.startsWith("II*\0") || d.startsWith(QByteArray("MM\0*", 4)))
        return {}; // a TIFF/RAW file is the EXIF: too big and too specific to carry over
    else if (d.startsWith("\x89PNG"))
        tiff = pngExif(d);
    else if (d.startsWith("RIFF") && d.mid(8, 4) == "WEBP")
        tiff = webpExif(d);
    if (tiff.isEmpty())
        tiff = scanForExif(d);
    // Keep it only if it fits a JPEG segment.
    return tiff.size() > 60000 ? QByteArray() : tiff;
}

QByteArray withoutLocation(QByteArray d)
{
    if (d.size() < 8)
        return d;
    Tiff t{d};
    if (d.startsWith("II*\0")) t.le = true;
    else if (d.startsWith(QByteArray("MM\0*", 4))) t.le = false;
    else return d;
    const quint32 ifd0 = t.u32(4);
    if (!t.ok(ifd0, 2))
        return d;
    const int n = t.u16(ifd0);
    int gpsIndex = -1;
    quint32 gps = 0;
    for (int i = 0; i < n; ++i) {
        if (t.u16(ifd0 + 2 + i * 12) == 0x8825) {
            gpsIndex = i;
            gps = t.u32(ifd0 + 2 + i * 12 + 8);
        }
    }
    if (gpsIndex < 0)
        return d;
    // Zero the GPS IFD and everything it points to.
    if (gps) {
        QList<QPair<qint64, qint64>> spans;
        walkIfd(t, gps, [&](const Entry &e) {
            const qint64 bytes = qint64(typeSize(e.type)) * e.count;
            if (bytes > 4) spans.append({ e.valueOff, bytes });
        });
        const int gn = t.u16(gps);
        spans.append({ gps, 2 + qint64(gn) * 12 + 4 });
        for (const auto &sp : spans)
            if (t.ok(sp.first, sp.second))
                memset(d.data() + sp.first, 0, size_t(sp.second));
    }
    // Take the entry out of IFD0: shift the later entries and the next-IFD pointer up.
    const qint64 entries = ifd0 + 2;
    const qint64 tailFrom = entries + qint64(gpsIndex + 1) * 12;
    const qint64 tailLen = qint64(n - gpsIndex - 1) * 12 + 4;
    if (!t.ok(tailFrom, tailLen))
        return d;
    memmove(d.data() + entries + qint64(gpsIndex) * 12, d.constData() + tailFrom, size_t(tailLen));
    memset(d.data() + entries + qint64(n - 1) * 12 + 4, 0, 12);
    const quint16 count = quint16(n - 1);
    auto *p = reinterpret_cast<uchar *>(d.data() + ifd0);
    if (t.le) qToLittleEndian(count, p); else qToBigEndian(count, p);
    return d;
}

// Orientation as (clockwise rotation, mirrored): the shown image is Rot(r) after an
// optional horizontal mirror of the stored one.
static const int orientR[9] = { 0, 0, 0, 180, 180, 270, 90, 90, 270 };
static const bool orientM[9] = { false, false, true, false, true, true, false, true, false };

int composeOrientation(int current, int rotation, bool flipH, bool flipV)
{
    if (current < 1 || current > 8) current = 1;
    int r = orientR[current];
    bool m = orientM[current];
    // A horizontal mirror after Rot(r): MirrorH * Rot(r) = Rot(-r) * MirrorH.
    auto mirrorH = [&] { r = (360 - r) % 360; m = !m; };
    if (flipH) mirrorH();
    if (flipV) { mirrorH(); r = (r + 180) % 360; } // MirrorV = Rot(180) * MirrorH
    r = ((r + rotation) % 360 + 360) % 360;
    for (int o = 1; o <= 8; ++o)
        if (orientR[o] == r && orientM[o] == m)
            return o;
    return 1;
}

namespace {
// Position and length of the JPEG's EXIF APP1 segment (marker included), or -1.
qsizetype findExifSegment(const QByteArray &d, int *segLen)
{
    qsizetype p = 2;
    while (p + 4 <= d.size() && uchar(d.at(p)) == 0xFF) {
        const uchar marker = uchar(d.at(p + 1));
        if (marker == 0xDA || marker == 0xD9)
            break;
        const int len = (uchar(d.at(p + 2)) << 8) | uchar(d.at(p + 3));
        if (marker == 0xE1 && d.mid(p + 4, 6) == QByteArray("Exif\0\0", 6)) {
            *segLen = 2 + len;
            return p;
        }
        p += 2 + len;
    }
    return -1;
}
} // namespace

int jpegOrientation(const QByteArray &jpeg)
{
    int len = 0;
    const qsizetype seg = findExifSegment(jpeg, &len);
    if (seg < 0)
        return 1;
    QVariantMap m;
    parseTiff(jpeg.mid(seg + 10, len - 10), m);
    const int o = m.value(QStringLiteral("orientation"), 1).toInt();
    return o >= 1 && o <= 8 ? o : 1;
}

bool setJpegOrientation(QByteArray &d, int orientation)
{
    if (!d.startsWith("\xFF\xD8") || orientation < 1 || orientation > 8)
        return false;
    int segLen = 0;
    const qsizetype seg = findExifSegment(d, &segLen);
    QByteArray tiff;
    if (seg >= 0) {
        tiff = d.mid(seg + 10, segLen - 10);
        Tiff t{tiff};
        t.le = tiff.startsWith("II");
        const quint32 ifd0 = t.u32(4);
        bool done = false;
        walkIfd(t, ifd0, [&](const Entry &e) {
            if (e.tag == 0x0112 && e.type == 3 && !done) {
                auto *p = reinterpret_cast<uchar *>(tiff.data() + e.valueOff);
                if (t.le) qToLittleEndian(quint16(orientation), p); else qToBigEndian(quint16(orientation), p);
                done = true;
            }
        });
        if (!done) {
            // No orientation tag: write a new IFD0 at the end with the tag added (in tag
            // order). Values stored elsewhere keep their offsets, so nothing else moves.
            if (!t.ok(ifd0, 2))
                return false;
            const int n = t.u16(ifd0);
            if (!t.ok(ifd0 + 2, qint64(n) * 12 + 4))
                return false;
            QList<QByteArray> entries;
            for (int i = 0; i < n; ++i)
                entries << tiff.mid(ifd0 + 2 + i * 12, 12);
            QByteArray mine(12, '\0');
            auto *mp = reinterpret_cast<uchar *>(mine.data());
            auto put16 = [&](uchar *p, quint16 v) { if (t.le) qToLittleEndian(v, p); else qToBigEndian(v, p); };
            auto put32 = [&](uchar *p, quint32 v) { if (t.le) qToLittleEndian(v, p); else qToBigEndian(v, p); };
            put16(mp, 0x0112); put16(mp + 2, 3); put32(mp + 4, 1); put16(mp + 8, quint16(orientation));
            int at = 0;
            while (at < entries.size()) {
                const auto *ep = reinterpret_cast<const uchar *>(entries.at(at).constData());
                const quint16 tag = t.le ? qFromLittleEndian<quint16>(ep) : qFromBigEndian<quint16>(ep);
                if (tag > 0x0112) break;
                ++at;
            }
            entries.insert(at, mine);
            const quint32 next = t.u32(ifd0 + 2 + n * 12);
            if (tiff.size() % 2) tiff.append('\0');
            const quint32 newIfd = quint32(tiff.size());
            QByteArray ifd(2 + entries.size() * 12 + 4, '\0');
            auto *ip = reinterpret_cast<uchar *>(ifd.data());
            put16(ip, quint16(entries.size()));
            for (int i = 0; i < entries.size(); ++i)
                memcpy(ifd.data() + 2 + i * 12, entries.at(i).constData(), 12);
            put32(ip + 2 + entries.size() * 12, next);
            tiff.append(ifd);
            put32(reinterpret_cast<uchar *>(tiff.data() + 4), newIfd);
        }
    } else {
        // No EXIF at all: a minimal block with the orientation and the tags the EXIF spec
        // requires in IFD0 for JPEGs (72 dpi resolution, centred chroma positioning).
        auto le16 = [](QByteArray &b, quint16 v) { b.append(char(v & 0xFF)).append(char(v >> 8)); };
        auto le32 = [](QByteArray &b, quint32 v) { for (int i = 0; i < 4; ++i) b.append(char((v >> (8 * i)) & 0xFF)); };
        const int count = 5;
        const quint32 ifdEnd = 8 + 2 + count * 12 + 4;   // where the two rationals go
        tiff = QByteArray("II*\0", 4);
        le32(tiff, 8);
        le16(tiff, count);
        auto shortTag = [&](quint16 tag, quint16 v) { le16(tiff, tag); le16(tiff, 3); le32(tiff, 1); le16(tiff, v); le16(tiff, 0); };
        auto rationalTag = [&](quint16 tag, quint32 off) { le16(tiff, tag); le16(tiff, 5); le32(tiff, 1); le32(tiff, off); };
        shortTag(0x0112, quint16(orientation));
        rationalTag(0x011A, ifdEnd);
        rationalTag(0x011B, ifdEnd + 8);
        shortTag(0x0128, 2);   // inches
        shortTag(0x0213, 1);   // centred
        le32(tiff, 0);         // no next IFD
        le32(tiff, 72); le32(tiff, 1);
        le32(tiff, 72); le32(tiff, 1);
    }
    const QByteArray body = QByteArray("Exif\0\0", 6) + tiff;
    if (body.size() + 2 > 0xFFFF)
        return false;
    QByteArray segment("\xFF\xE1", 2);
    segment.append(char((body.size() + 2) >> 8)).append(char((body.size() + 2) & 0xFF)).append(body);
    if (seg >= 0) {
        d.replace(seg, segLen, segment);
    } else {
        // After SOI, and after a JFIF APP0 if there is one.
        qsizetype at = 2;
        if (d.size() > 6 && uchar(d.at(2)) == 0xFF && uchar(d.at(3)) == 0xE0)
            at = 4 + ((uchar(d.at(4)) << 8) | uchar(d.at(5)));
        d.insert(at, segment);
    }
    return true;
}

QVariantMap read(const QString &path)
{
    QVariantMap out;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return out;
    // Metadata sits near the start; RAW files can put EXIF IFDs a little further in.
    const QByteArray d = f.read(f.size() <= 24 * 1024 * 1024 ? f.size() : 8 * 1024 * 1024);

    QByteArray tiff;
    if (d.startsWith("\xFF\xD8"))
        tiff = jpegExifBlock(d);
    else if (d.startsWith("II*\0") || d.startsWith(QByteArray("MM\0*", 4)))
        tiff = d;
    else if (d.startsWith("\x89PNG"))
        tiff = pngExif(d);
    else if (d.startsWith("RIFF") && d.mid(8, 4) == "WEBP")
        tiff = webpExif(d);
    if (tiff.isEmpty())
        tiff = scanForExif(d);
    parseTiff(tiff, out);
    return out;
}

QByteArray normalizedForSave(QByteArray d, QSize size)
{
    if (d.size() < 8)
        return d;
    Tiff t{d};
    if (d.startsWith("II*\0")) t.le = true;
    else if (d.startsWith(QByteArray("MM\0*", 4))) t.le = false;
    else return d;

    auto put16 = [&](qint64 off, quint16 v) {
        if (!t.ok(off, 2)) return;
        auto *p = reinterpret_cast<uchar *>(d.data() + off);
        if (t.le) qToLittleEndian(v, p); else qToBigEndian(v, p);
    };
    auto put32 = [&](qint64 off, quint32 v) {
        if (!t.ok(off, 4)) return;
        auto *p = reinterpret_cast<uchar *>(d.data() + off);
        if (t.le) qToLittleEndian(v, p); else qToBigEndian(v, p);
    };

    const quint32 ifd0 = t.u32(4);
    quint32 exifIfd = 0;
    const quint32 next = walkIfd(t, ifd0, [&](const Entry &e) {
        if (e.tag == 0x0112 && e.type == 3)
            put16(e.valueOff, 1);
        if (e.tag == 0x8769)
            exifIfd = quint32(asNumber(t, e));
    });
    Q_UNUSED(next)
    // Drop IFD1 (the embedded thumbnail no longer matches): next-IFD pointer of IFD0 -> 0.
    if (t.ok(ifd0, 2))
        put32(ifd0 + 2 + qint64(t.u16(ifd0)) * 12, 0);
    if (exifIfd && size.isValid()) {
        walkIfd(t, exifIfd, [&](const Entry &e) {
            if (e.tag != 0xA002 && e.tag != 0xA003)
                return;
            const quint32 v = quint32(e.tag == 0xA002 ? size.width() : size.height());
            if (e.type == 3 && v <= 0xFFFF) put16(e.valueOff, quint16(v));
            else if (e.type == 4) put32(e.valueOff, v);
        });
    }
    return d;
}

} // namespace Exif

#include "exif.h"

#include <QDateTime>
#include <QFile>
#include <QLocale>
#include <QObject>
#include <QtEndian>

#include <cmath>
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

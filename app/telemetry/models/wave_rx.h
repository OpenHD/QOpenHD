#pragma once
#include <QtCore/QVariantMap>
#include <QtCore/QtEndian>
#include <cstring>

namespace WaveRx {
inline QVariantMap diagnostics(const quint8* b, int size) {
    const bool extended = size == 56 && !std::memcmp(b, "WVD2", 4);
    if ((!extended && (size != 44 || std::memcmp(b, "WVD1", 4))) || !b[4] || b[6] > 1 || b[7] ||
        !(b[8] | b[9]) || b[9] > 15) return {};
    auto u32 = [b](int at) { return qFromLittleEndian<quint32>(b + at); };
    QVariantMap result{{"channel", b[4]}, {"power", b[5]}, {"passive", bool(b[6])},
            {"profiles", qFromLittleEndian<quint16>(b + 8)},
            {"receivers", qFromLittleEndian<quint16>(b + 10)},
            {"submitted", u32(12)}, {"busy", u32(16)}, {"expired", u32(20)},
            {"driver", u32(24)}, {"other", u32(28)}, {"rxDrops", u32(32)},
            {"usbFailed", u32(36)}, {"inflight", u32(40)}};
    if (extended) {
        result.insert("appRejected", u32(44));
        result.insert("videoExpired", u32(48));
        result.insert("videoCongested", u32(52));
    }
    return result;
}

inline QVariantMap decode(const quint8* b, int size) {
    if (size != 56 || std::memcmp(b, "WVR1", 4) != 0) return {};
    auto u32 = [b](int at) { return qFromLittleEndian<quint32>(b + at); };
    const auto expected = u32(4), missing = u32(8);
    if (missing > expected || b[48] > 12 || b[50] > 1) return {};
    const bool video = b[49] < 10;
    QVariantMap result{{"passive", bool(b[50])}, {"session", u32(52)}, {"recovered", u32(12)},
                       {"video", video}, {"expected", expected}, {"missing", missing}};
    if (video && expected) result["loss"] = 100.0 * missing / expected;
    if (video && b[48]) {
        result["mcs"] = (b[48] - 1) % 6;
        result["width"] = b[48] > 6 ? 40 : 20;
    }
    int bestRssi = -128;
    QVariantList cards;
    for (int i = 0; i < 2; ++i) {
        const int at = 16 + 16 * i;
        const int power = b[at + 13];
        const int snr = qint8(b[at + 14]);
        const bool fresh = b[at + 15] < 10;
        QVariantMap card{{"index", i}, {"fresh", fresh}, {"seen", u32(at)},
                         {"video", u32(at + 4)}, {"parity", u32(at + 8)}};
        if (fresh && power > 0 && power <= 110) {
            card["rssi"] = power - 110;
            bestRssi = qMax(bestRssi, power - 110);
            if (snr != 0) card["snr"] = snr / 2.0;
        }
        cards.append(card);
    }
    result["rssi"] = bestRssi;
    result["cards"] = cards;
    return result;
}
struct Transmitter {
    int mcs, width, parity;
    bool smart;
    quint32 rejected;
};
inline bool decodeTx(const quint8* b, int size, Transmitter& tx) {
    if (size != 12 || std::memcmp(b, "WVT1", 4) || b[4] < 1 ||
        b[4] > 12 || b[5] > 2 || b[6] > 1) return false;
    tx = {(b[4]-1) % 6, b[4] > 6 ? 40 : 20, b[5], bool(b[6]),
          qFromLittleEndian<quint32>(b+8)};
    return true;
}
}  // namespace WaveRx

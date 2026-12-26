.pragma library

// A margin indicator, not a calibrated probability. The 20 MHz references
// match AOHDSystem's RSSI warnings. Other widths shift by 3 dB per octave.
var reference = [-82, -79, -77, -74, -70, -66, -65, -64, -59, -57]
function clamp(x, low, high) { return Math.max(low, Math.min(high, x)) }
function weight(x, fallback) { return isFinite(x) ? clamp(x, 0, 1) : fallback }
function marginScore(db) { return clamp(20 + 4 * db, 0, 100) }

function estimate(mcs, width, rssi, snr, loss, fec, blockLoss, wl, ws, wr, offset) {
    var base = mcs >= 0 && mcs < reference.length ? reference[mcs] : -77
    var adjustment = width === 40 ? 3 : width === 10 ? -3 : width === 5 ? -6 : 0
    var sum = 0, weights = 0
    // Approximate required SNR from the same rate steps as sensitivity.
    if (snr > -127 && snr <= 80 && ws > 0) {
        sum += ws * marginScore(snr - (5 + base + 82))
        weights += ws
    }
    if (rssi > -127 && rssi < 0 && wr > 0) {
        sum += wr * marginScore(rssi - base - adjustment)
        weights += wr
    }
    var radio = weights ? sum / weights : -1
    var score = radio
    if (loss >= 0 && loss <= 100 && wl > 0) {
        // FEC is overhead relative to data, loss is a fraction of all packets.
        var parity = fec >= 0 && fec <= 400 ? fec : 20
        var capacity = clamp(100 * parity / (100 + parity), 3, 35)
        var used = loss / capacity
        var delivery = 100 / (1 + 1.5 * used + 2.5 * used * used)
        // Neither zero loss nor a strong signal should hide the weaker measure.
        score = radio < 0 ? delivery : Math.min(radio + 12, delivery + 12,
                (sum + wl * delivery) / (weights + wl))
        if (blockLoss > 0) score = Math.min(score, 65 / (1 + blockLoss / 3))
    }
    if (score < 0) return -1
    if (loss >= 100 && wl > 0) return 0
    return clamp(score + (isFinite(offset) ? offset : 0), 0, 100)
}

function blockPercent(previous, total, lost) {
    if (!previous || previous.total < 0 || previous.lost < 0 ||
            total <= previous.total || lost < previous.lost) return -1
    return clamp(100 * (lost - previous.lost) / (total - previous.total), 0, 100)
}

// Ascent downlink headroom, following fpvOS system/gnd/link_range.hpp.
// OpenHD reports decoded MCS labels. Never assume additional TX power.
// A high MCS cannot make missing video or sustained RTP loss look healthy.
function artLink(live, mcs, width, loss) {
    if (!live || mcs < 0 || mcs > 10 || [5,10,20,40].indexOf(width) < 0)
        return -1
    var down = mcs >= 10 ? 16.1 : mcs >= 8 ? 14.2 : mcs >= 6 ? 11.2 :
               mcs >= 5 ? 8.3 : mcs >= 3 ? 5.2 : 2.6
    var widthDb = width === 40 ? 9 : width === 20 ? 6 : width === 10 ? 3 : 0
    var score = Math.round(100 * (down + 0.9 + widthDb) / 24.1)
    return Math.min(score, loss >= 5 ? 25 : loss >= 1 ? 55 : 100)
}

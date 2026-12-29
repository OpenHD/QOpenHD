.pragma library

function best(rows, field) {
    var value = -128
    for (var i = 0; i < rows.length; i++) {
        if (rows[i].fresh && rows[i][field] !== undefined)
            value = Math.max(value, rows[i][field])
    }
    return value
}

function describe(card) {
    if (!card || !card.fresh) return ""
    return "RX " + (card.index + 1) + "   " +
            (card.rssi === undefined ? "—" : card.rssi + " dBm") + "   " +
            (card.snr === undefined ? "—" : card.snr + " dB SNR")
}

function loss(sample) {
    return sample.loss === undefined ? "—" : sample.loss.toFixed(2) + "%"
}

#include "../../app/telemetry/models/radio_status.h"
#include "../../app/telemetry/models/wave_rx.h"
#include <cassert>
int main() {
    quint8 diagnostic[44] = {'W', 'V', 'D', '1', 149, 10, 0, 0, 255, 15, 3};
    diagnostic[33] = 1;
    diagnostic[36] = 4;
    auto d = WaveRx::diagnostics(diagnostic, 44);
    assert(d["channel"].toInt() == 149 && d["receivers"].toInt() == 3);
    assert(d["rxDrops"].toUInt() == 256 && d["usbFailed"].toUInt() == 4);
    assert(WaveRx::diagnostics(diagnostic, 43).isEmpty());
    diagnostic[9] = 16;
    assert(WaveRx::diagnostics(diagnostic, 44).isEmpty());
    quint8 extended[56] = {'W', 'V', 'D', '2', 149, 10, 0, 0, 63};
    extended[49] = 1;
    extended[52] = 9;
    auto counters = WaveRx::diagnostics(extended, 56);
    assert(counters["videoExpired"].toUInt() == 256 && counters["videoCongested"].toUInt() == 9);
    assert(WaveRx::diagnostics(extended, 44).isEmpty());
    // Captured DATA96 payload from two simulated adapters and one recovered fragment.
    auto data = QByteArray::fromHex("5756523101000000000000000100000001000000010000000000000003463c0002000000010000000100000003463c00030000005938950e");
    auto p = reinterpret_cast<quint8*>(data.data());
    auto decode = [&] { return WaveRx::decode(p, data.size()); };
    auto sample = decode();
    assert(sample["recovered"].toInt() == 1 && sample["mcs"].toInt() == 2);
    assert(sample["width"].toInt() == 20 && sample.contains("loss"));
    auto cards = sample["cards"].toList();
    assert(cards.size() == 2 && cards[0].toMap()["rssi"].toInt() == -40);
    assert(cards[1].toMap()["snr"].toDouble() == 30 && cards[1].toMap()["parity"].toInt() == 1);
    p[45]=70;
    p[29]=51;
    assert(decode()["rssi"].toInt() == -40);
    p[47]=10;
    assert(decode()["rssi"].toInt() == -59);
    p[31]=10;
    assert(decode()["rssi"].toInt() == -128);
    p[31]=p[47]=0;
    WaveRx::Transmitter tx{};
    quint8 report[12] = {'W','V','T','1',12,2,1,0,1,2};
    assert(WaveRx::decodeTx(report, sizeof report, tx));
    assert(tx.width == 40 && tx.mcs == 5 && tx.smart && tx.parity == 2 && tx.rejected == 513);
    report[4]=13;
    assert(!WaveRx::decodeTx(report, sizeof report, tx));
    report[4]=1;
    assert(!WaveRx::decodeTx(report, 11, tx));
    p[50]=1;
    assert(decode()["passive"].toBool());
    p[50]=2;
    assert(decode().isEmpty());
    p[50]=0;
    p[4]=100; p[8]=1; p[30]=249;
    assert(decode()["loss"].toDouble() == 1);
    assert(decode()["cards"].toList()[0].toMap()["snr"].toDouble() == -3.5);
    p[31]=11; p[49]=10;
    assert(!decode().contains("loss") && !decode().contains("mcs"));
    assert(!decode()["cards"].toList()[0].toMap().contains("rssi"));
    assert(decode()["cards"].toList()[1].toMap().contains("rssi"));
    p[49]=0; p[4]=0; p[8]=0;
    assert(!decode().contains("loss"));
    p[8]=2;
    assert(decode().isEmpty());
    p[8]=0; p[48]=13;
    assert(decode().isEmpty());
    p[48]=1; p[0]=0;
    assert(decode().isEmpty() && WaveRx::decode(p, 55).isEmpty());

    // Ascent report_stats(500, 10, 5, 34509, 14, 24156) from the Air endpoint.
    const auto ascent = QByteArray::fromHex("4f484c311018280a0000cd8640b0700100000000e407000000000000ff00000000000000818080ff0e00000000000000f203000040090000000000001400000001ff00000000000001005c5e00366e0100a77001d00700000000000000000000");
    RadioStatus::Status radio;
    auto b = reinterpret_cast<const quint8*>(ascent.constData());
    assert(!WaveRx::decode(b, ascent.size()).size());
    assert(!RadioStatus::decode(b, 95, true, radio));
    assert(RadioStatus::decode(b, ascent.size(), true, radio));
    assert(radio.hasCard && radio.hasVideo && radio.card.card_type == 16);
    assert(radio.link.curr_tx_mcs_index == 10 && radio.link.curr_tx_channel_w_mhz == 40);
    assert(radio.link.curr_rate_kbits == 34509 && radio.card.tx_power_current == 14);
    assert(radio.tx.curr_measured_encoder_bitrate == 24000000 && radio.tx.curr_injected_pps == 2000);
    assert(radio.card.rx_rssi == -127 && radio.link.curr_rx_packet_loss_perc == -1);
}

#pragma once
#include <QtCore/QtEndian>
#include <cstdint>
#include <cstring>

// Local view data for independent transports, including Ascent. Never cast wire bytes.
namespace RadioStatus {
struct Link {
    int32_t curr_tx_bps{};
    int32_t curr_rx_bps{};
    uint32_t count_tx_inj_error_hint{};
    uint32_t count_tx_dropped_packets{};
    int32_t dummy2{};
    int16_t curr_tx_pps{};
    int16_t curr_rx_pps{};
    int16_t curr_rx_big_gaps_counter{};
    uint16_t curr_tx_channel_mhz{};
    uint16_t curr_rate_kbits{};
    int16_t dummy1{};
    int8_t curr_rx_packet_loss_perc{};
    uint8_t curr_tx_channel_w_mhz{};
    uint8_t curr_tx_mcs_index{};
    uint8_t curr_n_rate_adjustments{};
    uint8_t bitfield{};
    uint8_t pollution_perc{};
    int8_t rx_snr_antenna1{};
    int8_t rx_snr_antenna2{};
    int8_t card_temperature{};
    int8_t dummy0{};
};
struct Card {
    uint32_t count_p_received{};
    uint32_t count_p_injected{};
    int32_t dummy2{};
    int16_t tx_power_current{};
    int16_t tx_power_armed{};
    int16_t tx_power_disarmed{};
    int16_t dummy1{};
    uint8_t card_index{};
    uint8_t card_type{};
    uint8_t tx_active{};
    int8_t rx_rssi{};
    int8_t rx_rssi_1{};
    int8_t rx_rssi_2{};
    int8_t rx_noise_adapter{};
    int8_t rx_noise_antenna1{};
    int8_t rx_noise_antenna2{};
    int8_t rx_signal_quality_adapter{};
    int8_t rx_signal_quality_antenna1{};
    int8_t rx_signal_quality_antenna2{};
    int8_t curr_rx_packet_loss_perc{};
    uint8_t curr_status{};
    int8_t rx_snr_antenna1{};
    int8_t rx_snr_antenna2{};
    int8_t card_temperature{};
    int8_t dummy0{};
};
struct Telemetry {
    int32_t curr_tx_bps{};
    int32_t curr_rx_bps{};
    int32_t dummy2{};
    int16_t curr_tx_pps{};
    int16_t curr_rx_pps{};
    int16_t curr_rx_packet_loss_perc{};
    int16_t dummy1{};
    int8_t dummy0{};
};
struct AirVideo {
    int32_t curr_measured_encoder_bitrate{};
    int32_t curr_injected_bitrate{};
    int32_t curr_injected_pps{};
    int32_t curr_dropped_frames{};
    int32_t dummy2{};
    int16_t curr_recommended_bitrate{};
    int16_t curr_fec_percentage{};
    int16_t dummy1{};
    uint8_t link_index{};
    int8_t dummy0{};
};
struct GroundVideo {
    int32_t curr_incoming_bitrate{};
    uint32_t count_blocks_total{};
    uint32_t count_blocks_lost{};
    uint32_t count_blocks_recovered{};
    uint32_t count_fragments_recovered{};
    int32_t dummy2{};
    int16_t dummy1{};
    uint8_t link_index{};
    int8_t dummy0{};
};

struct Status {
    Link link;
    Card card;
    Telemetry telemetry;
    AirVideo tx;
    GroundVideo rx;
    bool hasCard{}, hasVideo{};
};
inline bool decode(const quint8* b, int size, bool air, Status& out) {
    if (size != 96 || std::memcmp(b, "OHL1", 4) || b[73] > 1) return false;
    auto u16 = [b](int at) { return qFromLittleEndian<quint16>(b+at); };
    auto u32 = [b](int at) { return qFromLittleEndian<quint32>(b+at); };
    out = {};
    auto& l = out.link;
    l.bitfield = b[5];
    l.curr_tx_channel_w_mhz = b[6];
    l.curr_tx_mcs_index = b[7];
    l.curr_tx_channel_mhz = u16(8);
    l.curr_rate_kbits = u16(10);
    l.curr_tx_bps = u32(12);
    l.curr_rx_bps = u32(16);
    l.curr_tx_pps = u16(20);
    l.curr_rx_pps = u16(22);
    l.count_tx_inj_error_hint = u32(24);
    l.curr_rx_packet_loss_perc = b[28];
    l.dummy0 = b[29];
    l.dummy1 = u16(30);
    l.dummy2 = u32(32);
    l.count_tx_dropped_packets = u32(68);
    auto& c = out.card;
    c.card_type = b[4];
    c.tx_active = air;
    c.card_temperature = -1;
    c.rx_rssi = c.rx_rssi_1 = c.rx_rssi_2 = b[36];
    c.rx_snr_antenna1 = c.rx_snr_antenna2 = b[37];
    c.rx_noise_adapter = c.rx_noise_antenna1 = c.rx_noise_antenna2 = b[38];
    c.rx_signal_quality_adapter = c.rx_signal_quality_antenna1 = c.rx_signal_quality_antenna2 = b[39];
    c.tx_power_current = u16(40);
    c.curr_status = b[42];
    c.dummy2 = b[43];
    c.count_p_received = u32(44);
    c.count_p_injected = u32(48);
    c.curr_rx_packet_loss_perc = b[65];
    auto& t = out.telemetry;
    t.curr_tx_bps = u32(52);
    t.curr_rx_bps = u32(56);
    t.curr_tx_pps = u16(60);
    t.curr_rx_pps = u16(62);
    t.curr_rx_packet_loss_perc = -1;
    out.hasCard = b[64];
    out.hasVideo = b[72];
    out.tx.link_index = out.rx.link_index = b[73];
    out.tx.curr_recommended_bitrate = u16(74);
    out.tx.curr_measured_encoder_bitrate = u32(76);
    out.tx.dummy2 = out.tx.curr_injected_bitrate = u32(80);
    out.tx.curr_injected_pps = u32(84);
    out.tx.curr_dropped_frames = u32(88);
    out.rx.curr_incoming_bitrate = u32(92);
    return true;
}
struct Scan {
    int progress, channel_mhz, channel_width_mhz;
    bool success;
};
struct Survey {
    uint16_t channels_mhz[30]{}, foreign_packets[30]{}, metrics[30]{};
    uint16_t source{};
    int32_t batch{};
    uint32_t page{};
    int progress_perc{};
};
} // namespace RadioStatus

#ifndef WIFICARD_H
#define WIFICARD_H

#include "../models/radio_status.h"
#include <memory>
#include <QVariantMap>
#include <qobject.h>
#include <qtimer.h>
#include "util/lqutils_include.h"
#include "../tutil/mavlink_include.h"

// Statistics for a single receiver adapter.
// Air and Ground can each report up to four cards.
class WiFiCard : public QObject
{
    Q_OBJECT
    L_RO_PROP(bool,alive,set_alive,false)
    L_RO_PROP(qint64,n_received_packets,set_n_received_packets,0)
    L_RO_PROP(int,curr_rx_rssi_dbm,set_curr_rx_rssi_dbm,-128)
    L_RO_PROP(int,packet_loss_perc,set_packet_loss_perc,-1)
    L_RO_PROP(bool,is_active_tx,set_is_active_tx,false)
    L_RO_PROP(int,tx_power,set_tx_power,-1)
    L_RO_PROP(QString,tx_power_unit,set_tx_power_unit,"N/A");
    L_RO_PROP(QString,tx_power_current_str,set_tx_power_current_str,"N/A");
    L_RO_PROP(int,tx_power_armed,set_tx_power_armed,-1)
    // Shows disabled if no special armed tx power is set
    L_RO_PROP(QString,tx_power_armed_str,set_tx_power_armed_str,"DISABLED")
    L_RO_PROP(int,tx_power_disarmed,set_tx_power_disarmed,-1)
    L_RO_PROP(int,n_received_packets_rolling,set_n_received_packets_rolling,0)
    // A card might have more than one antenna
    L_RO_PROP(int,curr_rx_rssi_dbm_antenna1,set_curr_rx_rssi_dbm_antenna1,-128)
    L_RO_PROP(int,curr_rx_rssi_dbm_antenna2,set_curr_rx_rssi_dbm_antenna2,-128)
    L_RO_PROP(int,rx_snr_antenna1,set_rx_snr_antenna1,-128)
    L_RO_PROP(int,rx_snr_antenna2,set_rx_snr_antenna2,-128)
    L_RO_PROP(int,rx_noise_dbm,set_rx_noise_dbm,-128)
    L_RO_PROP(int,rx_noise_dbm_antenna1,set_rx_noise_dbm_antenna1,-128)
    L_RO_PROP(int,rx_noise_dbm_antenna2,set_rx_noise_dbm_antenna2,-128)
    L_RO_PROP(int,rx_evm_db,set_rx_evm_db,-128)
    L_RO_PROP(bool,devourer_quality_valid,set_devourer_quality_valid,false)
    L_RO_PROP(QString,devourer_link_health,set_devourer_link_health,"N/A")
    L_RO_PROP(bool,rx_paths_valid,set_rx_paths_valid,false)
    L_RO_PROP(int,rx_active_path_mask,set_rx_active_path_mask,0)
    L_RO_PROP(int,rx_active_path_count,set_rx_active_path_count,0)
    L_RO_PROP(int,card_temperature,set_card_temperature,-128)
    // Canonical temperature exposed to the UI, regardless of whether the
    // radio reports degrees Celsius or Devourer's relative thermal value.
    L_RO_PROP(int,temperature_state,set_temperature_state,-1)
    L_RO_PROP(QString,temperature_state_text,set_temperature_state_text,"N/A")
    L_RO_PROP(bool,thermal_valid,set_thermal_valid,false)
    L_RO_PROP(int,thermal_raw,set_thermal_raw,-1)
    L_RO_PROP(int,thermal_baseline,set_thermal_baseline,-1)
    L_RO_PROP(int,thermal_delta,set_thermal_delta,0)
    L_RO_PROP(QString,card_temperature_status,set_card_temperature_status,"N/A")
    //
    L_RO_PROP(int,card_type,set_card_type,-1) // -1 = no info available yet, otherwise, openhd card type (0..?)
    L_RO_PROP(QString,card_type_as_string,set_card_type_as_string,"N/A")
    L_RO_PROP(int,card_type_supported,set_card_type_supported,false)
    // exta
    L_RO_PROP(int,card_sub_type,set_card_sub_type,-1)
public:
    L_RO_PROP(int,mWIFI_CARD_SUB_TYPE_RTL8812AU_ASUS,unused_WIFI_CARD_SUB_TYPE_RTL8812AU_ASUS,1)
    L_RO_PROP(int,mWIFI_CARD_SUB_TYPE_RTL8812AU_X20,unused_WIFI_CARD_SUB_TYPE_RTL8812AU_X20,2)
public:
    explicit WiFiCard(bool is_air,int card_idx,QObject *parent = nullptr);
    static constexpr int N_CARDS=4;
    // Ground might have multiple rx-es
    static WiFiCard& instance_gnd(int index);
    // Keep the default primary Air card accessor for existing widgets.
    static WiFiCard& instance_air();
    static WiFiCard& instance_air(int index);
    //
    void update_wave(const QVariantMap& row, bool newSession, bool canTransmit);
    void process_mavlink(const RadioStatus::Card &msg, bool wave = false);
    // Decode CARD_TYPE_n parameters with the same names as live card statistics.
    Q_INVOKABLE QString cardTypeName(int type) const;

    static int helper_get_gnd_curr_best_rssi();
    static int helper_get_gnd_worst_temperature_state();
    static QString helper_get_gnd_temperature_display();
private:
    std::chrono::steady_clock::time_point m_last_disconnected_warning=std::chrono::steady_clock::now();
    static constexpr auto CARD_DISCONNECTED_WARNING_INTERVAL=std::chrono::seconds(3);
    const bool m_is_air_card;
    const int m_card_idx;
    // On the OSD, we show how many packets were received on each card in X seconds intervals
    std::chrono::steady_clock::time_point m_last_packets_in_X_second_recalculation=std::chrono::steady_clock::now();
    int64_t m_last_packets_in_X_second_value=-1;
    // Expire per-card telemetry on both Air and Ground.
    std::unique_ptr<QTimer> m_alive_timer = nullptr;
    std::atomic<int64_t> m_last_mavlink_message=0;
    void update_alive();
};

#endif // WIFICARD_H

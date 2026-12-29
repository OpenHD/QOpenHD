#include <QLoggingCategory>
Q_LOGGING_CATEGORY(ohdUnhandledLog, "qopenhd.mavlink.unhandled.openhd", QtWarningMsg)

#include "aohdsystem.h"
#include "wave_rx.h"

#include "../../common/StringHelper.hpp"
#include "../../common/TimeHelper.hpp"
#include "QOpenHDVideoHelper.hpp"
#include "tutil/telemetryutil.hpp"
#include "wificard.h"
#include "rcchannelsmodel.h"
#include "camerastreammodel.h"

#include <string>
#include <sstream>
#include <MavlinkTelemetry.h>

#include <logging/logmessagesmodel.h>
#include <logging/hudlogmessagesmodel.h>

#include "util/qopenhd.h"
#include "../tutil/qopenhdmavlinkhelper.hpp"

#include <../util/WorkaroundMessageBox.h>
#include "../settings/wblinksettingshelper.h"
#include "../settings/mavlinksettingsmodel.h"

#include "openhd_core/platform.hpp"
#include "openhd_core/wifi_card_type.h"
#include "temperaturestate.h"
#include <algorithm>
#include <cstring>
#include <limits>

namespace {
uint32_t link_usage_u32(const uint8_t* data, int offset) {
    return static_cast<uint32_t>(data[offset]) |
           (static_cast<uint32_t>(data[offset + 1]) << 8) |
           (static_cast<uint32_t>(data[offset + 2]) << 16) |
           (static_cast<uint32_t>(data[offset + 3]) << 24);
}
}

// From https://netbeez.net/blog/what-is-mcs-index/
static std::vector<int> get_dbm_20mhz(){
    return {-82,-79,-77,-74,-70,-66,-65,-64,-59,-57};
}
static std::vector<int> get_dbm_40mhz(){
    return {-79,-76,-74,-71,-67,-63,-62,-61,-56,-54};
}

static int get_required_dbm_for_rate(int channel_width,int mcs_index){
    const auto values=channel_width==20 ? get_dbm_20mhz() : get_dbm_40mhz();
    if(mcs_index>=0 && mcs_index<static_cast<int>(values.size())){
        return values[mcs_index];
    }
    return 0;
}
// Bit field for boolean only value(s)
struct MonitorModeLinkBitfield {
    bool stbc;
    bool lpdc;
    bool short_guard;
    bool curr_rx_last_packet_status_good;
    bool artosyn_link_active;
    bool artosyn_debug_stats_present;
};
static MonitorModeLinkBitfield parse_monitor_link_bitfield(uint8_t bitfield){
    return MonitorModeLinkBitfield{
        (bitfield & (1U << 0U)) != 0,
        (bitfield & (1U << 1U)) != 0,
        (bitfield & (1U << 2U)) != 0,
        (bitfield & (1U << 3U)) != 0,
        (bitfield & (1U << 4U)) != 0,
        (bitfield & (1U << 5U)) != 0};
}

static std::string ohd_version_as_string(uint8_t major, uint8_t minor,
                                         uint8_t patch, uint8_t release_type,
                                         uint8_t release_number) {
    std::stringstream ss;
    ss << (int)major << "." << (int)minor << "." << (int)patch;
    if (release_type == 0) {
        // This is a 'proper' release
    } else if (release_type == 1) {
        ss << "-beta";  // testers only
    } else if (release_type == 2) {
        ss << "-alpha";  // internal only
    } else if (release_type == 4) {
        ss << "-rc";
        if (release_number) ss << int(release_number);
    } else {
        ss << "-unknown";
    }
    return ss.str();
}

AOHDSystem::AOHDSystem(const bool is_air,QObject *parent)
    : QObject{parent},m_is_air(is_air)
{
    m_alive_timer = std::make_unique<QTimer>(this);
    QObject::connect(m_alive_timer.get(), &QTimer::timeout, this, &AOHDSystem::update_alive);
    m_alive_timer->start(1000);
    if (m_is_air) {
        m_detection_expiry = new QTimer(this);
        m_detection_expiry->setSingleShot(true);
        m_detection_expiry->setTimerType(Qt::PreciseTimer);
        connect(m_detection_expiry, &QTimer::timeout, this, [this] {
            if (m_primary_detections.isEmpty()) return;
            m_primary_detections.clear();
            emit primary_detections_changed();
        });
    }
}

AOHDSystem &AOHDSystem::instanceAir()
{
    static AOHDSystem air(true);
    return air;
}

AOHDSystem &AOHDSystem::instanceGround()
{
    static AOHDSystem ground(false);
    return ground;
}

bool AOHDSystem::process_primary_detections(const mavlink_data96_t& msg)
{
    // OpenHD DATA96 type 0x44, OHD1. See OpenHD's zero3w-npu-detection.md.
    constexpr int headerSize = 15;
    constexpr int boxSize = 10;
    constexpr int maxBoxes = 8;
    if (msg.type != 0x44 || msg.len < headerSize ||
        std::memcmp(msg.data, "OHD1", 4) != 0) return false;
    const auto u16 = [](const uint8_t* data) { return int(data[0]) | (int(data[1]) << 8); };
    const int count = msg.data[14];
    const int width = u16(msg.data + 4);
    const int height = u16(msg.data + 6);
    const int age = u16(msg.data + 8);
    if (count > maxBoxes || msg.len != headerSize + boxSize * count ||
        !width || !height || age > 350) return true;
    const quint32 sequence = link_usage_u32(msg.data, 10);
    static constexpr const char* classes[] = {
        "person", "bicycle", "car", "motorcycle", "airplane", "bus", "train", "truck",
        "boat", "traffic light", "fire hydrant", "stop sign", "parking meter", "bench",
        "bird", "cat", "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra",
        "giraffe", "backpack", "umbrella", "handbag", "tie", "suitcase", "frisbee",
        "skis", "snowboard", "sports ball", "kite", "baseball bat", "baseball glove",
        "skateboard", "surfboard", "tennis racket", "bottle", "wine glass", "cup",
        "fork", "knife", "spoon", "bowl", "banana", "apple", "sandwich", "orange",
        "broccoli", "carrot", "hot dog", "pizza", "donut", "cake", "chair", "couch",
        "potted plant", "bed", "dining table", "toilet", "TV", "laptop", "mouse",
        "remote", "keyboard", "cell phone", "microwave", "oven", "toaster", "sink",
        "refrigerator", "book", "clock", "vase", "scissors", "teddy bear",
        "hair drier", "toothbrush"
    };
    QVariantList boxes;
    for (int i = 0; i < count; ++i) {
        const auto* box = msg.data + headerSize + i * boxSize;
        const int left = u16(box + 2), top = u16(box + 4);
        const int right = u16(box + 6), bottom = u16(box + 8);
        if (box[0] >= std::size(classes) || box[1] > 100 ||
            right <= left || bottom <= top) continue;
        boxes.push_back(QVariantMap{
            {"label", QString::fromLatin1(classes[box[0]])}, {"confidence", int(box[1])},
            {"x", left / 65535.0}, {"y", top / 65535.0},
            {"w", (right - left) / 65535.0}, {"h", (bottom - top) / 65535.0}
        });
    }
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(450 - age);
    QMetaObject::invokeMethod(this, [this, width, height, sequence, deadline, boxes] {
        const auto remaining = std::chrono::duration_cast<std::chrono::milliseconds>(
            deadline - std::chrono::steady_clock::now()).count();
        const quint32 advance = sequence - m_detection_sequence;
        if (remaining <= 0 || (m_detection_expiry->isActive() &&
                              (advance == 0 || advance >= 0x80000000U))) return;
        m_detection_sequence = sequence;
        m_detection_expiry->start(static_cast<int>(remaining));
        const QVariantMap next = boxes.isEmpty() ? QVariantMap{} :
                                     QVariantMap{{"width", width}, {"height", height}, {"boxes", boxes}};
        if (m_primary_detections == next) return;
        m_primary_detections = next;
        emit primary_detections_changed();
    }, Qt::QueuedConnection);
    return true;
}

bool AOHDSystem::process_message(const mavlink_message_t &msg)
{
    if(msg.sysid != get_own_sys_id()){ // improper usage
        qDebug()<<"AOHDSystem::process_message: wron sys id";
        return false;
    }
    autofech_params_if_apropriate();
    m_last_message_ms=QOpenHDMavlinkHelper::getTimeMilliseconds();
    bool consumed=false;
    switch(msg.msgid){
        case MAVLINK_MSG_ID_OPENHD_VERSION_MESSAGE:{
            mavlink_openhd_version_message_t parsedMsg;
            mavlink_msg_openhd_version_message_decode(&msg,&parsedMsg);
            set_openhd_version(ohd_version_as_string(parsedMsg.major,parsedMsg.minor,parsedMsg.patch,parsedMsg.release_type,parsedMsg.dummy).c_str());
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_OPENHD_CORE_STATUS:{
            mavlink_openhd_core_status_t parsedMsg;
            mavlink_msg_openhd_core_status_decode(&msg,&parsedMsg);
            process_openhd_core_status(parsedMsg);
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_OPENHD_POWER_STATUS:{
            mavlink_openhd_power_status_t parsedMsg;
            mavlink_msg_openhd_power_status_decode(&msg,&parsedMsg);
            process_openhd_power_status(parsedMsg);
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_OPENHD_MICROHARD_STATUS:{
            mavlink_openhd_microhard_status_t parsedMsg;
            mavlink_msg_openhd_microhard_status_decode(&msg,&parsedMsg);
            process_openhd_microhard_status(parsedMsg);
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_DATA96:{
            mavlink_data96_t parsed{};
            mavlink_msg_data96_decode(&msg, &parsed);
            if (msg.compid == MAV_COMP_ID_ONBOARD_COMPUTER && parsed.type == 0x41) {
                RadioStatus::Status status;
                if (!RadioStatus::decode(parsed.data, parsed.len, m_is_air, status)) break;
                if (status.card.card_type == 16) clear_wave();
                else if (m_wave_received != std::chrono::steady_clock::time_point{}) {
                    // In multi-link mode the independent radio must not overwrite Wave signal.
                    consumed = true;
                    break;
                }
                if (status.hasCard) process_x0(status.card);
                process_x1(status.link);
                process_x2(status.telemetry);
                if (status.hasVideo) {
                    if (m_is_air) process_x3(status.tx);
                    else process_x4(status.rx);
                }
                consumed = true;
                break;
            }
            if (msg.compid == MAV_COMP_ID_ONBOARD_COMPUTER && parsed.type == 0x57) {
                const auto b = parsed.data;
                auto radio = WaveRx::diagnostics(b, parsed.len);
                if (!radio.isEmpty()) {
                    m_radio_received = std::chrono::steady_clock::now();
                    if (radio != m_wave_radio) {
                        m_wave_radio = std::move(radio);
                        emit wave_radio_changed();
                    }
                    consumed = true;
                    break;
                }
                WaveRx::Transmitter tx{};
                if (m_is_air && WaveRx::decodeTx(b, parsed.len, tx)) {
                    m_wave_received = std::chrono::steady_clock::now();
                    set_artosyn_link_detected(false);
                    set_curr_mcs_index(tx.mcs);
                    set_curr_channel_width_mhz(tx.width);
                    set_count_tx_dropped_packets(tx.rejected);
                    set_link_parity(tx.parity);
                    set_link_smart(tx.smart);
                    for (int i = 0; i < 2; ++i)
                        CameraStreamModel::instance(i).update_wave_parity(tx.parity);
                    consumed = true;
                    break;
                }
                if (!m_is_air && parsed.len == 9 && !std::memcmp(b, "WVC1", 4)) {
                    set_link_operation(b[4] < 100 ? 1 : 0);
                    WBLinkSettingsHelper::instance().process_scan(
                        {b[4], qFromLittleEndian<quint16>(b+5), b[7], bool(b[8])});
                    consumed = true;
                    break;
                }
            }
            if (!m_is_air && parsed.type == 0x57 &&
                    msg.compid == MAV_COMP_ID_ONBOARD_COMPUTER) {
                auto sample = WaveRx::decode(parsed.data, parsed.len);
                if (sample.isEmpty()) break;
                apply_wave_receiver(std::move(sample));
                consumed = true;
                break;
            }
            if (m_is_air && msg.compid == MAV_COMP_ID_ONBOARD_COMPUTER &&
                process_primary_detections(parsed)) {
                consumed = true;
                break;
            }
            if(parsed.type == 0x47 && parsed.len == 76 &&
               std::memcmp(parsed.data,"OHDG",4)==0 && parsed.data[4]==1) {
                const auto flags=parsed.data[5];
                auto u64=[&](int offset) { quint64 value=0;for(int i=0;i<8;++i)value|=quint64(parsed.data[offset+i])<<(8*i);return value; };
                auto ip=[&](int offset) { return QString::fromLatin1(reinterpret_cast<const char*>(parsed.data+offset),16).split(QChar(0)).first(); };
                QVariantMap details;
                if(flags&1) { details["system_used_bytes"]=double(u64(12));details["system_total_bytes"]=double(u64(20)); }
                if(flags&2) { details["logs_used_bytes"]=double(u64(28));details["logs_total_bytes"]=double(u64(36)); }
                if(flags&4) { quint32 count=0;for(int i=0;i<4;++i)count|=quint32(parsed.data[8+i])<<(8*i);details["hotspot_clients"]=count; }
                if(flags&8)details["hotspot_ip"]=ip(44);
                if(flags&16)details["public_ip"]=ip(60);
                set_ground_details(details);
                m_ground_details_received=std::chrono::steady_clock::now();
                consumed=true;break;
            }
            if(parsed.type != 0x4f || parsed.len < 16 || parsed.len > 96 ||
                    std::memcmp(parsed.data, "OHLU", 4) != 0 || parsed.data[4] != 1) break;
            if (msg.compid != MAV_COMP_ID_ONBOARD_COMPUTER ||
                (!m_is_air && parsed.data[5] != 2)) break;
            process_link_usage(parsed);
            consumed = true;
        }break;
        case MAVLINK_MSG_ID_NAMED_VALUE_INT:{
            if(!m_is_air) break;
            mavlink_named_value_int_t parsedMsg{};
            mavlink_msg_named_value_int_decode(&msg,&parsedMsg);
            const std::string name(parsedMsg.name, strnlen(parsedMsg.name, sizeof(parsedMsg.name)));
            if(name=="LTE_ACTIVE") set_fleetcontrol_lte_active(parsedMsg.value != 0);
            else if(name=="LTE_UP_KB") set_fleetcontrol_lte_upload_kbit(std::max(0, parsedMsg.value));
            else if(name=="LTE_DN_KB") set_fleetcontrol_lte_download_kbit(std::max(0, parsedMsg.value));
            else if(name=="LTE_MAX_KB") set_fleetcontrol_lte_max_kbit(std::max(0, parsedMsg.value));
            else break;
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_DEBUG_VECT:{
            if(!m_is_air) break;
            if(msg.compid!=OHD_COMP_ID_AIR_CAMERA_PRIMARY &&
               msg.compid!=OHD_COMP_ID_AIR_CAMERA_SECONDARY) break;
            mavlink_debug_vect_t latency{};
            mavlink_msg_debug_vect_decode(&msg,&latency);
            const std::string name(latency.name, strnlen(latency.name, sizeof(latency.name)));
            if(name!="OHD_LAT" && name!="OHD_SOF") break;
            const int index=msg.compid==OHD_COMP_ID_AIR_CAMERA_SECONDARY ? 1 : 0;
            CameraStreamModel::instance(index).update_air_video_latency(latency, name=="OHD_SOF");
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_OPENHD_CAMERA_STATUS_AIR:{
            mavlink_openhd_camera_status_air_t parsedMsg;
            mavlink_msg_openhd_camera_status_air_decode(&msg,&parsedMsg);
            if(msg.compid==OHD_COMP_ID_AIR_CAMERA_PRIMARY){
                CameraStreamModel::instance(0).update_mavlink_openhd_camera_status_air(parsedMsg);
            }else if(msg.compid==OHD_COMP_ID_AIR_CAMERA_SECONDARY){
                CameraStreamModel::instance(1).update_mavlink_openhd_camera_status_air(parsedMsg);
                set_dirty_air_has_secondary_cam(true);
                // QML automatically starts the secondary video view from camera
                // status/STREAMING_E; users no longer configure a stream count.
                set_n_openhd_cameras(2);

            }
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_OPENHD_ONBOARD_COMPUTER_STATUS_EXTENSION:{
            mavlink_openhd_onboard_computer_status_extension_t parsedMsg;
            mavlink_msg_openhd_onboard_computer_status_extension_decode(&msg,&parsedMsg);
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_ONBOARD_COMPUTER_STATUS:{
            mavlink_onboard_computer_status_t parsedMsg;
            mavlink_msg_onboard_computer_status_decode(&msg,&parsedMsg);
            process_onboard_computer_status(parsedMsg);
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_HEARTBEAT:{
            mavlink_heartbeat_t parsedMsg;
            mavlink_msg_heartbeat_decode(&msg,&parsedMsg);
            m_last_heartbeat_ms=QOpenHDMavlinkHelper::getTimeMilliseconds();
            if(parsedMsg.autopilot!=MAV_AUTOPILOT_INVALID){
                qDebug()<<"Warning OpenHD systems should always set autopilot to none";
            }
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_RC_CHANNELS:{
            if (!m_is_air) {
                mavlink_rc_channels_t raw{};
                mavlink_msg_rc_channels_decode(&msg, &raw);
                RCChannelsModel::instanceJoystick().update_all_channels(Telemetryutil::mavlink_msg_rc_channels_to_array(raw));
            }
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_RC_CHANNELS_OVERRIDE:{
             mavlink_rc_channels_override_t parsedMsg;
             mavlink_msg_rc_channels_override_decode(&msg,&parsedMsg);
             RCChannelsModel::instanceGround().update_all_channels(Telemetryutil::mavlink_msg_rc_channels_override_to_array(parsedMsg));
            consumed=true;
        };break;
        case MAVLINK_MSG_ID_STATUSTEXT:{
             mavlink_statustext_t parsedMsg;
             mavlink_msg_statustext_decode(&msg,&parsedMsg);
             auto tmp=Telemetryutil::statustext_convert(parsedMsg);
             if(m_is_air){
                if(!CameraStreamModel::process_openhd_video_latency_message(tmp.message) &&
                   !CameraStreamModel::process_openhd_pipeline_debug_message(tmp.message)){
                    LogMessagesModel::instanceOHDAir().addLogMessage("OHD[A]",tmp.message.c_str(),tmp.level);
                }
             }else if(!CameraStreamModel::process_wb_video_latency(tmp.message)){
                LogMessagesModel::instanceGround().addLogMessage("OHD[G]",tmp.message.c_str(),tmp.level);
             }
             // Notify user in HUD of external device connect / disconnect events
             if(tmp.message.find("External device") != std::string::npos){
                HUDLogMessagesModel::instance().add_message(tmp.level,tmp.message.c_str());
             }
            consumed=true;
        }break;
        case MAVLINK_MSG_ID_V2_EXTENSION: {
            mavlink_v2_extension_t ext{};
            mavlink_msg_v2_extension_decode(&msg, &ext);
            auto b = ext.payload;
            if (msg.compid != MAV_COMP_ID_ONBOARD_COMPUTER || ext.message_type != 0x5753 ||
                std::memcmp(b, "WVS1", 4) || b[5] > 2 || (m_is_air && b[5] != 1)) break;
            RadioStatus::Survey page;
            page.progress_perc = b[4];
            page.source = b[5] == 2 ? 0x4456 : b[5] == 1 ? 0x4553 : 0x504b;
            page.batch = qFromLittleEndian<qint32>(b+6);
            page.page = qFromLittleEndian<quint32>(b+10);
            for (int i = 0; i < 30; ++i) {
                page.channels_mhz[i] = qFromLittleEndian<quint16>(b+14+6*i);
                page.foreign_packets[i] = qFromLittleEndian<quint16>(b+16+6*i);
                page.metrics[i] = qFromLittleEndian<quint16>(b+18+6*i);
            }
            if (!m_is_air) set_link_operation(page.progress_perc < 100 ? 2 : 0);
            WBLinkSettingsHelper::instance().process_survey(page);
            consumed = true;
        }break;
        case MAVLINK_MSG_ID_OPENHD_SYS_STATUS1:{
            mavlink_openhd_sys_status1_t parsed;
            mavlink_msg_openhd_sys_status1_decode(&msg,&parsed);
            process_sys_status1(parsed);
            consumed=true;
        }break;
        default:{
            qCDebug(ohdUnhandledLog)<<"Unhandled OpenHD MAVLink message"
                   <<"msgid"<<msg.msgid
                   <<"sysid"<<msg.sysid
                   <<"compid"<<msg.compid;
        }break;
        /*case MAVLINK_MSG_ID_OPENHD_LOG_MESSAGE:{
            mavlink_openhd_log_message_t parsedMsg;
            mavlink_msg_openhd_log_message_decode(&msg,&parsedMsg);
            const QString message{parsedMsg.text};
            const quint64 timestamp=parsedMsg.timestamp;
            const quint8 severity=parsedMsg.severity;
            qDebug()<<"Log message:"<<message;
            LogMessagesModel::instance().addLogMessage({"OHD",message,timestamp,LogMessagesModel::log_severity_to_color(severity)});
            break;
        }*/
    }
    return consumed;
}

QString AOHDSystem::get_rate_for_mcs_bw(int mcs, int bw)
{
    return "TODO";
}

static int avg_percent_or_unset(const std::array<uint8_t, 8> &values){
    int sum=0;
    int count=0;
    for(uint8_t value : values){
        if(value==std::numeric_limits<uint8_t>::max()){
            continue;
        }
        sum+=value;
        count++;
    }
    return count==0 ? -1 : sum / count;
}

static int avg_percent_or_unset_4(const std::array<uint8_t, 4> &values){
    int sum=0;
    int count=0;
    for(uint8_t value : values){
        if(value==std::numeric_limits<uint8_t>::max()){
            continue;
        }
        sum+=value;
        count++;
    }
    return count==0 ? -1 : sum / count;
}

void AOHDSystem::process_onboard_computer_status(const mavlink_onboard_computer_status_t &msg)
{
    set_onboard_time_usec(msg.time_usec);
    set_onboard_uptime_ms(static_cast<int>(msg.uptime));
    set_onboard_ram_usage_mib(msg.ram_usage == std::numeric_limits<uint32_t>::max()
                                  ? -1
                                  : static_cast<int>(msg.ram_usage));
    set_onboard_ram_total_mib(msg.ram_total == std::numeric_limits<uint32_t>::max()
                                  ? -1
                                  : static_cast<int>(msg.ram_total));
    set_onboard_temperature_board(msg.temperature_board == std::numeric_limits<int8_t>::max()
                                      ? -1
                                      : static_cast<int>(msg.temperature_board));
    set_onboard_type(static_cast<int>(msg.type));

    std::copy_n(msg.storage_type, m_onboard_storage_type.size(), m_onboard_storage_type.begin());
    std::copy_n(msg.storage_usage, m_onboard_storage_usage.size(), m_onboard_storage_usage.begin());
    std::copy_n(msg.storage_total, m_onboard_storage_total.size(), m_onboard_storage_total.begin());
    std::copy_n(msg.link_type, m_onboard_link_type.size(), m_onboard_link_type.begin());
    std::copy_n(msg.link_tx_rate, m_onboard_link_tx_rate.size(), m_onboard_link_tx_rate.begin());
    std::copy_n(msg.link_rx_rate, m_onboard_link_rx_rate.size(), m_onboard_link_rx_rate.begin());
    std::copy_n(msg.link_tx_max, m_onboard_link_tx_max.size(), m_onboard_link_tx_max.begin());
    std::copy_n(msg.link_rx_max, m_onboard_link_rx_max.size(), m_onboard_link_rx_max.begin());
    std::copy_n(msg.fan_speed, m_onboard_fan_speed.size(), m_onboard_fan_speed.begin());
    std::copy_n(msg.cpu_cores, m_onboard_cpu_cores.size(), m_onboard_cpu_cores.begin());
    std::copy_n(msg.cpu_combined, m_onboard_cpu_combined.size(), m_onboard_cpu_combined.begin());
    std::copy_n(msg.gpu_cores, m_onboard_gpu_cores.size(), m_onboard_gpu_cores.begin());
    std::copy_n(msg.gpu_combined, m_onboard_gpu_combined.size(), m_onboard_gpu_combined.begin());
    std::copy_n(msg.temperature_core, m_onboard_temperature_core.size(), m_onboard_temperature_core.begin());

    set_onboard_cpu_usage_avg(avg_percent_or_unset(m_onboard_cpu_cores));
    set_onboard_gpu_usage_avg(avg_percent_or_unset_4(m_onboard_gpu_cores));

    // OpenHD historically overloaded several fields in this common MAVLink
    // message. Only CPU usage has compatible semantics. The typed OpenHD core,
    // power and storage messages are the authoritative sources for the rest.
    set_curr_cpuload_perc(onboard_cpu_usage_avg());
}

QVariantList AOHDSystem::get_onboard_cpu_cores() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_cpu_cores.size()));
    for(uint8_t value : m_onboard_cpu_cores){
        list.push_back(static_cast<int>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_cpu_combined() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_cpu_combined.size()));
    for(uint8_t value : m_onboard_cpu_combined){
        list.push_back(static_cast<int>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_gpu_cores() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_gpu_cores.size()));
    for(uint8_t value : m_onboard_gpu_cores){
        list.push_back(static_cast<int>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_gpu_combined() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_gpu_combined.size()));
    for(uint8_t value : m_onboard_gpu_combined){
        list.push_back(static_cast<int>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_temperature_cores() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_temperature_core.size()));
    for(int8_t value : m_onboard_temperature_core){
        list.push_back(static_cast<int>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_fan_speeds() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_fan_speed.size()));
    for(int16_t value : m_onboard_fan_speed){
        list.push_back(static_cast<int>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_storage_type() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_storage_type.size()));
    for(uint32_t value : m_onboard_storage_type){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_storage_usage() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_storage_usage.size()));
    for(uint32_t value : m_onboard_storage_usage){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_storage_total() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_storage_total.size()));
    for(uint32_t value : m_onboard_storage_total){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_link_type() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_link_type.size()));
    for(uint32_t value : m_onboard_link_type){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_link_tx_rate() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_link_tx_rate.size()));
    for(uint32_t value : m_onboard_link_tx_rate){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_link_rx_rate() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_link_rx_rate.size()));
    for(uint32_t value : m_onboard_link_rx_rate){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_link_tx_max() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_link_tx_max.size()));
    for(uint32_t value : m_onboard_link_tx_max){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

QVariantList AOHDSystem::get_onboard_link_rx_max() const
{
    QVariantList list;
    list.reserve(static_cast<int>(m_onboard_link_rx_max.size()));
    for(uint32_t value : m_onboard_link_rx_max){
        list.push_back(static_cast<qulonglong>(value));
    }
    return list;
}

void AOHDSystem::process_openhd_core_status(const mavlink_openhd_core_status_t &msg)
{
    set_curr_soc_temp_degree(msg.cpu_temp);
    set_curr_txc_temp_degree_1(msg.wifi0_temp);
    set_curr_txc_temp_degree_2(msg.wifi1_temp);
    m_received_radio_temperature_ms = QOpenHDMavlinkHelper::getTimeMilliseconds();
    update_radio_temperature();
    set_curr_cpu_freq_mhz(msg.cpu_clock);
    set_curr_isp_freq_mhz(msg.isp_clock);
    set_curr_h264_freq_mhz(msg.h264_clock);
    set_curr_core_freq_mhz(msg.core_clock);
    set_curr_v3d_freq_mhz(msg.v3d_clock);
    set_curr_space_left_mb(msg.storage_left_mb);
    set_rpi_undervolt_error(msg.undervolt_status==1);
    const uint8_t ohd_platform=msg.platform_type;
    set_ohd_platform(ohd_platform);
    if(m_is_air && QOpenHD::instance().is_platform_rpi() && ohd_platform==30){
        // Air is x20, and qopenhd is running on rpi
        if(!m_x20_rpi_upgrade_warning_logged){
            QOpenHD::instance().show_toast("X20 -> RPI has high latency.\nPlease upgrade your ground station to next gen.");
            m_x20_rpi_upgrade_warning_logged=true;
        }
    }
    const auto platform_as_str=x_platform_type_to_string(ohd_platform);
    set_ohd_platform_type_as_string(platform_as_str.c_str());
    set_air_reported_fc_sys_id(msg.fc_sys_id);
    set_primary_link_type(msg.operating_mode);
    if(msg.operating_mode == 4){
        set_artosyn_link_detected(true);
    }
}

void AOHDSystem::process_openhd_power_status(const mavlink_openhd_power_status_t &msg)
{
    set_ina219_voltage_millivolt(msg.voltage_mv);
    set_ina219_current_milliamps(msg.current_ma);
    set_battery_percent(msg.battery_percent);
    // charging_status unused for now in QOpenHD?
}

void AOHDSystem::process_openhd_microhard_status(const mavlink_openhd_microhard_status_t &msg)
{
    set_microhard_enabled(msg.enabled);
    set_microhard_rssi(msg.rssi);
    set_microhard_tx_pwr(msg.tx_power);
    set_microhard_bw(msg.bandwidth);
    set_microhard_freq(msg.frequency);
    set_microhard_noise(msg.noise);
    set_microhard_snr(msg.snr);
}

void AOHDSystem::update_radio_temperature()
{
    int worst = TemperatureTelemetry::Unknown;
    int hottestReading = std::numeric_limits<int>::min();
    bool hottestRelative = false;
    QString display = QStringLiteral("N/A");
    QVariantList warnings;
    const auto now = QOpenHDMavlinkHelper::getTimeMilliseconds();
    for (int i = 0; i < (m_has_per_card_temperature ? WiFiCard::N_CARDS : 2); ++i) {
        int state = TemperatureTelemetry::Unknown;
        int reading = std::numeric_limits<int>::min();
        bool relative = false;
        QString value;
        if (m_has_per_card_temperature) {
            const auto& card = m_is_air ? WiFiCard::instance_air(i) : WiFiCard::instance_gnd(i);
            if (!card.alive()) continue;
            state = card.temperature_state();
            value = card.card_temperature_status();
            relative = card.thermal_valid();
            reading = relative ? card.thermal_delta() : card.card_temperature();
        } else if (m_received_radio_temperature_ms >= 0 && now - m_received_radio_temperature_ms < 5000) {
            const int celsius = i == 0 ? curr_txc_temp_degree_1() : curr_txc_temp_degree_2();
            state = TemperatureTelemetry::fromLegacyCelsius(celsius);
            value = TemperatureTelemetry::displayCelsius(celsius);
            reading = celsius;
        }
        if (state > worst || (state == worst && relative == hottestRelative && reading > hottestReading)) {
            worst = state;
            display = value;
            hottestReading = reading;
            hottestRelative = relative;
        }
        if (state >= TemperatureTelemetry::Hot)
            warnings.append(QVariantMap{{"index", i}, {"state", state}, {"value", value}});
    }
    set_radio_temperature_state(worst);
    set_radio_temperature_state_text(TemperatureTelemetry::toString(worst));
    set_radio_temperature_display_text(display);
    set_radio_temperature_warnings(warnings);
}

void AOHDSystem::apply_wave_receiver(QVariantMap sample)
{
    const bool active = !sample.isEmpty();
    const bool changed = sample.value("session") != m_wave_rx.value("session");
    const auto rows = sample.value("cards").toList();
    const bool passive = sample.value("passive").toBool();
    if (active) {
        m_wave_received = std::chrono::steady_clock::now();
        set_artosyn_link_detected(false);
        set_artosyn_debug_stats_available(false);
        set_current_rx_signal_quality(-1);
    }
    for (int i = 0; i < 2; ++i)
        WiFiCard::instance_gnd(i).update_wave(rows.value(i).toMap(), changed, !passive && i == 0);
    set_current_rx_rssi(sample.value("rssi", -128).toInt());
    set_curr_rx_packet_loss_perc(qRound(sample.value("loss", -1).toDouble()));
    set_curr_rx_last_packet_status_good(sample.value("video").toBool());
    set_curr_mcs_index(sample.value("mcs", -1).toInt());
    set_curr_channel_width_mhz(sample.value("width", -1).toInt());
    set_link_fragments_recovered(sample.value("recovered", -1).toLongLong());
    set_tx_operating_mode(passive ? 1 : 0);
    m_wave_rx = std::move(sample);
    emit wave_rx_changed();
}

void AOHDSystem::clear_wave()
{
    if (m_wave_received == std::chrono::steady_clock::time_point{}) return;
    m_wave_received = {};
    if (!m_is_air) {
        apply_wave_receiver({});
        return;
    }
    set_curr_mcs_index(-1);
    set_curr_channel_width_mhz(-1);
    set_count_tx_dropped_packets(0);
    set_link_parity(-1);
    set_link_smart(-1);
    for (int i = 0; i < 2; ++i)
        CameraStreamModel::instance(i).update_wave_parity(-1);
}

void AOHDSystem::process_x0(const RadioStatus::Card &msg){
    if(msg.card_index >= WiFiCard::N_CARDS){
        qDebug()<<"Invalid Wi-Fi card index"<<msg.card_index;
        return;
    }
    auto& card = m_is_air ? WiFiCard::instance_air(msg.card_index)
                          : WiFiCard::instance_gnd(msg.card_index);
    card.process_mavlink(msg);
    // Invalid modern telemetry is unavailable, never legacy Celsius.
    m_has_per_card_temperature = true;
    update_radio_temperature();
    if(m_is_air){
        if(msg.card_index == 0) set_current_rx_rssi(card.curr_rx_rssi_dbm());
    }else{
        set_current_rx_rssi(WiFiCard::helper_get_gnd_curr_best_rssi());
    }
    // TODO: r.n we don't differentiate signal quality per card
    if(msg.card_index==0){
        set_current_rx_signal_quality(msg.rx_signal_quality_adapter);
        const bool is_artosyn =
            msg.card_type ==
            openhd::wifi_card_type_to_int(openhd::WiFiCardType::ARTOSYN);
        if (is_artosyn) {
            set_artosyn_link_detected(true);
        } else if (msg.card_type !=
                   openhd::wifi_card_type_to_int(openhd::WiFiCardType::UNKNOWN)) {
            set_artosyn_link_detected(false);
        }
    }
}

void AOHDSystem::process_x1(const RadioStatus::Link &msg){
    set_sent_link_bitrate_bps(msg.curr_tx_bps >= 0 ? msg.curr_tx_bps : -1);
    set_received_link_bitrate_bps(msg.curr_rx_bps >= 0 ? msg.curr_rx_bps : -1);
    m_received_link_bitrate_update_ms = QOpenHDMavlinkHelper::getTimeMilliseconds();
    //qDebug()<<"Got RadioStatus::Link";
    set_curr_rx_packet_loss_perc(msg.curr_rx_packet_loss_perc);
    set_count_tx_inj_error_hint(msg.count_tx_inj_error_hint);
    set_count_tx_dropped_packets(msg.count_tx_dropped_packets);
    const int new_mcs_index = msg.curr_tx_mcs_index == 255 ? -1 : msg.curr_tx_mcs_index;
    if(m_is_air){
        // We are only interested in the mcs index of the air unit
        if(m_curr_mcs_index!=-1 && new_mcs_index!=m_curr_mcs_index){
            std::stringstream ss;
            ss<<"MCS index changed to "<<new_mcs_index;
            HUDLogMessagesModel::instance().add_message_info(ss.str().c_str());
        }
    }
    set_curr_mcs_index(new_mcs_index);
    set_curr_channel_mhz(msg.curr_tx_channel_mhz);
    // Some link backends publish 0 while no fresh radio metrics sample is
    // available. Zero means "unknown" here; do not replace the last valid
    // bandwidth or report an invalid configuration for every stats packet.
    if(msg.curr_tx_channel_w_mhz > 0){
        set_curr_channel_width_mhz(msg.curr_tx_channel_w_mhz);
        if(m_is_air){
            WBLinkSettingsHelper::instance().validate_and_set_air_channel_width_mhz(msg.curr_tx_channel_w_mhz);
        }else{
            WBLinkSettingsHelper::instance().validate_and_set_gnd_channel_width_mhz(msg.curr_tx_channel_w_mhz);
        }
    }
    if(!m_is_air){
        WBLinkSettingsHelper::instance().validate_and_set_gnd_channel_mhz(msg.curr_tx_channel_mhz);
    }
    set_curr_bitrate_kbits(msg.curr_rate_kbits);
    set_curr_n_rate_adjustments(msg.curr_n_rate_adjustments);
    set_tx_packets_per_second_and_bits_per_second(StringHelper::bitrate_and_pps_to_string(msg.curr_tx_bps,msg.curr_tx_pps).c_str());
    set_rx_packets_per_second_and_bits_per_second(StringHelper::bitrate_and_pps_to_string(msg.curr_rx_bps,msg.curr_rx_pps).c_str());
    const auto bitfield=parse_monitor_link_bitfield(msg.bitfield);
    set_wb_stbc_enabled(bitfield.stbc);
    set_wb_lpdc_enabled(bitfield.lpdc);
    set_wb_short_guard_enabled(bitfield.short_guard);
    set_curr_rx_last_packet_status_good(bitfield.curr_rx_last_packet_status_good);
    if (bitfield.artosyn_link_active) {
        set_artosyn_link_detected(true);
    }
    const bool artosyn_debug_stats_present = bitfield.artosyn_debug_stats_present;
    set_artosyn_debug_stats_available(artosyn_debug_stats_present);
    if (artosyn_debug_stats_present) {
        set_artosyn_link_detected(true);
        set_artosyn_rx_mcs(msg.dummy0);
        set_artosyn_tx_phy_rate_mbps(msg.dummy1);
        set_artosyn_rx_rate_kbits(msg.dummy2);
        // Artosyn uses dummy fields for link debug metrics, not pollution.
        set_wb_link_curr_foreign_pps(0);
    } else {
        set_artosyn_rx_mcs(-1);
        set_artosyn_tx_phy_rate_mbps(-1);
        set_artosyn_rx_rate_kbits(-1);
        set_wb_link_curr_foreign_pps(msg.dummy1);
    }

    // Feature: Warning if dBm falls below minimum threshold for current MCS index on packets that need to be received
    // We need to get the mcs index from the other system (aka from air if we are running on ground) since that's whats being injected
    const int mcs_index_other=m_is_air ? AOHDSystem::instanceGround().m_curr_mcs_index : AOHDSystem::instanceAir().m_curr_mcs_index;
    const int minimum_dbm=get_required_dbm_for_rate(m_curr_channel_width_mhz,mcs_index_other);
    const int curr_rx_dbm=m_current_rx_rssi;
    const auto dbm_remaining=curr_rx_dbm - minimum_dbm;
    //qDebug()<<"On "<<(m_is_air ? "AIR" : "GND" )<<" RX mcs:"<<mcs_index_other<<" RX rssi:"<<curr_rx_dbm<<" minumum dbm:"<<minimum_dbm<<" remaining dbm:"<<dbm_remaining;
    if(minimum_dbm !=0 && curr_rx_dbm>-127){
        if(dbm_remaining<=0){
            // warning
            set_dbm_too_low_warning(2);
        }else if(dbm_remaining<=2){
            // caution
            set_dbm_too_low_warning(1);
        }else{
            set_dbm_too_low_warning(0);
        }
    }else{
        set_dbm_too_low_warning(0);
    }
    set_wb_link_pollution_perc(msg.pollution_perc);
}

void AOHDSystem::process_x2(const RadioStatus::Telemetry &msg)
{
    //qDebug()<<"Got RadioStatus::Telemetry";
    set_curr_telemetry_rx_pps(Telemetryutil::pps_to_string(msg.curr_rx_pps));
    set_curr_telemetry_tx_pps(Telemetryutil::pps_to_string(msg.curr_tx_pps));
    set_curr_telemetry_rx_bps(Telemetryutil::bitrate_bps_to_qstring(msg.curr_rx_bps));
    set_curr_telemetry_tx_bps(Telemetryutil::bitrate_bps_to_qstring(msg.curr_tx_bps));
    set_tx_tele_packets_per_second_and_bits_per_second(StringHelper::bitrate_and_pps_to_string(msg.curr_tx_bps,msg.curr_tx_pps).c_str());
    set_rx_tele_packets_per_second_and_bits_per_second(StringHelper::bitrate_and_pps_to_string(msg.curr_rx_bps,msg.curr_rx_pps).c_str());
}

void AOHDSystem::process_x3(const RadioStatus::AirVideo &msg){
    //qDebug()<<"Got RadioStatus::AirVideo";
    if(!m_is_air){
        qDebug()<<"warning got AirVideo from ground";
        return;
    }
    // We use parts of this message ourself, but mostly, we just forward it to the right CameraStreamModel
    // (it is
    if(msg.link_index==0 || msg.link_index==1){
        auto& cam=CameraStreamModel::instance(msg.link_index);
        cam.update_AirVideo(msg);
    }
    // dirty
    if(msg.link_index!=0)return;
    if(x_last_dropped_packets<0){
        x_last_dropped_packets=msg.curr_dropped_frames;
    }else{
        const auto delta=msg.curr_dropped_frames-x_last_dropped_packets;
        x_last_dropped_packets=msg.curr_dropped_frames;
        if(delta>0){
            const auto elapsed_since_last=std::chrono::steady_clock::now()-m_last_tx_error_hud_message;
            if(elapsed_since_last>std::chrono::seconds(3)){
                //HUDLogMessagesModel::instance().add_message_warning("TX error (dropped packets)");
                m_last_tx_error_hud_message=std::chrono::steady_clock::now();
            }
            set_tx_is_currently_dropping_packets(true);
        }else{
            set_tx_is_currently_dropping_packets(false);
        }
    }
    set_thermal_protection_level(msg.dummy0);
}

void AOHDSystem::process_x4(const RadioStatus::GroundVideo &msg){
    //qDebug()<<"Got RadioStatus::GroundVideo";
    if(m_is_air){
         qDebug()<<"warning got GroundVideo from air";
         return;
    }
    if(msg.link_index==0 || msg.link_index==1){
        auto& cam=CameraStreamModel::instance(msg.link_index);
        cam.update_GroundVideo(msg);
    }
}

void AOHDSystem::process_sys_status1(const mavlink_openhd_sys_status1_t &msg)
{
    set_wifi_hotspot_state(msg.wifi_hotspot_state);
    set_wifi_hotspot_frequency(msg.wifi_hotspot_frequency);
    set_external_devices_count(msg.external_devices_count);
}

void AOHDSystem::autofech_params_if_apropriate()
{
    QSettings settings;
    const bool dev_disable_autofetch=settings.value("dev_disable_autofetch",false).toBool();
    if(dev_disable_autofetch)return;
    if(!m_is_air){
        // Ground - auto-fetch IF ;)
        if(m_link_operation==0){
            // Link is active
            if(!MavlinkSettingsModel::is_air_or_cam_param_busy()){
                // None of the air param set(s) are currently busy
                if(!MavlinkSettingsModel::instanceGround().has_params_fetched() && !MavlinkSettingsModel::instanceGround().is_x_busy()){
                    qDebug()<<"Init autofetch of groun param set";
                    // Ground has neither already fetched all params or is busy fetching already
                    MavlinkSettingsModel::instanceGround().ensure_parameters_available();
                }
            }
        }
    }else{
        // AIR - auto fetch IF ;)
        if(!MavlinkSettingsModel::instanceGround().is_x_busy()){
            // Ground is currently not fetching params
            const bool direct_air_tcp = MavlinkTelemetry::instance().is_direct_air_connection();
            if(m_curr_rx_last_packet_status_good || direct_air_tcp ||
               std::chrono::steady_clock::now() - m_wave_received < std::chrono::milliseconds(1250)){
                // Direct TCP reaches the air unit without a radio uplink.
                if(!MavlinkSettingsModel::is_air_or_cam_param_busy()){
                    // None of the (up to 3) air param set(s) are currently fetching params
                    if(!MavlinkSettingsModel::instanceAir().has_params_fetched()){
                        qDebug()<<"Init autofetch of air param set";
                        MavlinkSettingsModel::instanceAir().ensure_parameters_available();
                    }else if(!MavlinkSettingsModel::instanceAirCamera().has_params_fetched()){
                        qDebug()<<"Init autofetch of air camera1 param set";
                        MavlinkSettingsModel::instanceAirCamera().ensure_parameters_available();
                    }else if(!MavlinkSettingsModel::instanceAirCamera2().has_params_fetched()){
                        qDebug()<<"Init autofetch of air camera2 param set";
                        MavlinkSettingsModel::instanceAirCamera2().ensure_parameters_available();
                    }
                }
            }
        }
    }
}


void AOHDSystem::update_alive()
{
    update_radio_temperature();
    if(m_received_link_bitrate_update_ms < 0 ||
       QOpenHDMavlinkHelper::getTimeMilliseconds()-m_received_link_bitrate_update_ms > 4000) {
        set_received_link_bitrate_bps(-1);
        set_sent_link_bitrate_bps(-1);
        if (m_artosyn_link_detected) {
            set_artosyn_debug_stats_available(false);
            set_curr_rx_last_packet_status_good(false);
            set_curr_rx_packet_loss_perc(-1);
            set_curr_mcs_index(-1);
            set_curr_bitrate_kbits(-1);
            set_artosyn_rx_mcs(-1);
            set_artosyn_rx_rate_kbits(-1);
            set_artosyn_tx_phy_rate_mbps(-1);
        }
    }
    if (!m_wave_radio.isEmpty() &&
        std::chrono::steady_clock::now() - m_radio_received > std::chrono::milliseconds(2500)) {
        m_wave_radio.clear();
        emit wave_radio_changed();
    }
    if (m_wave_received != std::chrono::steady_clock::time_point{} &&
        std::chrono::steady_clock::now() - m_wave_received > std::chrono::milliseconds(1250))
        clear_wave();
    if(!m_link_usage.isEmpty()) {
        const auto now = QOpenHDMavlinkHelper::getTimeMilliseconds();
        bool changed = false;
        for(int i = m_link_usage.size() - 1; i >= 0; --i) {
            const int id = m_link_usage[i].toMap().value("id").toInt();
            if(now - m_link_usage_last_ms[id] > 3000) {
                if (m_is_air && id == 1 && !m_artosyn_link_detected) {
                    set_sent_link_bitrate_bps(-1);
                    for (int camera = 0; camera < 2; ++camera)
                        CameraStreamModel::instance(camera).update_link_bitrate(0);
                }
                m_link_usage.removeAt(i);
                m_link_usage_last_ms.erase(id);
                changed = true;
            }
        }
        if(changed) emit link_usage_changed();
    }
    // NOTE: Since we are really resourcefully with the link, we consider the system alive if any message coming from it has
    // come through, not only a heartbeat
    // AIR: Quite lossy, and r.n we send about 2 to 3 telemetry packets per second
    // GROUND: OpenHD (can) send a lot of data to QOpenHD, since there are no bw constraints
    const int64_t tmp=m_last_message_ms;
    if(tmp<=-1) {
        update_alive_status_with_hud_message(false);
        return;
    }
    const auto elapsed_ms=QOpenHDMavlinkHelper::getTimeMilliseconds()-m_last_message_ms;
    const bool alive=elapsed_ms < (m_is_air ? 3*1000 : 2*1000);
    update_alive_status_with_hud_message(alive);
}

int AOHDSystem::ethernet_speed_mbit() const
{
    for (const auto& item : m_link_usage) {
        const auto usage = item.toMap();
        if (usage.value("id").toInt() == 2)
            return usage.value("capacity_bps").toULongLong() / 1000000;
    }
    return 0;
}

void AOHDSystem::process_link_usage(const mavlink_data96_t& msg)
{
    const int id = msg.data[5];
    const int count = msg.data[6];
    if(id < 1 || id > 7 || count > 16 || msg.len < 16 + count * 5) return;
    quint32 cameraBps[2]{};
    QVariantList categories;
    for(int i = 0; i < count; ++i) {
        const int offset = 16 + i * 5;
        const int category = msg.data[offset];
        if (category == 1 || category == 2)
            cameraBps[category-1] = link_usage_u32(msg.data, offset+1);
        categories.append(QVariantMap{{"id", static_cast<int>(msg.data[offset])},
                                      {"bps", static_cast<qulonglong>(link_usage_u32(msg.data, offset + 1))}});
    }
    // OHLU reports payload rates at OpenHD's router, before radio coding.
    if (m_is_air && id == 1 && !m_artosyn_link_detected) {
        set_sent_link_bitrate_bps(link_usage_u32(msg.data, 8));
        m_received_link_bitrate_update_ms = QOpenHDMavlinkHelper::getTimeMilliseconds();
        for (int i = 0; i < 2; ++i)
            CameraStreamModel::instance(i).update_link_bitrate(
                cameraBps[i] <= INT_MAX ? int(cameraBps[i]) : 0);
    }
    QVariantMap usage{{"id", id},
                      {"total_bps", static_cast<qulonglong>(link_usage_u32(msg.data, 8))},
                      {"capacity_bps", static_cast<qulonglong>(link_usage_u32(msg.data, 12))},
                      {"categories", categories}};
    const int trailer = 16 + count * 5;
    const bool ethernetMetrics = id == 2 && msg.len >= trailer + 36 &&
            std::memcmp(msg.data + trailer, "ETH1", 4) == 0;
    const bool allocationMessage = msg.len >= trailer + 44 && std::memcmp(msg.data + trailer, "BWA1", 4) == 0;
    if (ethernetMetrics) {
        const char* fields[] = {"tx_bps", "rx_bps", "tx_pps", "rx_pps",
                                "rtt_us", "jitter_us", "probe_loss_permille", "send_errors"};
        for (int i = 0; i < 8; ++i) {
            const auto value = link_usage_u32(msg.data, trailer + 4 + i * 4);
            usage[fields[i]] = value == UINT32_MAX ? QVariant() : QVariant::fromValue<qulonglong>(value);
        }
        if (msg.len >= trailer + 40) {
            const auto duplex = link_usage_u32(msg.data, trailer + 36);
            usage["port_duplex"] = duplex <= 1 ? QVariant::fromValue(duplex) : QVariant();
        }
    }
    if (allocationMessage) {
        QVariantMap allocation;
        const char* names[] = {"capacity_kbits", "priority_kbits", "fixed_kbits", "safety_kbits", "pool_kbits", "fixed_measured_kbits"};
        for (int i = 0; i < 6; ++i) allocation[names[i]] = link_usage_u32(msg.data, trailer + 4 + i * 4);
        const auto flags = link_usage_u32(msg.data, trailer + 28);
        allocation["available"] = bool(flags & 1); allocation["overcommitted"] = bool(flags & 2);
        allocation["waiting"] = bool(flags & 4); allocation["enabled"] = bool(flags & 8);
        QVariantList streams;
        for (int i = 0; i < 2; ++i) {
            const int offset = trailer + 32 + i * 6;
            streams.append(QVariantMap{{"id", i}, {"active", bool(msg.data[offset] & 1)},
                {"controllable", bool(msg.data[offset] & 2)}, {"percent", int(msg.data[offset + 1])},
                {"budget_kbits", link_usage_u32(msg.data, offset + 2)}});
        }
        allocation["streams"] = streams;
        usage["allocation"] = allocation;
    }
    bool replaced = false;
    for(int i = 0; i < m_link_usage.size(); ++i) {
        if(m_link_usage[i].toMap().value("id").toInt() == id) {
            const auto previous = m_link_usage[i].toMap();
            // Ethernet metrics and allocation use independent DATA96 trailers.
            // Preserve the other half while the transport remains fresh.
            if (id == 2 && (ethernetMetrics || allocationMessage)) {
                for (const auto& key : {"allocation", "tx_bps", "rx_bps", "tx_pps", "rx_pps", "rtt_us", "jitter_us", "probe_loss_permille", "send_errors", "port_duplex"}) {
                    const bool complementary = ethernetMetrics ? QByteArray(key) == "allocation" : QByteArray(key) != "allocation";
                    if (complementary && !usage.contains(key) && previous.contains(key)) usage[key] = previous.value(key);
                }
            }
            m_link_usage[i] = usage;
            replaced = true;
            break;
        }
    }
    if(!replaced) m_link_usage.append(usage);
    m_link_usage_last_ms[id] = QOpenHDMavlinkHelper::getTimeMilliseconds();
    emit link_usage_changed();
}

void AOHDSystem::update_alive_status_with_hud_message(bool alive)
{
    if(!m_ground_details.isEmpty() && std::chrono::steady_clock::now()-m_ground_details_received > std::chrono::seconds(15))
        set_ground_details(QVariantMap());

    if(alive != m_is_alive){
        // message when state changes
        std::stringstream message;
        if(m_is_air){
            message << "Air unit ";
        }else{
            message << "Ground unit ";
        }
        if(alive){
            message << "connected";
            HUDLogMessagesModel::instance().add_message_info(message.str().c_str());
            //QOpenHD::instance().textToSpeech_sayMessage(message.str().c_str());
        }else{
            message << "disconnected";
            HUDLogMessagesModel::instance().add_message_warning(message.str().c_str());
        }
        if(!m_is_air){
            LogMessagesModel::instanceGround().add_message_debug("QOpenHD",message.str().c_str());
        }else{
            LogMessagesModel::instanceOHDAir().add_message_debug("QOpenHD",message.str().c_str());
        }
        if(alive){
            /*if(m_is_air && !MavlinkSettingsModel::instanceAir().has_params_fetched()){
                MavlinkSettingsModel::instanceAir().try_refetch_all_parameters_async();
            }
            if(m_is_air && !MavlinkSettingsModel::instanceAirCamera().has_params_fetched()){
                MavlinkSettingsModel::instanceAirCamera().try_refetch_all_parameters_async();
            }
            if(m_is_air && !MavlinkSettingsModel::instanceAirCamera2().has_params_fetched()){
                MavlinkSettingsModel::instanceAirCamera2().try_refetch_all_parameters_async();
            }
            if(!m_is_air && !MavlinkSettingsModel::instanceGround().has_params_fetched()){
                MavlinkSettingsModel::instanceGround().try_refetch_all_parameters_async();
            }*/
        }
        set_is_alive(alive);
        if(!alive){
            set_ground_details(QVariantMap());
            (m_is_air ? MavlinkSettingsModel::instanceAir() : MavlinkSettingsModel::instanceGround()).on_unit_gone();
        }
    }
}

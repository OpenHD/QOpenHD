#include "util/uisimulator.h"
#include <algorithm>

#include <QDateTime>
#include <QLoggingCategory>
#include <QRegularExpression>
Q_LOGGING_CATEGORY(mavlinkRoutingLog, "qopenhd.mavlink.unhandled.routing", QtWarningMsg)

#include "MavlinkTelemetry.h"
#include "logging/supportlogs.h"
#include "tutil/openhd_defines.hpp"
#include "adsb/adsbvehiclemanager.h"

#include "models/aohdsystem.h"
#include "models/camerastreammodel.h"
#include "videostreaming/vscommon/decodingstatistcs.h"
#include "models/fcmavlinksystem.h"

#include "settings/mavlinksettingsmodel.h"
#include "settings/mlrscontroller.h"
#include "tutil/qopenhdmavlinkhelper.hpp"

#include "action/fcmissionhandler.h"
#include "action/fcaction.h"
#include "action/impl/cmdsender.h"
#include "action/fcmsgintervalhandler.h"
#include "action/ohdaction.h"
#include "action/impl/xparam.h"
#include "util/qopenhd.h"

MavlinkTelemetry::MavlinkTelemetry(QObject *parent):QObject(parent)
{
    auto diagnostics = new QTimer(this);
    connect(diagnostics, &QTimer::timeout, this, [this] {
        if (!m_udp_connection) return;
        const auto& air = AOHDSystem::instanceAir();
        const auto& ground = AOHDSystem::instanceGround();
        qInfo() << "telemetry-model-v1 packets=" << m_tele_received_packets
                << "gui_delay_max_ms=" << m_diagnostic_max_delivery_ms
                << "ground_cards=" << m_diagnostic_card_messages[0]
                << "air_cards=" << m_diagnostic_card_messages[1]
                << "ground_alive=" << ground.is_alive() << "ground_rssi=" << ground.current_rx_rssi()
                << "ground_loss=" << ground.curr_rx_packet_loss_perc()
                << "ground_fec=" << ground.link_fragments_recovered()
                << "air_mcs=" << air.curr_mcs_index() << "air_width=" << air.curr_channel_width_mhz()
                << "air_parity=" << air.link_parity()
                << "air_bps=" << air.sent_link_bitrate_bps()
                << "video1_bps=" << CameraStreamModel::instance(0).curr_video_link_calculated_bitrate_bps()
                << "video2_bps=" << CameraStreamModel::instance(1).curr_video_link_calculated_bitrate_bps()
                << "ground_rx_drops=" << ground.wave_radio().value("rxDrops", -1).toLongLong()
                << "air_tx_busy=" << air.wave_radio().value("busy", -1).toLongLong()
                << "air_alive=" << air.is_alive() << "air_rssi=" << air.current_rx_rssi();
        m_diagnostic_max_delivery_ms = 0;
    });
    diagnostics->start(5000);

    // Native video can present without driving Qt Quick's animation timers.
    auto latencyClock = new QTimer(this);
    connect(latencyClock, &QTimer::timeout, this, [this] {
        const double now = QDateTime::currentMSecsSinceEpoch();
        set_video_latency_clock_ms(now);
        publish_ground_latency(now);
    });
    latencyClock->start(1000);
}

void MavlinkTelemetry::start()
{
    const auto generation = ++m_receive_generation;
    QSettings settings;
    int mavlink_connection_mode=settings.value("qopenhd_mavlink_connection_mode",0).toInt();
    if(mavlink_connection_mode<0 || mavlink_connection_mode>2)mavlink_connection_mode=0;
    m_connection_mode=mavlink_connection_mode;
    QString tcp_manual_ip=settings.value("qopenhd_mavlink_connection_manual_tcp_ip","192.168.178.36").toString();
    threadsafe_set_manual_tcp_ip(tcp_manual_ip.toStdString());
    auto cb_udp=[this, generation](mavlink_message_t msg){
        process_mavlink_message(msg, generation);
    };
    const auto udp_ip="0.0.0.0"; //"127.0.0.1"
    // OpenHD Ground sends to this client port; replies use the discovered sender.
    m_udp_connection=std::make_unique<UDPConnection>(udp_ip,OHD_GROUND_CLIENT_UDP_PORT_OUT,cb_udp);
    m_udp_connection->start_looping();
    m_lan_platform_discovery = std::make_unique<LanPlatformDiscovery>(
        [this](const QVariantList& platforms) { set_lan_platforms(platforms); },
        [this](const QVariantList& stations) { set_ground_latency_stations(stations); });
    auto cb_tcp=[this, generation](mavlink_message_t msg){
        process_mavlink_message(msg, generation);
    };
    const std::string IP_OPENHD_WIFI_HOTSPOT="192.168.3.1";
    const std::string IP_OPENHD_ETHERNET_HOTSPOT="192.168.2.1";
    m_tcp_connection_wifi_hs=std::make_unique<TCPConnection>(cb_tcp,IP_OPENHD_WIFI_HOTSPOT,OHD_GROUND_SERVER_TCP_PORT,1);
    m_tcp_connection_eth_hs=std::make_unique<TCPConnection>(cb_tcp,IP_OPENHD_ETHERNET_HOTSPOT,OHD_GROUND_SERVER_TCP_PORT,2);
    m_tcp_connection_custom=std::make_unique<TCPConnection>(cb_tcp,tcp_manual_ip.toStdString(),OHD_GROUND_SERVER_TCP_PORT,3);
    m_heartbeat_thread_run=true;
    m_heartbeat_thread=std::make_unique<std::thread>(&MavlinkTelemetry::send_heartbeat_loop,this);
}

namespace {
double averageTimingMs(const QString& text)
{
    static const QRegularExpression average(
        QStringLiteral(R"((?:avg\s*[:=]?\s*|^\s*)(\d+(?:[.,]\d+)?)\s*(ns|us|µs|μs|ms|s)\b)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto match = average.match(text);
    if (!match.hasMatch()) return -1;

    const auto value = match.captured(1).replace(',', '.').toDouble();
    const auto unit = match.captured(2).toLower();
    if (unit == QStringLiteral("ns")) return value / 1000000;
    if (unit == QStringLiteral("s")) return value * 1000;
    if (unit == QStringLiteral("ms")) return value;
    return value / 1000;
}
}

void MavlinkTelemetry::publish_ground_latency(double now)
{
    if (!m_lan_platform_discovery || !m_udp_connection || UiSimulator::isActive() ||
        QOpenHD::instance().debugMenuPreview() || !AOHDSystem::instanceGround().is_alive() ||
        !m_udp_connection->has_local_peer()) {
        return;
    }

    const int cameraIndex = QSettings().value("qopenhd_switch_primary_secondary", false).toBool() ? 1 : 0;
    const auto& camera = CameraStreamModel::instance(cameraIndex);
    const auto& decoder = DecodingStatistcs::instance();
    const auto fresh = [now](double sample) { return sample > 0 && now - sample < 3500; };
    const auto toMs = [](int microseconds) { return microseconds >= 0 ? microseconds / 1000.0 : -1.0; };

    const bool airSeen = camera.air_latency_sample_ms() > 0;
    const double capture = airSeen ? toMs(camera.air_capture_avg_us()) : -1.0;
    const double encode = airSeen ? toMs(camera.air_encode_avg_us()) : -1.0;
    const double tx = camera.air_fec_sample_ms() > 0 ? toMs(camera.tx_handoff_avg_us()) : -1.0;
    const double encoderHandoff = airSeen ? toMs(camera.air_handoff_avg_us()) : -1.0;
    const double estimatedHandoff = encode >= 0 && tx >= encode ? tx - encode : -1.0;
    const double link = toMs(camera.wb_video_latency_us());
    const double combinedTx = encode < 0 && link < 0 ? tx : -1.0;
    // The transport measurement already includes the TX queue and FEC.
    const double handoff = link >= 0 ? encoderHandoff :
        (combinedTx >= 0 ? -1.0 : std::max(encoderHandoff, estimatedHandoff));

    const double fec = camera.ground_fec_sample_ms() > 0 ?
        averageTimingMs(camera.curr_fec_decode_time_avg_min_max()) : -1.0;
    const bool videoSeen = decoder.rtp_picture_sample_ms() > 0 || decoder.video_timing_sample_ms() > 0;
    const double parse = videoSeen ? averageTimingMs(decoder.parse_and_enqueue_time()) : -1.0;
    const double decode = videoSeen ? averageTimingMs(decoder.decode_time()) : -1.0;
    const double render = videoSeen ? averageTimingMs(decoder.render_queue_and_upload_time()) : -1.0;
    const double combinedDecode = videoSeen && (decode < 0 || render < 0) ?
        averageTimingMs(decoder.decode_and_render_time()) : -1.0;

    const bool airHeld = !AOHDSystem::instanceAir().is_alive() ||
                         (airSeen && !fresh(camera.air_latency_sample_ms())) ||
                         (tx >= 0 && !fresh(camera.air_fec_sample_ms()));
    const double videoSample = decoder.video_timing_sample_ms() > 0 ?
        decoder.video_timing_sample_ms() : decoder.rtp_picture_sample_ms();
    const bool groundHeld = (fec >= 0 && !fresh(camera.ground_fec_sample_ms())) ||
                           (videoSeen && !fresh(videoSample));
    const bool estimated = link < 0 && handoff >= 0 && estimatedHandoff > encoderHandoff;
    const bool linkHeld = link >= 0 && !fresh(camera.wb_video_latency_sample_ms());
    const int flags = (airHeld ? 1 : 0) | (groundHeld ? 2 : 0) | (estimated ? 4 : 0) |
                      (linkHeld ? 8 : 0) |
                      (camera.air_capture_from_frame_start() ? 16 : 0);
    // Keep the stage order in sync with VideoLatencyMetrics.qml.
    m_lan_platform_discovery->sendGroundLatency({
        cameraIndex + 1, flags, capture, encode, handoff, combinedTx, fec, parse,
        combinedDecode >= 0 ? -1.0 : decode, combinedDecode >= 0 ? -1.0 : render,
        combinedDecode, link, toMs(camera.wb_video_clock_uncertainty_us()), -1, -1
    });
}

void MavlinkTelemetry::terminate()
{
    ++m_receive_generation; // Discard deliveries queued by a retired connection.
    m_lan_platform_discovery.reset();
    set_lan_platforms({});
    set_ground_latency_stations({});
    // first stop any incoming telemetry
    if(m_heartbeat_thread){
        m_heartbeat_thread_run=false;
        m_heartbeat_thread->join();
        m_heartbeat_thread=nullptr;
    }
    // Cleanup those 2 threads
    CmdSender::instance().terminate();
    XParam::instance().terminate();
    m_udp_connection=nullptr;
    m_tcp_connection_wifi_hs=nullptr;
    m_tcp_connection_eth_hs=nullptr;
    m_tcp_connection_custom=nullptr;
    qDebug()<<"MavlinkTelemetry::stopped";
}

MavlinkTelemetry::~MavlinkTelemetry()
{
    qDebug()<<"MavlinkTelemetry::~() begin";
    terminate();
    qDebug()<<"MavlinkTelemetry::~() end";
}

MavlinkTelemetry &MavlinkTelemetry::instance()
{
    static MavlinkTelemetry instance{};
    return instance;
}

bool MavlinkTelemetry::has_active_tcp_connection() const
{
    // Match sendMessage(): an active UDP connection takes precedence.
    if (m_udp_connection && m_udp_connection->threadsafe_is_alive()) return false;
    return (m_tcp_connection_wifi_hs && m_tcp_connection_wifi_hs->threadsafe_is_alive()) ||
           (m_tcp_connection_eth_hs && m_tcp_connection_eth_hs->threadsafe_is_alive()) ||
           (m_tcp_connection_custom && m_tcp_connection_custom->threadsafe_is_alive());
}

bool MavlinkTelemetry::is_direct_air_connection() const
{
    return AOHDSystem::instanceAir().is_alive() &&
           !AOHDSystem::instanceGround().is_alive() &&
           has_active_tcp_connection();
}

bool MavlinkTelemetry::sendMessage(mavlink_message_t msg){
    if (UiSimulator::isActive()) return false; // Never transmit simulator actions.
    const auto sys_id=QOpenHDMavlinkHelper::get_own_sys_id();
    const auto comp_id=QOpenHDMavlinkHelper::get_own_comp_id();
    if(msg.sysid!=sys_id){
        // probably a programming error, the message was not packed with the right sys id
        qDebug()<<"WARN Sending message with sys id:"<<msg.sysid<<" instead of"<<sys_id;
    }
    if (msg.compid != comp_id && !(msg.msgid == MAVLINK_MSG_ID_FILE_TRANSFER_PROTOCOL &&
                                  msg.compid == SupportLogs::ClientComponent)) {
        // probably a programming error, the message was not packed with the right comp id
        qDebug()<<"WARN Sending message with comp id:"<<msg.compid<<" instead of"<<comp_id;
    }
    // Prefer udp
    if(m_udp_connection && m_udp_connection->threadsafe_is_alive()){
        m_udp_connection->send_message(msg);
        return true;
    }else{
        if(m_tcp_connection_wifi_hs && m_tcp_connection_wifi_hs->threadsafe_is_alive()){
            m_tcp_connection_wifi_hs->send_message(msg);
        }else if(m_tcp_connection_eth_hs && m_tcp_connection_eth_hs->threadsafe_is_alive()){
            m_tcp_connection_eth_hs->send_message(msg);
        }else if(m_tcp_connection_custom && m_tcp_connection_custom->threadsafe_is_alive()){
            m_tcp_connection_custom->send_message(msg);
        }else{
            qDebug()<<"No connection currently alive";
        }
        return true;
    }
    return false;
}

static int get_message_size(const mavlink_message_t& msg){
    return sizeof(msg);
}

void MavlinkTelemetry::process_mavlink_message(const mavlink_message_t& msg, uint64_t generation,
                                             int64_t received_us)
{
    // Preserve endpoint delivery time across the GUI queue. In particular,
    // TIMESYNC diagnostics must distinguish transport RTT from UI scheduling.
    if (received_us == 0) received_us = QOpenHDMavlinkHelper::getTimeMicroseconds();
    if (generation != m_receive_generation.load()) return;
    // Publish immediately through the event loop, without an update timer or
    // rate limit. All QML-visible receive state belongs to this (GUI) thread.
    if (QThread::currentThread() != thread()) {
        const auto queued = std::chrono::steady_clock::now();
        QMetaObject::invokeMethod(this, [this, msg, generation, queued, received_us] {
            if (generation != m_receive_generation.load()) return;
            m_diagnostic_max_delivery_ms = std::max<int64_t>(m_diagnostic_max_delivery_ms,
                std::chrono::duration_cast<std::chrono::milliseconds>(
                    std::chrono::steady_clock::now() - queued).count());
            process_mavlink_message(msg, generation, received_us);
        }, Qt::QueuedConnection);
        return;
    }
    // ADS-B may originate from either OpenHD unit or from the FC. Consume it
    // before the normal system-id routing so every source reaches one model.
    if (msg.msgid == MAVLINK_MSG_ID_ADSB_VEHICLE) {
        mavlink_adsb_vehicle_t vehicle{};
        mavlink_msg_adsb_vehicle_decode(&msg, &vehicle);
        ADSBVehicleManager::instance()->processMavlinkVehicle(vehicle);
        return;
    }
    auto &statsModel = MavlinkMessageStatsModel::instance();
    if (statsModel.enabled()) {
        statsModel.record_message(msg);
    }
    // The message might come from udp or tcp endpoint - make sure there are no weird races
    // from 2 threads providing telemetry data (which is an edge case, normally, there is only one
    // connection feeding us data
    std::lock_guard<std::mutex> lock(m_udp_or_tcp_mavlink_message_mutex);
    m_tele_received_packets++;
    m_tele_received_bytes+=get_message_size(msg);
    set_telemetry_pps_in(m_tele_pps_in.get_last_or_recalculate(m_tele_received_packets));
    set_telemetry_bps_in(m_tele_bitrate_in.get_last_or_recalculate(m_tele_received_bytes));
    //qDebug()<<"MavlinkTelemetry::onProcessMavlinkMessage"<<msg.msgid;
    const int source_sysid=msg.sysid;
    const int source_compid=msg.compid;
    if (msg.msgid == MAVLINK_MSG_ID_FILE_TRANSFER_PROTOCOL &&
        (source_sysid == OHD_SYS_ID_AIR || source_sysid == OHD_SYS_ID_GROUND) &&
        source_compid == MAV_COMP_ID_ONBOARD_COMPUTER) {
        mavlink_file_transfer_protocol_t ftp{};
        mavlink_msg_file_transfer_protocol_decode(&msg, &ftp);
        if (ftp.target_component == SupportLogs::ClientComponent) {
            emit supportLogPacket(source_sysid, ftp.target_system, QByteArray(reinterpret_cast<const char*>(ftp.payload),
                                                           sizeof(ftp.payload)));
            return;
        }
    }
    if (msg.msgid == MAVLINK_MSG_ID_DATA96 && msg.compid == MAV_COMP_ID_ONBOARD_COMPUTER &&
        (source_sysid == OHD_SYS_ID_GROUND || source_sysid == OHD_SYS_ID_AIR)) {
        mavlink_data96_t status{};
        mavlink_msg_data96_decode(&msg, &status);
        if ((status.type == 0x57 && ((source_sysid == OHD_SYS_ID_GROUND && status.len == 56 && !memcmp(status.data,"WVR1",4)) ||
                                    (source_sysid == OHD_SYS_ID_AIR && status.len == 12 && !memcmp(status.data,"WVT1",4)))) ||
            (status.type == 0x41 && status.len == 96 && !memcmp(status.data,"OHL1",4)))
            ++m_diagnostic_card_messages[source_sysid == OHD_SYS_ID_AIR ? 1 : 0];
    }
    // mLRS is its own MAVLink system, not a flight controller. Consume its
    // radio component before the generic FC discovery/routing below.
    if (MLRSController::instance().process_message(msg)) {
        return;
    }
    if(source_sysid ==OHD_SYS_ID_AIR){
        //qDebug()<<"Found OHD AIR station";
        MavlinkSettingsModel::instanceAir().set_ready();
        MavlinkSettingsModel::instanceAirCamera().set_ready();
        MavlinkSettingsModel::instanceAirCamera2().set_ready();
    }else if(source_sysid==OHD_SYS_ID_GROUND){
        //qDebug()<<"Found OHD Ground station";
        MavlinkSettingsModel::instanceGround().set_ready();
    }else{
        //qDebug()<<"MavlinkTelemetry::XonProcessMavlinkMessage"<<msg.msgid<<"compid:"<<source_compid<<" source_sysid:"<<source_sysid;
        bool fc_heartbeat = false;
        if (msg.msgid == MAVLINK_MSG_ID_HEARTBEAT) {
            mavlink_heartbeat_t hb{};
            mavlink_msg_heartbeat_decode(&msg, &hb);
            fc_heartbeat = hb.autopilot != MAV_AUTOPILOT_INVALID && hb.type != MAV_TYPE_GCS &&
                hb.type != MAV_TYPE_ONBOARD_CONTROLLER && hb.type != MAV_TYPE_CAMERA &&
                hb.type != MAV_TYPE_GIMBAL && hb.type != MAV_TYPE_ANTENNA_TRACKER;
        }
        if (fc_heartbeat && (!m_fc_found || !FCMavlinkSystem::instance().telemetry_active())) {
            // Discover only from vehicle heartbeats, never companion/GCS traffic.
            if(source_compid==MAV_COMP_ID_AUTOPILOT1){
                FCMavlinkSystem::instance().set_system_id(source_sysid, source_compid);
                m_fc_sys_id=source_sysid;
                m_fc_comp_id=source_compid;
                m_fc_found=true;
            }
            else if(source_sysid==0){
                qDebug()<<"Found betaflight FC:"<<source_sysid;
                FCMavlinkSystem::instance().set_system_id(source_sysid, source_compid);
                m_fc_sys_id=source_sysid;
                m_fc_comp_id=source_compid;
                m_fc_found=true;
            }else if(source_compid==MAV_COMP_ID_SYSTEM_CONTROL && source_sysid==1){
                // Aparently INAV uses a weird comp id & sys id 1
                qDebug()<<"Found INAV FC:"<<source_sysid;
                FCMavlinkSystem::instance().set_system_id(source_sysid, source_compid);
                m_fc_sys_id=source_sysid;
                m_fc_comp_id=source_compid;
                m_fc_found=true;
            }
            else
            {
                qDebug()<<"Got weird system:"<<source_sysid;
            }
        }

    }
    //if(pause_telemetry==true){
    //    return;
    //}
    // We use timesync to ping the OpenHD systems and the FC ourselves.
    if(msg.msgid==MAVLINK_MSG_ID_TIMESYNC){
        process_message_timesync(msg, received_us);
        return;
    }
    auto& fc = FCMavlinkSystem::instance();
    const auto previous_identity = fc.firmware_identity();
    const bool firmware_status = fc.process_firmware_status(msg);
    if (firmware_status) {
        // Air's configured UART can establish an FC endpoint even when its
        // heartbeat stream is disabled. Reuse the same FC routing/model state.
        const auto identity = fc.firmware_identity();
        if (identity.value("sys", -1).toInt() >= 0 && identity.value("comp", -1).toInt() >= 0) {
            m_fc_sys_id = identity.value("sys").toInt();
            m_fc_comp_id = identity.value("comp").toInt();
            m_fc_found = true;
        }
        const auto firmware = identity.value("type").toInt();
        if ((firmware == 1 || firmware == 2) &&
            (identity.value("gen") != previous_identity.value("gen") ||
             identity.value("sys") != previous_identity.value("sys") ||
             identity.value("comp") != previous_identity.value("comp") ||
             identity.value("type") != previous_identity.value("type"))) {
            // Message intervals are runtime settings and are lost on FC reboot.
            FCMsgIntervalHandler::instance().restart();
        }
        FCAction::instance().request_battery_capacity_if_needed();
        // These are also registered parameters. Let XParam account for their
        // indexes during a list fetch before consuming unsolicited updates.
    }
    if (FCMavlinkSystem::instance().observe_remote_id(msg)) {
        FCAction::instance().request_remote_id_parameters_if_needed(msg.sysid, msg.compid);
    }
    if(CmdSender::instance().process_message(msg)){
        // Consumed, no further processing needed
        return;
    }
    if(OHDAction::instance().process_message(msg)){
        return;
    }
    if(XParam::instance().process_message(msg)){
        // Consumed, no further processing needed
        return;
    }
    if (firmware_status) return;
    // Other than ping, we seperate by sys ID's - there are up to 3 Systems - The OpenHD air unit, the OpenHD ground unit and the FC connected to the OHD air unit.
    // The systems then (optionally) can seperate by components, but r.n this is not needed.
    if(msg.sysid==OHD_SYS_ID_AIR){
        // msg was produced by the OHD air unit
        process_broadcast_message_openhd_air(msg);
        return;
    } else if(msg.sysid==OHD_SYS_ID_GROUND){
        // msg was produced by the OHD ground unit
        process_broadcast_message_openhd_gnd(msg);
        return;
    }else {
        // msg was neither produced by the OHD air nor ground unit, so almost 100% from the FC
        const auto fc_sys_id=FCMavlinkSystem::instance().get_fc_sys_id();
        if(fc_sys_id.has_value()){
            if(msg.sysid==fc_sys_id.value() && msg.compid==m_fc_comp_id){
               process_broadcast_message_fc(msg);
               const auto firmware = FCMavlinkSystem::instance().firmware_identity().value("type").toInt();
               // Do not flood INAV/BF/unknown FCs with unsupported rate/mission
               // requests while their normal telemetry is already arriving.
               if (firmware == 1 || firmware == 2) {
                   FCMsgIntervalHandler::instance().opt_send_messages();
                   FCMissionHandler::instance().opt_send_messages();
               }
            }else{
                qCDebug(mavlinkRoutingLog)<<"Ignoring MAVLink traffic from another system "<<QOpenHDMavlinkHelper::debug_mavlink_message(msg);
            }
        }else{
            // we don't know the FC sys id yet.
            qCDebug(mavlinkRoutingLog)<<"MAVLink traffic before FC discovery "<<QOpenHDMavlinkHelper::debug_mavlink_message(msg);
        }
    }
}

void MavlinkTelemetry::process_broadcast_message_openhd_air(const mavlink_message_t &msg)
{
    if(AOHDSystem::instanceAir().process_message(msg)){
        // OHD specific message comsumed
    }else{
        //qDebug()<<"MavlinkTelemetry received unmatched message from OHD Air unit "<<QOpenHDMavlinkHelper::debug_mavlink_message(msg);
    }
}

void MavlinkTelemetry::process_broadcast_message_openhd_gnd(const mavlink_message_t &msg)
{
    // msg was produced by the OHD ground unit
    if(AOHDSystem::instanceGround().process_message(msg)){
        // OHD specific message consumed
    }else{
        //qDebug()<<"MavlinkTelemetry received unmatched message from OHD ground unit "<<QOpenHDMavlinkHelper::debug_mavlink_message(msg);
    }
}

void MavlinkTelemetry::process_broadcast_message_fc(const mavlink_message_t &msg)
{
    if(FCAction::instance().process_message(msg)){
        return;
    }
    if(FCMissionHandler::instance().process_message(msg)){
        return; // No further processing needed;
    }
    if(FCMavlinkSystem::instance().process_message(msg)){
        return;
    }
    qCDebug(mavlinkRoutingLog)<<"Unhandled FC MAVLink message:"<<QOpenHDMavlinkHelper::debug_mavlink_message(msg);
}

void MavlinkTelemetry::process_message_timesync(const mavlink_message_t &msg, int64_t received_us)
{
    mavlink_timesync_t timesync;
    mavlink_msg_timesync_decode(&msg,&timesync);
    if(timesync.tc1==0){
        // someone (most likely the FC) wants to timesync with us, but we ignore it to save uplink bandwidth.
        return;
    }
    if(timesync.ts1==m_last_timesync_out_us){
        qDebug()<<"Got timesync response with we:"<<m_last_timesync_out_us<<" msg tc1:"<<timesync.tc1<<" ts1:"<<timesync.ts1;
        const auto processed_us=QOpenHDMavlinkHelper::getTimeMicroseconds();
        const auto delta=processed_us-timesync.ts1;
        // Keep the Status value end-to-end, and log the breakdown for each
        // actual reply rather than attributing GUI queue time to the radio.
        qInfo() << "telemetry-ping-v1 sys=" << msg.sysid
                << "endpoint_rtt_us=" << received_us - timesync.ts1
                << "gui_delay_us=" << processed_us - received_us
                << "displayed_rtt_us=" << delta;
        const auto delta_readable=QOpenHDMavlinkHelper::time_microseconds_readable(delta);
        if(msg.sysid==OHD_SYS_ID_AIR){
            AOHDSystem::instanceAir().set_last_ping_result_openhd(delta_readable.c_str());
        }else if(msg.sysid==OHD_SYS_ID_GROUND){
            AOHDSystem::instanceGround().set_last_ping_result_openhd(delta_readable.c_str());
        }else{
            qDebug()<<"Got ping from fc";
            // almost 100% from flight controller
            FCMavlinkSystem::instance().set_last_ping_result_flight_ctrl(delta_readable.c_str());
        }
    }else{
        qDebug()<<"Got timesync but it doesn't match: we:"<<m_last_timesync_out_us<<" msg tc1:"<<timesync.tc1<<" ts1:"<<timesync.ts1;
    }
}


void MavlinkTelemetry::ping_all_systems()
{
    mavlink_message_t msg;
    mavlink_timesync_t timesync{};
    timesync.tc1=0;
    // Ardupilot seems to use us
    m_last_timesync_out_us=QOpenHDMavlinkHelper::getTimeMicroseconds();
    timesync.ts1=m_last_timesync_out_us;
    mavlink_msg_timesync_encode(QOpenHDMavlinkHelper::get_own_sys_id(),QOpenHDMavlinkHelper::get_own_comp_id(),&msg,&timesync);
    sendMessage(msg);
}

MavlinkTelemetry::FCMavId MavlinkTelemetry::get_fc_mav_id()
{
    if(m_fc_found){
        return {m_fc_sys_id.load(),m_fc_comp_id.load()};
    }
    return {1,MAV_COMP_ID_AUTOPILOT1};
}

void MavlinkTelemetry::re_apply_rates()
{
    FCMsgIntervalHandler::instance().restart();
    // A manual retry must also start when the FC is currently silent.
    FCMsgIntervalHandler::instance().opt_send_messages();
}

void MavlinkTelemetry::change_telemetry_connection_mode(int mavlink_connection_mode)
{
    if(mavlink_connection_mode<0 || mavlink_connection_mode>2)mavlink_connection_mode=0;
    m_connection_mode=mavlink_connection_mode;
}

void MavlinkTelemetry::change_manual_tcp_ip(QString ip)
{
    threadsafe_set_manual_tcp_ip(ip.toStdString());
}

void MavlinkTelemetry::send_heartbeat_loop()
{
    while(m_heartbeat_thread_run){
        //qDebug()<<"send_heartbeat_loop";
        std::this_thread::sleep_for(std::chrono::milliseconds(1000));
        perform_connection_management();
    }
    /*mavlink_message_t msg;
    mavlink_heartbeat_t heartbeat{};
    heartbeat.type=MAV_TYPE_GCS;
    heartbeat.autopilot=MAV_AUTOPILOT_INVALID;
    while(m_heartbeat_thread_run){
        std::this_thread::sleep_for(std::chrono::milliseconds(500));
        mavlink_msg_heartbeat_encode(QOpenHDMavlinkHelper::get_own_sys_id(),QOpenHDMavlinkHelper::get_own_comp_id(),&msg,&heartbeat);
        sendMessage(msg);
    }*/
}

void MavlinkTelemetry::publish_connection_status(QString status)
{
    if (QThread::currentThread() != thread()) {
        const auto generation = m_receive_generation.load();
        QMetaObject::invokeMethod(this, [this, status, generation] {
            if (generation == m_receive_generation.load()) set_telemetry_connection_status(status);
        }, Qt::QueuedConnection);
        return;
    }
    set_telemetry_connection_status(status);
}

void MavlinkTelemetry::perform_connection_management()
{
    const int mavlink_connection_mode=m_connection_mode;
    if(mavlink_connection_mode==0){
         // AUTO
        if(is_localhost_only_usage()){
            // If we are running on the same system openhd core (ground) is running on we don't need any tcp
            m_tcp_connection_custom->stop_looping_if();
            m_tcp_connection_eth_hs->stop_looping_if();
            m_tcp_connection_wifi_hs->stop_looping_if();
            if(!m_udp_connection->is_looping()){
                m_udp_connection->start_looping();
            }
            const bool connected=m_udp_connection->threadsafe_is_alive();
            std::string status_text;
            if(connected){
                status_text="AUTO-CONNECTED(UDP,LOCALHOST,LOCAL ONLY)";
            }else{
                status_text="AUTO-DISCONNECTED(LOCAL ONLY) OPENHD CORE RUNNING ?";
            }
             publish_connection_status(status_text.c_str());
        }else{
            // We have to account for all the cases the user might connect this device to his ground station
            m_tcp_connection_custom->stop_looping_if();
            if(!m_udp_connection->is_looping()){
                m_udp_connection->start_looping();
            }
            // Prefer UDP if possible
            if(m_udp_connection->threadsafe_is_alive()){
                publish_connection_status("AUTO-CONNECTED(UDP,LOCALHOST)");
                m_tcp_connection_wifi_hs->stop_looping_if();
                m_tcp_connection_eth_hs->stop_looping_if();
            }else{
                if(!m_tcp_connection_wifi_hs->is_looping()){
                    m_tcp_connection_wifi_hs->start_looping();
                }
                if(!m_tcp_connection_eth_hs->is_looping()){
                    m_tcp_connection_eth_hs->start_looping();
                }
                if(m_tcp_connection_wifi_hs->threadsafe_is_alive()){
                    publish_connection_status("AUTO-CONNECTED(TCP,WIFI HS)");
                }else if(m_tcp_connection_eth_hs->threadsafe_is_alive()){
                    publish_connection_status("AUTO-CONNECTED(TCP,ETHERNET HS)");
                }else{
                    publish_connection_status("AUTO-NOT CONNECTED");
                }
            }
        }
    }else if(mavlink_connection_mode==1){
        // Explicit UDP
        m_tcp_connection_wifi_hs->stop_looping_if();
        m_tcp_connection_eth_hs->stop_looping_if();
        m_tcp_connection_custom->stop_looping_if();
        if(!m_udp_connection->is_looping()){
            m_udp_connection->start_looping();
        }
        std::stringstream ss;
        ss<<"MANUAL UDP-"<<(m_udp_connection->threadsafe_is_alive() ? "ALIVE" : "NO DATA");
        publish_connection_status(ss.str().c_str());
    }else if(mavlink_connection_mode==2){
        // Explicit TCP
        // Stop all the stuff from auto
        m_tcp_connection_wifi_hs->stop_looping_if();
        m_tcp_connection_eth_hs->stop_looping_if();
        m_udp_connection->stop_looping_if();
        const std::string user_ip=threadsafe_get_manual_tcp_ip();
        const int user_port=OHD_GROUND_SERVER_TCP_PORT;
        if(m_tcp_connection_custom->m_remote_ip!=user_ip || m_tcp_connection_custom->m_remote_port!=user_port){
            m_tcp_connection_custom->stop_looping_if();
            m_tcp_connection_custom->set_remote(user_ip,user_port);
        }
        if(!m_tcp_connection_custom->is_looping()){
            m_tcp_connection_custom->start_looping();
        }
        std::stringstream ss;
        ss<<"MANUAL TCP - ";
        if(m_tcp_connection_custom->threadsafe_is_alive()){
            ss<<"CONNECTED "<<"["<<user_ip<<"]";
        }else{
            ss<<"NOT CONNECTED ["<<user_ip<<"]";
        }
        publish_connection_status(ss.str().c_str());
    }else{
        publish_connection_status("UNKNOWN CONNECTION MODE");
    }
}

void MavlinkTelemetry::threadsafe_set_manual_tcp_ip(std::string ip)
{
    std::lock_guard<std::mutex> lock(m_connection_manual_tcp_ip_mutex);
    m_connction_manual_tcp_ip=ip;
}

std::string MavlinkTelemetry::threadsafe_get_manual_tcp_ip()
{
    std::lock_guard<std::mutex> lock(m_connection_manual_tcp_ip_mutex);
    return m_connction_manual_tcp_ip;
}

bool MavlinkTelemetry::is_localhost_only_usage()
{
    if(QOpenHD::instance().is_android() || QOpenHD::instance().is_mac() || QOpenHD::instance().is_windows()){
        // OpenHD core not running on the same device
        return false;
    }
    // OpenHD core running on the same device
    return true;
}

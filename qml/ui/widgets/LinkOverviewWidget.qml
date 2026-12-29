import "WaveHud.js" as WaveHud
import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import QtQuick.Shapes 1.12
import "LinkQuality.js" as Quality

import OpenHD 1.0

BaseWidget {
    id: linkOverviewWidget
    width: 320
    height: 60

    visible: settings.show_link_overview_widget && settings.show_widgets

    widgetPreviewContent: widgetInner
    widgetIdentifier: "link_overview_widget"
    bw_verbose_name: qsTr("LINK OVERVIEW")

    defaultAlignment: 0
    defaultXOffset: 0
    defaultYOffset: 0
    defaultHCenter: false
    defaultVCenter: false
    widgetActionWidth: 320

    hasWidgetDetail: true
    hasWidgetAction: true

    bw_scale_identifier: "link_overview_widget_scale"
    bw_background_color_identifier: "link_overview_widget_bg_color"
    bw_opacity_identifier: "link_overview_widget_opacity"

    property int m_curr_mcs_index: waveLive ? (waveSample.mcs === undefined ? -1 : waveSample.mcs) : use_artosyn_quality && _ohdSystemGround.artosyn_debug_stats_available && _ohdSystemGround.artosyn_rx_mcs >= 0
                                   ? _ohdSystemGround.artosyn_rx_mcs : previewTelemetry("_ohdSystemAir", "curr_mcs_index", _ohdSystemAir.curr_mcs_index)
    property int m_channel_width_mhz: waveLive ? (waveSample.width || 0) : use_artosyn_quality && _ohdSystemAir.curr_channel_width_mhz <= 0
                                      ? _ohdSystemGround.curr_channel_width_mhz : previewTelemetry("_ohdSystemAir", "curr_channel_width_mhz", _ohdSystemAir.curr_channel_width_mhz)
    readonly property bool artVideo: downlinkLive && _ohdSystemGround.received_link_bitrate_bps > 64000
    readonly property int artScore: Quality.artLink(artVideo, m_curr_mcs_index, m_channel_width_mhz, m_packet_loss_perc)
    readonly property color artColor: artScore < 0 ? "#a5b3bf" : artScore < 38 ? "#ff5454" : artScore < 63 ? "#ffbe38" : "#51ed92"
    readonly property string artRating: !downlinkLive ? qsTr("No link") : !artVideo ? qsTr("No video") :
        artScore < 0 ? qsTr("Unknown") : artScore < 38 ? qsTr("Weak") : artScore < 63 ? qsTr("Fair") : qsTr("Good")
    property real m_best_snr_db: get_best_snr_db()
    property int m_snr_value: get_quality_percent_value()
    property int snr_min_db: settings.link_snr_min_db
    property int snr_max_db: settings.link_snr_max_db
    property int m_tx_temperature_state: previewTelemetry("_ohdSystemAir", "radio_temperature_state", _ohdSystemAir.radio_temperature_state)
    property string m_tx_temperature_text: _ohdSystemAir.is_alive ? previewTelemetry("_ohdSystemAir", "radio_temperature_display_text", _ohdSystemAir.radio_temperature_display_text) : "N/A"
    property int m_rx_temperature_state: previewTelemetry("_ohdSystemGround", "radio_temperature_state", _ohdSystemGround.radio_temperature_state)
    property string m_rx_temperature_text: _ohdSystemGround.is_alive ? previewTelemetry("_ohdSystemGround", "radio_temperature_display_text", _ohdSystemGround.radio_temperature_display_text) : "N/A"
    readonly property var waveSample: _ohdSystemGround.wave_rx
    readonly property bool waveLive: !widgetGalleryPreview && !!waveSample && waveSample.cards !== undefined
    property int m_packet_loss_perc: (waveLive ? (waveSample.loss === undefined ? -1 : Math.round(waveSample.loss)) : previewTelemetry("_ohdSystemGround", "curr_rx_packet_loss_perc", _ohdSystemGround.curr_rx_packet_loss_perc))
    property bool use_calculated_quality: settings.downlink_calc_quality_enabled
    property bool use_artosyn_quality: previewTelemetry("_ohdSystemGround", "artosyn_link_detected", _ohdSystemGround.artosyn_link_detected)
    property real m_quality_raw: calculate_quality_raw()
    property real m_quality_smoothed: -1
    property string linkFont: settings.osd_top_bar_font || "Quicksand"
    property string linkMonoFont: settings.osd_top_bar_font || "ShareTechMono"
    property int snrBlockCount: 8
    property real snrBlockWidth: 12
    property real snrBlockHeight: 8
    property real snrBlockSkew: 4
    property bool useSimpleBlocks: Qt.platform.os === "android"
    property var snrBlockThresholds: {
        var arr = [];
        if (use_calculated_quality) {
            for (var i = 0; i < snrBlockCount; i++) {
                arr.push((i + 0.5) * 100 / snrBlockCount);
            }
            return arr;
        }
        var span = Math.max(1, snr_max_db - snr_min_db);
        var step = span / snrBlockCount;
        for (var j = 0; j < snrBlockCount; j++) {
            arr.push(snr_min_db + step * (j + 1));
        }
        return arr;
    }

    function sync_shared_style_from_settings() {
        if (bw_current_scale !== settings.link_overview_widget_scale) {
            bw_current_scale = settings.link_overview_widget_scale;
        }
        if (bw_current_opacity !== settings.link_overview_widget_opacity) {
            bw_current_opacity = settings.link_overview_widget_opacity;
        }
        if (bw_current_background_color !== settings.link_overview_widget_bg_color) {
            bw_current_background_color = settings.link_overview_widget_bg_color;
        }
    }

    function bw_set_current_scale(scale) {
        if (scale <= 0 || scale >= 500) {
            console.warn("perhaps invalid widget scale");
        }
        if (bw_current_scale !== scale) {
            bw_current_scale = scale;
        }
        if (settings.link_overview_widget_scale !== scale) {
            settings.link_overview_widget_scale = scale;
        }
    }

    function bw_set_current_opacity(opacity) {
        if (opacity <= 0 || opacity > 1) {
            console.warn("perhaps invalid widget opacity");
        }
        if (bw_current_opacity !== opacity) {
            bw_current_opacity = opacity;
        }
        if (settings.link_overview_widget_opacity !== opacity) {
            settings.link_overview_widget_opacity = opacity;
        }
    }

    Connections {
        target: settings
        function onLink_overview_widget_scaleChanged() {
            if (bw_current_scale !== settings.link_overview_widget_scale) {
                bw_current_scale = settings.link_overview_widget_scale;
            }
        }
        function onLink_overview_widget_opacityChanged() {
            if (bw_current_opacity !== settings.link_overview_widget_opacity) {
                bw_current_opacity = settings.link_overview_widget_opacity;
            }
        }
        function onLink_overview_widget_bg_colorChanged() {
            if (bw_current_background_color !== settings.link_overview_widget_bg_color) {
                bw_current_background_color = settings.link_overview_widget_bg_color;
            }
        }
    }

    onM_quality_rawChanged: update_quality_smoothed()
    onUse_calculated_qualityChanged: {
        if (!use_calculated_quality) {
            m_quality_smoothed = -1;
        } else {
            update_quality_smoothed();
        }
    }
    onUse_artosyn_qualityChanged: update_quality_smoothed()
    Component.onCompleted: {
        update_quality_smoothed();
        sync_shared_style_from_settings();
    }

    function get_dbm_text() {
        var dbm = (waveLive ? (WaveHud.best(waveSample.cards, "rssi")) : previewTelemetry("_ohdSystemGround", "current_rx_rssi", _ohdSystemGround.current_rx_rssi));
        if (dbm <= -127) {
            return "N/A";
        }
        return (use_artosyn_quality ? "≈" : "") + dbm;
    }

    function get_rx_loss_text() {
        if (waveLive) return WaveHud.loss(waveSample)
        return _ohdSystemGround.is_alive && m_packet_loss_perc >= 0
                ? clamp(m_packet_loss_perc, 0, 100) + "%" : "N/A";
    }

    function get_channel_width_index() {
        if (m_channel_width_mhz === 10) {
            return "1";
        }
        if (m_channel_width_mhz === 20) {
            return "2";
        }
        if (m_channel_width_mhz === 40) {
            return "3";
        }
        return "N/A";
    }

    function snr_is_valid(db) {
        return db > -127;
    }

    function snr_db_to_percent(db) {
        if (!snr_is_valid(db)) {
            return 0;
        }
        var span = Math.max(1, snr_max_db - snr_min_db);
        var pct = ((db - snr_min_db) / span) * 100.0;
        return Math.max(0, Math.min(100, Math.round(pct)));
    }

    function clamp(value, minValue, maxValue) {
        return Math.max(minValue, Math.min(maxValue, value));
    }

    readonly property bool downlinkLive: waveLive ? waveSample.video : widgetGalleryPreview ||
        (_ohdSystemGround.is_alive && (_ohdSystemAir.is_alive ||
         _ohdSystemGround.curr_rx_last_packet_status_good))
    property real recentBlockLoss: -1
    Timer {
        interval: 500
        repeat: true
        running: linkOverviewWidget.visible && use_calculated_quality &&
                 downlinkLive && !use_artosyn_quality && !widgetGalleryPreview
        property var history: []
        onRunningChanged: {
            history = []
            recentBlockLoss = -1
        }
        onTriggered: {
            var total = _cameraStreamModelPrimary.count_blocks_total
            var lost = _cameraStreamModelPrimary.count_blocks_lost
            var last = history[history.length - 1]
            if (last && (total < last.total || lost < last.lost)) history = []
            recentBlockLoss = Quality.blockPercent(history[0], total, lost)
            history.push({total:total, lost:lost})
            if (history.length > 4) history.shift()
        }
    }

    function calculate_quality_raw() {
        if (!use_calculated_quality) {
            return -1;
        }
        if (use_artosyn_quality) return artScore
        if (!downlinkLive) return -1
        var rssi = (waveLive ? (WaveHud.best(waveSample.cards, "rssi")) : previewTelemetry("_ohdSystemGround", "current_rx_rssi", _ohdSystemGround.current_rx_rssi))
        var fec = previewTelemetry("_cameraStreamModelPrimary", "curr_fec_percentage", _cameraStreamModelPrimary.curr_fec_percentage)
        return Quality.estimate(m_curr_mcs_index, m_channel_width_mhz, rssi,
            m_best_snr_db, m_packet_loss_perc, fec, recentBlockLoss,
            Quality.weight(settings.downlink_quality_loss_weight, 0.60),
            Quality.weight(settings.downlink_quality_snr_weight, 0.30),
            Quality.weight(settings.downlink_quality_rssi_weight, 0.10),
            settings.downlink_quality_offset)
    }

    function update_quality_smoothed() {
        if (!use_calculated_quality) {
            return;
        }
        var current = m_quality_raw;
        if (current < 0) {
            m_quality_smoothed = -1;
            return;
        }
        // Publish the current link indication immediately. An EMA driven only
        // by changes can stay stale indefinitely when the raw value stabilizes.
        m_quality_smoothed = current;
    }

    function get_quality_display_text() {
        if (use_artosyn_quality) return artScore < 0 ? artRating : artRating + " " + artScore + "%"
        if (!use_artosyn_quality && !downlinkLive) return "N/A"
        if (use_calculated_quality) {
            if (m_quality_smoothed >= 0) {
                return "" + Math.round(m_quality_smoothed) + "%";
            }
            var fallback = previewTelemetry("_ohdSystemGround", "current_rx_signal_quality", _ohdSystemGround.current_rx_signal_quality);
            if (fallback >= 0) {
                return clamp(fallback, 0, 100) + "%";
            }
            return "N/A";
        }
        var raw = previewTelemetry("_ohdSystemGround", "current_rx_signal_quality", _ohdSystemGround.current_rx_signal_quality);
        if (raw >= 0) {
            return clamp(raw, 0, 100) + "%";
        }
        return "N/A";
    }

    function get_primary_link_text() {
        if (use_artosyn_quality) {
            if (!artVideo) return artRating
            return artRating + (snr_is_valid(m_best_snr_db) ? " " + snr_text(m_best_snr_db) : "") +
                    " | " + qsTr("loss %1").arg(get_rx_loss_text())
        }
        var signal = _ohdSystemGround.primary_link_type === 2
                ? ethernetSpeedText() : get_dbm_text() + " dBm"
        return signal + " | " + qsTr("loss %1").arg(get_rx_loss_text());
    }

    function get_quality_percent_value() {
        if (use_artosyn_quality) return Math.max(0, artScore)
        if (!use_artosyn_quality && !downlinkLive) return 0
        if (use_calculated_quality) {
            if (m_quality_smoothed >= 0) {
                return clamp(Math.round(m_quality_smoothed), 0, 100);
            }
            var fallback = previewTelemetry("_ohdSystemGround", "current_rx_signal_quality", _ohdSystemGround.current_rx_signal_quality);
            if (fallback >= 0) {
                return clamp(fallback, 0, 100);
            }
            if (snr_is_valid(m_best_snr_db)) {
                return snr_db_to_percent(m_best_snr_db);
            }
            return 0;
        }
        var raw = previewTelemetry("_ohdSystemGround", "current_rx_signal_quality", _ohdSystemGround.current_rx_signal_quality);
        if (raw >= 0) {
            return clamp(raw, 0, 100);
        }
        return snr_db_to_percent(m_best_snr_db);
    }

    function best_snr_for_card(card) {
        var best = -128;
        if (snr_is_valid(card.rx_snr_antenna1)) {
            best = card.rx_snr_antenna1;
        }
        if (snr_is_valid(card.rx_snr_antenna2) && card.rx_snr_antenna2 > best) {
            best = card.rx_snr_antenna2;
        }
        return best;
    }

    function get_best_card_index() {
        var best = -128;
        var bestIdx = -1;
        var cards = [_wifi_card_gnd0, _wifi_card_gnd1, _wifi_card_gnd2, _wifi_card_gnd3];
        for (var i = 0; i < cards.length; i++) {
            var card = cards[i];
            if (!card.alive) {
                continue;
            }
            var cardBest = best_snr_for_card(card);
            if (cardBest > best) {
                best = cardBest;
                bestIdx = i;
            }
        }
        return bestIdx >= 0 ? bestIdx : 0;
    }

    function get_best_card() {
        var idx = get_best_card_index();
        if (idx === 1) return _wifi_card_gnd1;
        if (idx === 2) return _wifi_card_gnd2;
        if (idx === 3) return _wifi_card_gnd3;
        return _wifi_card_gnd0;
    }

    function get_best_snr_db() {
        if (waveLive) return WaveHud.best(waveSample.cards, "snr")
        var card = get_best_card();
        return card.alive ? best_snr_for_card(card) : -128;
    }

    function snr_text(db) {
        if (!snr_is_valid(db)) {
            return "N/A";
        }
        return db + " dB";
    }

    function metric_db_text(value) {
        return value > -127 ? value + " dB" : "N/A";
    }

    function metric_dbm_text(value) {
        return value > -127 ? value + " dBm" : "N/A";
    }

    function devourer_paths_text(card) {
        if (!card.rx_paths_valid) return "N/A";
        return card.rx_active_path_count + " active (0x" +
            Number(card.rx_active_path_mask).toString(16).toUpperCase() + ")";
    }

    function int_to_string_N_chars_wide(value, n_chars) {
        var ret = "" + value;
        for (var i = ret.length; i < n_chars; i++) {
            ret = "0" + ret;
        }
        return ret;
    }

    function text_for_card(card_idx) {
        if (waveLive) return WaveHud.describe(waveSample.cards[card_idx])
        var card = _wifi_card_gnd0;
        if (card_idx == 1) card = _wifi_card_gnd1;
        if (card_idx == 2) card = _wifi_card_gnd2;
        if (card_idx == 3) card = _wifi_card_gnd3;
        var ret = "[" + (card_idx + 1) + "] " + int_to_string_N_chars_wide(card.n_received_packets_rolling, 4) + " ";
        ret += " " + int_to_string_N_chars_wide(card.packet_loss_perc, 2) + "% ";
        ret += card.curr_rx_rssi_dbm + " dBm";
        if (settings.downlink_dbm_per_card_show_multiple_antennas) {
             ret += (card.curr_rx_rssi_dbm_antenna1 + "/" + card.curr_rx_rssi_dbm_antenna2 + " dBm");
        }
        if (card.is_active_tx) {
            ret += " TX";
        }
        return ret;
    }

    function ethernetSpeedText() {
        var speed = _ohdSystemGround.ethernet_speed_mbit || _ohdSystemAir.ethernet_speed_mbit
        return speed > 0 ? qsTr("%1 Mbit/s").arg(speed) : qsTr("N/A")
    }

    function get_text_dbm() {
        var dbm = (waveLive ? (WaveHud.best(waveSample.cards, "rssi")) : previewTelemetry("_ohdSystemGround", "current_rx_rssi", _ohdSystemGround.current_rx_rssi));
        if (dbm <= -127) {
            return "N/A";
        }
        return (use_artosyn_quality ? "≈" : "") + dbm;
    }

    function get_mcs_color() {
        if (m_curr_mcs_index === 2) {
            return "green";
        }
        if (m_curr_mcs_index === 1) {
            return "yellow";
        }
        if (m_curr_mcs_index === 0) {
            return "red";
        }
        return settings.color_text;
    }

    function get_snr_blocks_text() {
        var blocks = "";
        for (var i = 0; i < snrBlockCount; i++) {
            blocks += m_snr_value >= (i + 0.5) * 100 / snrBlockCount ? "▰" : "▱";
        }
        return blocks;
    }

    function get_tx_error_text() {
        return qsTr("TX hint/dropped: %1 %2")
            .arg(previewTelemetry("_ohdSystemAir", "count_tx_inj_error_hint", _ohdSystemAir.count_tx_inj_error_hint))
            .arg(previewTelemetry("_ohdSystemAir", "count_tx_dropped_packets", _ohdSystemAir.count_tx_dropped_packets));
    }

    widgetActionComponent: Loader {
        active: widgetAction.visible
        asynchronous: true
        sourceComponent: ScrollView {
            contentHeight: actionColumn.implicitHeight
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.horizontal.opacity: 0
            clip: true

            Column {
                id: actionColumn
                width: parent.width
                spacing: 2

                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: waveLive ? qsTr("Best SNR %1").arg(snr_text(m_best_snr_db)) : qsTr("SNR A1/A2 (Card %1): %2 / %3")
                            .arg(get_best_card_index() + 1)
                            .arg(snr_text(get_best_card().rx_snr_antenna1))
                            .arg(snr_text(get_best_card().rx_snr_antenna2))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: qsTr("SNR best: %1").arg(snr_text(m_best_snr_db))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: get_best_card().devourer_quality_valid
                    Text {
                        text: qsTr("Health: %1 | RX paths: %2")
                            .arg(get_best_card().devourer_link_health)
                            .arg(devourer_paths_text(get_best_card()))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: get_best_card().devourer_quality_valid
                    Text {
                        text: qsTr("EVM: %1 | Noise: %2")
                            .arg(metric_db_text(get_best_card().rx_evm_db))
                            .arg(metric_dbm_text(get_best_card().rx_noise_dbm))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: get_best_card().rx_paths_valid
                    Text {
                        text: qsTr("RSSI A1/A2: %1 / %2")
                            .arg(metric_dbm_text(get_best_card().curr_rx_rssi_dbm_antenna1))
                            .arg(metric_dbm_text(get_best_card().curr_rx_rssi_dbm_antenna2))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: m_rx_temperature_text !== "N/A"
                    Text {
                        text: qsTr("RX temperature: %1").arg(m_rx_temperature_text)
                        color: "white"
                        height: parent.height
                        width: parent.width
                        fontSizeMode: Text.Fit
                        minimumPixelSize: 12
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: m_tx_temperature_text !== "N/A"
                    Text {
                        text: qsTr("TX temperature: %1").arg(m_tx_temperature_text)
                        color: "white"
                        height: parent.height
                        width: parent.width
                        fontSizeMode: Text.Fit
                        minimumPixelSize: 12
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: previewTelemetry("_wifi_card_air", "devourer_quality_valid", _wifi_card_air.devourer_quality_valid)
                    Text {
                        text: qsTr("AIR health: %1 | RX paths: %2")
                            .arg(previewTelemetry("_wifi_card_air", "devourer_link_health", _wifi_card_air.devourer_link_health))
                            .arg(devourer_paths_text(_wifi_card_air))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: previewTelemetry("_wifi_card_air", "devourer_quality_valid", _wifi_card_air.devourer_quality_valid)
                    Text {
                        text: qsTr("AIR SNR A1/A2: %1 / %2 | EVM: %3")
                            .arg(snr_text(previewTelemetry("_wifi_card_air", "rx_snr_antenna1", _wifi_card_air.rx_snr_antenna1)))
                            .arg(snr_text(previewTelemetry("_wifi_card_air", "rx_snr_antenna2", _wifi_card_air.rx_snr_antenna2)))
                            .arg(metric_db_text(previewTelemetry("_wifi_card_air", "rx_evm_db", _wifi_card_air.rx_evm_db)))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: _ohdSystemGround.primary_link_type === 2
                              ? qsTr("Ethernet: %1").arg(ethernetSpeedText())
                              : qsTr("GND RSSI: %1 dBm").arg(get_text_dbm())
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: qsTr("RX packet loss: %1")
                            .arg(get_rx_loss_text())
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: qsTr("Pollution: %1 pps").arg(previewTelemetry("_ohdSystemGround", "wb_link_curr_foreign_pps", _ohdSystemGround.wb_link_curr_foreign_pps))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: qsTr("Quality: %1").arg(get_quality_display_text())
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: qsTr("TX: %1").arg(Number(previewTelemetry("_ohdSystemGround", "wifi_tx_packets_count", _ohdSystemGround.wifi_tx_packets_count)).toLocaleString(Qt.locale(), 'f', 0))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    Text {
                        text: qsTr("RX: %1").arg(Number(previewTelemetry("_ohdSystemGround", "wifi_rx_packets_count", _ohdSystemGround.wifi_rx_packets_count)).toLocaleString(Qt.locale(), 'f', 0))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: (waveLive ? !!(waveSample.cards[0] && waveSample.cards[0].fresh) : previewTelemetry("_wifi_card_gnd0", "alive", _wifi_card_gnd0.alive))
                    Text {
                        text: text_for_card(0)
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: (waveLive ? !!(waveSample.cards[1] && waveSample.cards[1].fresh) : previewTelemetry("_wifi_card_gnd1", "alive", _wifi_card_gnd1.alive))
                    Text {
                        text: text_for_card(1)
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: (waveLive ? !!(waveSample.cards[2] && waveSample.cards[2].fresh) : previewTelemetry("_wifi_card_gnd2", "alive", _wifi_card_gnd2.alive))
                    Text {
                        text: text_for_card(2)
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Item {
                    width: parent.width
                    height: 28
                    visible: (waveLive ? !!(waveSample.cards[3] && waveSample.cards[3].fresh) : previewTelemetry("_wifi_card_gnd3", "alive", _wifi_card_gnd3.alive))
                    Text {
                        text: text_for_card(3)
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: "#444444"
                    opacity: 0.7
                }

                Text {
                    text: qsTr("Debug")
                    color: "white"
                    font.bold: true
                    font.family: linkFont
                    font.pixelSize: detailPanelFontPixels
                }

                Column {
                    width: parent.width
                    spacing: 4

                    Text {
                        text: get_tx_error_text()
                        color: "white"
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }

                    RowLayout {
                        width: parent.width
                        spacing: 16

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: qsTr("Blocks lost: %1").arg(previewTelemetry("_cameraStreamModelPrimary", "count_blocks_lost", _cameraStreamModelPrimary.count_blocks_lost))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            Text {
                                text: qsTr("Fragments recovered: %1").arg(previewTelemetry("_cameraStreamModelPrimary", "count_fragments_recovered", _cameraStreamModelPrimary.count_fragments_recovered))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            Text {
                                text: qsTr("AIR TX tele: %1").arg(previewTelemetry("_ohdSystemAir", "tx_tele_packets_per_second_and_bits_per_second", _ohdSystemAir.tx_tele_packets_per_second_and_bits_per_second))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            Text {
                                text: qsTr("AIR RX: %1").arg(previewTelemetry("_ohdSystemAir", "rx_packets_per_second_and_bits_per_second", _ohdSystemAir.rx_packets_per_second_and_bits_per_second))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: qsTr("Blocks recovered: %1").arg(previewTelemetry("_cameraStreamModelPrimary", "count_blocks_recovered", _cameraStreamModelPrimary.count_blocks_recovered))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            Text {
                                text: qsTr("AIR TX: %1").arg(previewTelemetry("_ohdSystemAir", "tx_packets_per_second_and_bits_per_second", _ohdSystemAir.tx_packets_per_second_and_bits_per_second))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            Text {
                                text: qsTr("AIR TX video0: %1").arg(previewTelemetry("_cameraStreamModelPrimary", "air_tx_packets_per_second_and_bits_per_second", _cameraStreamModelPrimary.air_tx_packets_per_second_and_bits_per_second))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            Text {
                                text: qsTr("TX PWR Air: %1 %2").arg(previewTelemetry("_wifi_card_air", "tx_power", _wifi_card_air.tx_power)).arg(previewTelemetry("_wifi_card_air", "tx_power_unit", _wifi_card_air.tx_power_unit))
                                color: "white"
                                font.bold: true
                                font.family: linkFont
                                font.pixelSize: detailPanelFontPixels
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                        }
                    }
                }
            }
        }
    }

    widgetDetailComponent: Loader {
        active: widgetDetail.visible
        asynchronous: true
        sourceComponent: ScrollView {
            contentHeight: idBaseWidgetDefaultUiControlElements.height
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.horizontal.opacity: 0
            clip: true

            BaseWidgetDefaultUiControlElements {
                id: idBaseWidgetDefaultUiControlElements
                show_transparency: false
                show_background_color: true
                background_color_target: linkOverviewWidget

                Item {
                    width: parent.width
                    height: 32
                    Text {
                        text: qsTr("SNR min: %1 dB").arg(settings.link_snr_min_db)
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Slider {
                        orientation: Qt.Horizontal
                        from: 0
                        value: settings.link_snr_min_db
                        to: 40
                        stepSize: 1
                        height: parent.height
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        width: parent.width - 120

                        onValueChanged: {
                            var v = Math.round(value);
                            if (settings.link_snr_min_db !== v) {
                                settings.link_snr_min_db = v;
                            }
                            if (settings.link_snr_min_db >= settings.link_snr_max_db) {
                                settings.link_snr_max_db = settings.link_snr_min_db + 1;
                            }
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    Text {
                        text: qsTr("SNR max: %1 dB").arg(settings.link_snr_max_db)
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Slider {
                        orientation: Qt.Horizontal
                        from: 0
                        value: settings.link_snr_max_db
                        to: 40
                        stepSize: 1
                        height: parent.height
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        width: parent.width - 120

                        onValueChanged: {
                            var v = Math.round(value);
                            if (v <= settings.link_snr_min_db) {
                                v = settings.link_snr_min_db + 1;
                            }
                            if (settings.link_snr_max_db !== v) {
                                settings.link_snr_max_db = v;
                            }
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    Text {
                        text: qsTr("Calculated Quality of Link")
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Switch {
                        width: 32
                        height: parent.height
                        anchors.rightMargin: 6
                        anchors.right: parent.right
                        checked: settings.downlink_calc_quality_enabled
                        onCheckedChanged: settings.downlink_calc_quality_enabled = checked
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    visible: settings.downlink_calc_quality_enabled
                    Text {
                        text: qsTr("Loss Weight: %1").arg(Number(settings.downlink_quality_loss_weight).toFixed(2))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Slider {
                        orientation: Qt.Horizontal
                        from: 0
                        value: settings.downlink_quality_loss_weight
                        to: 1
                        stepSize: 0.01
                        height: parent.height
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        width: parent.width - 140
                        onValueChanged: settings.downlink_quality_loss_weight = value
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    visible: settings.downlink_calc_quality_enabled
                    Text {
                        text: qsTr("SNR Weight: %1").arg(Number(settings.downlink_quality_snr_weight).toFixed(2))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Slider {
                        orientation: Qt.Horizontal
                        from: 0
                        value: settings.downlink_quality_snr_weight
                        to: 1
                        stepSize: 0.01
                        height: parent.height
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        width: parent.width - 140
                        onValueChanged: settings.downlink_quality_snr_weight = value
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    visible: settings.downlink_calc_quality_enabled
                    Text {
                        text: qsTr("RSSI Weight: %1").arg(Number(settings.downlink_quality_rssi_weight).toFixed(2))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Slider {
                        orientation: Qt.Horizontal
                        from: 0
                        value: settings.downlink_quality_rssi_weight
                        to: 1
                        stepSize: 0.01
                        height: parent.height
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        width: parent.width - 140
                        onValueChanged: settings.downlink_quality_rssi_weight = value
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    visible: settings.downlink_calc_quality_enabled
                    Text {
                        text: qsTr("Quality Offset: %1").arg(Number(settings.downlink_quality_offset).toFixed(1))
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.family: linkFont
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Slider {
                        orientation: Qt.Horizontal
                        from: -100
                        value: settings.downlink_quality_offset
                        to: 100
                        stepSize: 1
                        height: parent.height
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        width: parent.width - 140
                        onValueChanged: settings.downlink_quality_offset = value
                    }
                }
            }
        }
    }

    Item {
        id: widgetInner

        anchors.fill: parent
        opacity: widgetGalleryPreview ? 1 : bw_current_opacity
        scale: bw_current_scale
        clip: !widgetGalleryPreview

        Shape {
            id: cutRect
            anchors.fill: parent
            opacity: 0.5
            property real cutXRatio: 0.80
            property color fillColor: settings.osd_top_bar_background_color || bw_current_background_color

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillColor: cutRect.fillColor
                startX: 0
                startY: 0
                PathLine { x: width; y: 0 }
                PathLine { x: width * cutRect.cutXRatio; y: height }
                PathLine { x: 0; y: height }
                PathLine { x: 0; y: 0 }
            }
        }


        Item {
            id: topLeftIcons
            width: ohdLogo.width
            height: ohdLogo.height
            anchors.left: parent.left
            anchors.leftMargin: 2
            anchors.top: parent.top
            anchors.topMargin: 2

            Image {
                id: ohdLogo
                source: "../../resources/ic128.png"
                width: 42
                height: 42
                fillMode: Image.PreserveAspectFit
                anchors.left: parent.left
                anchors.top: parent.top
            }

            MouseArea {
                anchors.fill: ohdLogo
                onClicked: hudOverlayGrid.open_config_popup()
            }
        }

        Item {
            id: wifiArea
            width: 48
            height: 44
            anchors.right: parent.right
            anchors.rightMargin: 55
            anchors.top: parent.top
            anchors.topMargin: 6

            Column {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    text: "\uf1eb"
                    color: get_mcs_color()
                    font.pixelSize: 20
                    font.family: "Font Awesome 5 Free"
                    horizontalAlignment: Text.AlignHCenter
                    style: Text.Outline
                    styleColor: settings.color_glow
                }
                Text {
                    text: qsTr("MCS: %1").arg(m_curr_mcs_index >= 0 ? m_curr_mcs_index : qsTr("N/A"))
                    color: settings.osd_top_bar_text_color || settings.color_text
                    font.pixelSize: 12
                    font.family: linkFont
                    x: -4
                    horizontalAlignment: Text.AlignHCenter
                    style: Text.Outline
                    styleColor: settings.color_glow
                }
            }
        }

        RowLayout {
            id: topRow
            anchors.left: topLeftIcons.right
            anchors.leftMargin: 20
            anchors.right: wifiArea.left
            anchors.rightMargin: 6
            anchors.top: parent.top
            anchors.topMargin: 10
            height: 24
            spacing: 6

            Text {
                text: get_primary_link_text()
                Layout.fillWidth: true
                fontSizeMode: Text.Fit
                minimumPixelSize: 11
                color: settings.osd_top_bar_text_color || settings.color_text
                font.pixelSize: 16
                font.family: linkFont
                verticalAlignment: Text.AlignVCenter
                style: Text.Outline
                styleColor: settings.color_glow
            }
        }

        RowLayout {
            id: snrRow
            anchors.left: topLeftIcons.right
            anchors.leftMargin: 2
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            spacing: 2
            height: 14

            Row {
                id: snrBlocks
                spacing: snrRow.spacing
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: snrBlockCount
                    delegate: Item {
                        width: snrBlockWidth + snrBlockSkew
                        height: snrBlockHeight
                        property bool isActive: use_artosyn_quality ? artScore >= (index + 0.5) * 100 / snrBlockCount :
                                                use_calculated_quality
                            ? (m_snr_value >= snrBlockThresholds[index])
                            : (snr_is_valid(m_best_snr_db) && m_best_snr_db >= snrBlockThresholds[index])
                        property color shapeColor: use_artosyn_quality ? (isActive ? artColor : "#a5b3bf") :
                                                   settings.osd_top_bar_text_color || settings.color_shape

                        Rectangle {
                            visible: useSimpleBlocks
                            width: snrBlockWidth
                            height: snrBlockHeight
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            color: isActive ? shapeColor : "transparent"
                            border.width: 1
                            border.color: shapeColor
                        }

                        Shape {
                            visible: !useSimpleBlocks
                            anchors.fill: parent
                            ShapePath {
                                strokeWidth: 1
                                strokeColor: shapeColor
                                fillColor: isActive ? shapeColor : "transparent"
                                startX: 0
                                startY: height
                                PathLine { x: snrBlockSkew; y: 0 }
                                PathLine { x: snrBlockWidth + snrBlockSkew; y: 0 }
                                PathLine { x: snrBlockWidth; y: height }
                                PathLine { x: 0; y: height }
                            }
                        }
                    }
                }
            }
        }
    }
}


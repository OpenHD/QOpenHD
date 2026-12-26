import QtQuick 2.12
import QtTest 1.2
import "../../qml/ui/widgets" as Widgets

Item {
    width: 800
    height: 600
    property bool globalDragLock: false
    QtObject {
        id: settings
        property bool show_widgets: true
        property bool show_artosyn_debug_widget: true
        property color color_text: "white"
        function value(key, fallback) { return fallback }
        function setValue(key, value) {}
        function sync() {}
    }
    QtObject { id: hudOverlayGrid; property Item colorPicker: null; property bool widgetGalleryPreviewActive: false }
    QtObject { id: _wifi_card_air; property int tx_power: 13 }
    QtObject { id: _wifi_card_gnd0; property int rx_snr_antenna1: 9 }
    QtObject { id: _ohdSystemGroundSettings; property int update_count: 0 }
    QtObject { id: _ohdSystemAirSettingsModel; property int update_count: 0 }
    QtObject {
        id: _ohdSystemAir
        property bool is_alive: true
        property bool artosyn_link_detected: true
        property bool artosyn_debug_stats_available: false
        property bool curr_rx_last_packet_status_good: true
        property string tx_packets_per_second_and_bits_per_second: "1300"
        property int curr_mcs_index: 6
        property int curr_bitrate_kbits: 17201
        property int sent_link_bitrate_bps: 11779000
    }
    QtObject {
        id: _ohdSystemGround
        property bool is_alive: true
        property bool artosyn_link_detected: true
        property bool artosyn_debug_stats_available: true
        property bool curr_rx_last_packet_status_good: true
        property int curr_rx_packet_loss_perc: 0
        property int artosyn_rx_mcs: 6
        property int artosyn_rx_rate_kbits: 11428
        property int received_link_bitrate_bps: 11432000
        property int artosyn_tx_phy_rate_mbps: 17
        property string tx_packets_per_second_and_bits_per_second: "5"
        property string rx_packets_per_second_and_bits_per_second: "1267"
    }
    Widgets.ArtosynDebugWidget { id: widget }
    TestCase {
        name: "ArtosynLink"
        when: windowShown
        function test_split_reports() {
            verify(widget.visible)
            verify(widget.link_connected())
            compare(widget.active_system(), _ohdSystemGround)
            compare(widget.rfText(), "9 dB / 13 dBm / 0%")
            compare(widget.txMcs(), 6)
            compare(widget.txKbits(), 11779)
            compare(widget.rxKbits(), 11428)
            compare(widget.capacityMbps(), 17.201)
            widget.sampleRates()
            compare(widget.rxRateHistory.slice(-1)[0], 11.428)
            _ohdSystemAir.is_alive = false
            compare(widget.txKbits(), -1)
            compare(widget.capacityMbps(), 17)
            _ohdSystemGround.artosyn_debug_stats_available = false
            compare(widget.rxKbits(), 11432)
            settings.show_widgets = false
            verify(!widget.visible)
        }
    }
}

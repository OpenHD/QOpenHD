import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12

import Qt.labs.settings 1.0

import OpenHD 1.0

BaseWidget {
    id: linkUpRSSIWidget
    width: 112
    height: 48

    visible: settings.show_uplink_rssi && settings.show_widgets

    widgetPreviewContent: widgetInner
    widgetIdentifier: "uplink_rssi_widget"
    bw_verbose_name: qsTr("UPLINK/AIR RSSI")

    defaultAlignment: 1
    defaultXOffset: 0
    defaultYOffset: 0
    defaultHCenter: false
    defaultVCenter: false

    hasWidgetDetail: true
    hasWidgetAction: true

    widgetActionHeight: 164+50


    function get_text_loss(){
        if(previewTelemetry("_ohdSystemGround", "tx_operating_mode", _ohdSystemGround.tx_operating_mode)==1){
            return "TX UNSUPPORTED";
        }
        if(previewTelemetry("_ohdSystemGround", "tx_operating_mode", _ohdSystemGround.tx_operating_mode)==2){
            return "UPLINK DISABLED";
        }
        if(_ohdSystemAir.is_alive){
            if(previewTelemetry("_ohdSystemAir", "curr_rx_last_packet_status_good", _ohdSystemAir.curr_rx_last_packet_status_good)){
                return ("Loss: " + previewTelemetry("_ohdSystemAir", "curr_rx_packet_loss_perc", _ohdSystemAir.curr_rx_packet_loss_perc)+"%")
            }
            return "NO UPLINK";
        }
        return "N/A";
    }

    readonly property bool ethernetLink: _ohdSystemAir.primary_link_type === 2
    readonly property int ethernetSpeed: _ohdSystemAir.ethernet_speed_mbit || _ohdSystemGround.ethernet_speed_mbit || 0
    function get_text_dbm(){
        if (ethernetLink) return ethernetSpeed > 0 ? String(ethernetSpeed) : qsTr("N/A")
        var dbm=previewTelemetry("_ohdSystemAir", "current_rx_rssi", _ohdSystemAir.current_rx_rssi);
        if(dbm<=-127){
            return "N/A";
        }
        return ""+dbm;
    }
    function get_dbm_text_color(){
        if (ethernetLink) return "white"
        var warning_level=previewTelemetry("_ohdSystemAir", "dbm_too_low_warning", _ohdSystemAir.dbm_too_low_warning);
        if(settings.downlink_dbm_warning && warning_level==2){
            return "red";
        }
        if(settings.downlink_dbm_warning && warning_level==1){
            return "orange";
        }
        return settings.color_text;
    }

    widgetDetailComponent: ScrollView {

        contentHeight: idBaseWidgetDefaultUiControlElements.height
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.horizontal.opacity: 0
        clip: true

        BaseWidgetDefaultUiControlElements{
            id: idBaseWidgetDefaultUiControlElements
        }
    }
    widgetActionComponent: ScrollView{

        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.horizontal.opacity: 0
        clip: true

        ColumnLayout{
            width:200

            Text {
                //Layout.alignment: left
                text: qsTr("TX error/dropped: %1 %2").arg(previewTelemetry("_ohdSystemGround", "count_tx_inj_error_hint", _ohdSystemGround.count_tx_inj_error_hint)).arg(previewTelemetry("_ohdSystemGround", "count_tx_dropped_packets", _ohdSystemGround.count_tx_dropped_packets))
                color: "white"
                font.bold: true
                height: parent.height
                font.pixelSize: detailPanelFontPixels
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                //Layout.alignment: left
                text: qsTr("GND TX: %1").arg(previewTelemetry("_ohdSystemGround", "tx_packets_per_second_and_bits_per_second", _ohdSystemGround.tx_packets_per_second_and_bits_per_second))
                color: "white"
                font.bold: true
                height: parent.height
                font.pixelSize: detailPanelFontPixels
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                //Layout.alignment: left
                text: qsTr("GND RX: %1").arg(previewTelemetry("_ohdSystemGround", "rx_packets_per_second_and_bits_per_second", _ohdSystemGround.rx_packets_per_second_and_bits_per_second))
                color: "white"
                font.bold: true
                height: parent.height
                font.pixelSize: detailPanelFontPixels
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                //Layout.alignment: left
                text: qsTr("GND RX tele: %1").arg(previewTelemetry("_ohdSystemAir", "rx_tele_packets_per_second_and_bits_per_second", _ohdSystemAir.rx_tele_packets_per_second_and_bits_per_second))
                color: "white"
                font.bold: true
                height: parent.height
                font.pixelSize: detailPanelFontPixels
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                //Layout.alignment: left
                text: qsTr("TX PWR Gnd: %1 %2").arg(previewTelemetry("_wifi_card_gnd0", "tx_power", _wifi_card_gnd0.tx_power)).arg(previewTelemetry("_wifi_card_gnd0", "tx_power_unit", _wifi_card_gnd0.tx_power_unit))
                color: "white"
                font.bold: true
                height: parent.height
                font.pixelSize: detailPanelFontPixels
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    Item {
        id: widgetInner

        anchors.fill: parent
        opacity: widgetGalleryPreview ? 1 : bw_current_opacity
        scale: bw_current_scale

        Text {
            id: uplink_icon
            width: 24
            height: 24
            color: settings.color_shape
            text: "\uf382"
            anchors.left: parent.left
            anchors.leftMargin: 0
            anchors.top: parent.top
            anchors.topMargin: 0
            font.family: "Font Awesome 5 Free"
            font.pixelSize: 18
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignRight
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            id: uplink_rssi
            height: 24
            color: get_dbm_text_color()

            text: get_text_dbm()
            anchors.left: uplink_icon.right
            anchors.leftMargin: 3
            anchors.top: parent.top
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 18
            font.family: settings.font_text
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideNone
            clip: false
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            id: uplink_dbm
            width: 32
            height: 24
            color: get_dbm_text_color()
            text: ethernetLink ? (ethernetSpeed > 0 ? qsTr("Mbit/s") : "") : qsTr("dBm")
            anchors.left: uplink_rssi.right
            anchors.leftMargin: 2
            anchors.top: parent.top
            anchors.topMargin: 2
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 12
            font.family: settings.font_text
            verticalAlignment: Text.AlignTop
            wrapMode: Text.NoWrap
            elide: Text.ElideNone
            clip: false
            style: Text.Outline
            styleColor: settings.color_glow
        }
        ColumnLayout{
            anchors.top: uplink_rssi.bottom
            spacing:0
            Text {
                visible: true
                text: get_text_loss()
                color: settings.color_text
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: 12
                font.family: settings.font_text
                horizontalAlignment: Text.AlignLeft
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                style: Text.Outline
                styleColor: settings.color_glow
            }
        }
    }
}

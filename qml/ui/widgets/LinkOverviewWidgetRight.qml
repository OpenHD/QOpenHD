import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import QtQuick.Shapes 1.12

import OpenHD 1.0

BaseWidget {
    id: linkOverviewWidgetRight
    width: 320
    height: 60

    visible: settings.show_link_overview_widget && settings.show_widgets

    widgetPreviewContent: widgetInner
    widgetIdentifier: "link_overview_widget_right"
    bw_verbose_name: qsTr("LINK OVERVIEW RIGHT")

    defaultAlignment: 1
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

    property string linkFont: settings.osd_top_bar_font || "Quicksand"
    property string linkMonoFont: settings.osd_top_bar_font || "ShareTechMono"

    property var m_camera_stream_model: _cameraStreamModelPrimary
    property bool m_camera_is_currently_recording: previewTelemetry("_cameraStreamModelPrimary", "air_recording_active", _cameraStreamModelPrimary.air_recording_active)
    property int rc_rssi_percentage: previewTelemetry("_fcMavlinkSystem", "rc_rssi_percentage", _fcMavlinkSystem.rc_rssi_percentage)
    property bool airTemperatureWarningActive: (_ohdSystemAir.is_alive
                                                && previewTelemetry("_ohdSystemAir", "curr_soc_temp_degree", _ohdSystemAir.curr_soc_temp_degree) > 80)
                                               || previewTelemetry("_ohdSystemAir", "radio_temperature_state", _ohdSystemAir.radio_temperature_state) >= 2

    property int rcBlockCount: 8
    property real rcBlockWidth: 12
    property real rcBlockHeight: 8
    property real rcBlockSkew: 4
    property var rcBlockThresholds: [10, 20, 30, 40, 50, 60, 70, 80]
    property bool useSimpleBlocks: Qt.platform.os === "android"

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

    Component.onCompleted: sync_shared_style_from_settings()

    function bitrate_color(curr_set_and_measured_bitrate_mismatch) {
        if (curr_set_and_measured_bitrate_mismatch === 1) {
            return "yellow";
        } else if (curr_set_and_measured_bitrate_mismatch === 2) {
            return "red";
        }
        return settings.color_text;
    }

    function get_frequency_text() {
        if (!widgetGalleryPreview && _ohdSystemGround.wave_rx &&
                _ohdSystemGround.wave_rx.cards !== undefined) {
            var revision = _ohdSystemGroundSettings.update_count
            if (_ohdSystemGroundSettings.param_int_exists("WAVE_CUR_CH")) {
                var channel = _ohdSystemGroundSettings.get_cached_int("WAVE_CUR_CH")
                if (channel > 0) return qsTr("CH %1").arg(channel)
            }
            return "—"
        }
        var freq = _ohdSystemAir.is_alive && _ohdSystemAir.curr_channel_mhz > 0 ? previewTelemetry("_ohdSystemAir", "curr_channel_mhz", _ohdSystemAir.curr_channel_mhz) : previewTelemetry("_ohdSystemGround", "curr_channel_mhz", _ohdSystemGround.curr_channel_mhz);
        if (freq <= 0) {
            return "N/A";
        }
        var width = _ohdSystemAir.is_alive && _ohdSystemAir.curr_channel_width_mhz > 0
                ? _ohdSystemAir.curr_channel_width_mhz : _ohdSystemGround.curr_channel_width_mhz;
        if (_ohdSystemGround.artosyn_link_detected && width > 0)
            return freq + "/" + width + "MHz";
        return freq + "MHz";
    }

    function bitrate_to_mbit_text(text) {
        if (text === "" || text === "N/A") {
            return "N/A";
        }
        var parts = text.split(" ");
        if (parts.length < 2) {
            return text;
        }
        var value = parseFloat(parts[0]);
        if (isNaN(value)) {
            return text;
        }
        var unit = parts[1];
        if (unit.indexOf("MBit") !== -1) {
            return Number(value).toLocaleString(Qt.locale(), 'f', value < 10 ? 1 : 0) + "Mbit";
        }
        if (unit.indexOf("KBit") !== -1) {
            var mbits = value / 1000.0;
            return Number(mbits).toLocaleString(Qt.locale(), 'f', mbits < 10 ? 1 : 0) + "Mbit";
        }
        if (unit.indexOf("Bit") !== -1) {
            var mbits_from_bits = value / 1000.0 / 1000.0;
            return Number(mbits_from_bits).toLocaleString(Qt.locale(), 'f', 2) + "Mbit";
        }
        return text;
    }

    function get_bitrate_text() {
        // Actual Ground arrivals across the full link, not one encoder or TX target.
        if (!_ohdSystemGround.is_alive || previewTelemetry("_ohdSystemGround", "received_link_bitrate_bps", _ohdSystemGround.received_link_bitrate_bps) < 0)
            return "--Mbit"
        var mbits = previewTelemetry("_ohdSystemGround", "received_link_bitrate_bps", _ohdSystemGround.received_link_bitrate_bps) / 1000000.0
        return Number(mbits).toLocaleString(Qt.locale(), 'f', mbits < 10 ? 1 : 0) + "Mbit"
    }

    function rc_rssi_is_valid() {
        return rc_rssi_percentage > -1;
    }

    function set_recording_mode(mode) {
        if (!_ohdSystemAir.is_alive) {
            _hudLogMessagesModel.signalAddLogMessage(6, qsTr("Air unit not alive, cannot set recording for CAM1"));
            return;
        }
        if (mode !== 0 && previewTelemetry("_ohdSystemAir", "curr_space_left_mb", _ohdSystemAir.curr_space_left_mb) < 300) {
            _hudLogMessagesModel.signalAddLogMessage(
                        6,
                        qsTr("Air recording unavailable: select storage with at least 300 MB free in Manage Air Storage"));
            return;
        }
        var result = _airCameraSettingsModel.try_update_parameter_int("AIR_RECORDING_E", mode) === "";
        if (result) {
            _hudLogMessagesModel.signalAddLogMessage(6, mode === 1 ? qsTr("Recording CAM1 enabled") : qsTr("Recording CAM1 disabled"));
        } else {
            _hudLogMessagesModel.signalAddLogMessage(6, qsTr("Update CAM1 failed"));
        }
    }

    function toggle_recording() {
        set_recording_mode(m_camera_is_currently_recording ? 0 : 1);
    }

    function format_temp(value) {
        if (value <= -127) {
            return "N/A";
        }
        return Math.round(value) + "C";
    }

    function format_cpu(value, alive) {
        if (!alive || value < 0) {
            return "N/A";
        }
        return Math.round(value) + "%";
    }

    function format_space_mb(value, alive) {
        if (!alive || value < 0) {
            return "N/A";
        }
        return Math.round(value) + " MB";
    }

    function uplink_ok() {
        if (previewTelemetry("_ohdSystemGround", "tx_operating_mode", _ohdSystemGround.tx_operating_mode) == 1) {
            return false;
        }
        if (previewTelemetry("_ohdSystemGround", "tx_operating_mode", _ohdSystemGround.tx_operating_mode) == 2) {
            return false;
        }
        if (!_ohdSystemAir.is_alive) {
            return false;
        }
        return previewTelemetry("_ohdSystemAir", "curr_rx_last_packet_status_good", _ohdSystemAir.curr_rx_last_packet_status_good);
    }

    function uplink_color() {
        return uplink_ok() ? "white" : "grey";
    }

    widgetActionComponent: ScrollView {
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
                    text: qsTr("Air CPU temp: %1").arg(format_temp(previewTelemetry("_ohdSystemAir", "curr_soc_temp_degree", _ohdSystemAir.curr_soc_temp_degree)))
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
                    text: qsTr("GND CPU temp: %1").arg(format_temp(previewTelemetry("_ohdSystemGround", "curr_soc_temp_degree", _ohdSystemGround.curr_soc_temp_degree)))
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
                    text: qsTr("Air CPU: %1").arg(format_cpu(previewTelemetry("_ohdSystemAir", "curr_cpuload_perc", _ohdSystemAir.curr_cpuload_perc), _ohdSystemAir.is_alive))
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
                    text: qsTr("GND CPU: %1").arg(format_cpu(previewTelemetry("_ohdSystemGround", "curr_cpuload_perc", _ohdSystemGround.curr_cpuload_perc), _ohdSystemGround.is_alive))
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
                    text: qsTr("Rec space: %1").arg(format_space_mb(previewTelemetry("_ohdSystemAir", "curr_space_left_mb", _ohdSystemAir.curr_space_left_mb), _ohdSystemAir.is_alive))
                    color: "white"
                    height: parent.height
                    font.bold: true
                    font.family: linkFont
                    font.pixelSize: detailPanelFontPixels
                    anchors.left: parent.left
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    widgetDetailComponent: ScrollView {
        contentHeight: idBaseWidgetDefaultUiControlElements.height
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.horizontal.opacity: 0
        clip: true

        BaseWidgetDefaultUiControlElements {
            id: idBaseWidgetDefaultUiControlElements
            show_transparency: false
            show_background_color: true
            background_color_target: linkOverviewWidgetRight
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
                PathLine { x: width; y: height }
                PathLine { x: width * (1 - cutRect.cutXRatio); y: height }
                PathLine { x: 0; y: 0 }
            }
        }

        Item {
            id: recordButton
            width: 36
            height: 36
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                id: recordDot
                width: 16
                height: 16
                radius: 8
                anchors.centerIn: parent
                color: m_camera_is_currently_recording ? "red" : "transparent"
                border.width: 2
                border.color: m_camera_is_currently_recording ? "red" : (settings.osd_top_bar_text_color || settings.color_text)
            }

            MouseArea {
                anchors.fill: parent
                onClicked: toggle_recording()
                preventStealing: true
            }
        }

        Item {
            id: infoArea
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.right: recordButton.left
            anchors.rightMargin: 20
            anchors.top: parent.top
            anchors.bottom: parent.bottom
        }

        Text {
            id: uplinkIcon
            text: "\uf519"
            color: airTemperatureWarningActive ? "red" : uplink_color()
            font.pixelSize: 16
            font.family: "Font Awesome 5 Free"
            verticalAlignment: Text.AlignVCenter
            anchors.left: infoArea.left
            anchors.leftMargin: 40
            anchors.top: parent.top
            anchors.topMargin: 10
            height: 24
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            visible: airTemperatureWarningActive
            text: "!"
            color: "red"
            font.pixelSize: 20
            font.bold: true
            font.family: linkFont
            anchors.left: uplinkIcon.right
            anchors.leftMargin: 4
            anchors.top: uplinkIcon.top
            height: uplinkIcon.height
            verticalAlignment: Text.AlignVCenter
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Row {
            id: topRow
            anchors.right: infoArea.right
            anchors.rightMargin: 0
            anchors.top: parent.top
            anchors.topMargin: 10
            height: 24
            spacing: 8

            Text {
                text: get_frequency_text()
                color: settings.osd_top_bar_text_color || settings.color_text
                font.pixelSize: 16
                font.family: linkFont
                verticalAlignment: Text.AlignVCenter
                style: Text.Outline
                styleColor: settings.color_glow
            }

            Text {
                text: get_bitrate_text()
                color: bitrate_color(m_camera_stream_model.curr_set_and_measured_bitrate_mismatch)
                font.pixelSize: 16
                font.family: linkFont
                verticalAlignment: Text.AlignVCenter
                style: Text.Outline
                styleColor: settings.color_glow
            }
        }

        Row {
            id: rcRow
            anchors.right: infoArea.right
            anchors.rightMargin: 0
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            spacing: 2
            height: 14

            Row {
                id: rcBlocks
                spacing: rcRow.spacing
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: rcBlockCount
                    delegate: Item {
                        width: rcBlockWidth + rcBlockSkew
                        height: rcBlockHeight
                        property bool isActive: rc_rssi_is_valid() && rc_rssi_percentage >= rcBlockThresholds[index]
                        property color shapeColor: settings.osd_top_bar_text_color || settings.color_shape

                        Rectangle {
                            visible: useSimpleBlocks
                            width: rcBlockWidth
                            height: rcBlockHeight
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
                                PathLine { x: rcBlockSkew; y: 0 }
                                PathLine { x: rcBlockWidth + rcBlockSkew; y: 0 }
                                PathLine { x: rcBlockWidth; y: height }
                                PathLine { x: 0; y: height }
                            }
                        }
                    }
                }
            }
        }
    }
}

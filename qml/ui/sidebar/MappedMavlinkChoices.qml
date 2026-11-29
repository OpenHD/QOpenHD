import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import QtQuick.Controls.Material 2.12

import Qt.labs.settings 1.0

import OpenHD 1.0

import "../elements"

Item {
    id: mappedMavlinkChoices


    ListModel{
        id: elements_model_brightness
        //ListElement {value: 0; verbose:"0%"}
        //ListElement {value: 25; verbose:"25%"}
        //ListElement {value: 50; verbose:"50%"}
        ListElement {value: 75; verbose:"75%"}
        ListElement {value: 95; verbose:"95%"}
        ListElement {value: 98; verbose:"98%"}
        ListElement {value: 100; verbose:"100%\n(Default)"}
        ListElement {value: 102; verbose:"102%"}
        ListElement {value: 105; verbose:"105%"}
        ListElement {value: 125; verbose:"125%"}
        //ListElement {value: 150; verbose:"150%"}
        //ListElement {value: 175; verbose:"175%"}
        //ListElement {value: 200; verbose:"200%"}
    }
    ListModel{
        id: elements_model_saturation
        ListElement {value: 50; verbose:"50%"}
        ListElement {value: 75; verbose:"75%"}
        ListElement {value: 90; verbose:"90%"}
        ListElement {value: 100; verbose:"100%\n(Default)"}
        ListElement {value: 110; verbose:"110%"}
        ListElement {value: 125; verbose:"125%"}
        ListElement {value: 150; verbose:"150%"}
    }
    ListModel{
        id: elements_model_contrast
        ListElement {value: 50; verbose:"50%"}
        ListElement {value: 75; verbose:"75%"}
         ListElement {value: 90; verbose:"90%"}
        ListElement {value: 100; verbose:"100%\n(Default)"}
        ListElement {value: 125; verbose:"125%"}
        ListElement {value: 150; verbose:"150%"}
    }
    ListModel{
        id: elements_model_sharpness
        ListElement {value: 50; verbose:"50%"}
        ListElement {value: 75; verbose:"75%"}
        ListElement {value: 90; verbose:"90%"}
        ListElement {value: 100; verbose:"100%\n(Default)"}
        ListElement {value: 110; verbose:"110%"}
        ListElement {value: 125; verbose:"125%"}
        ListElement {value: 150; verbose:"150%"}
    }
    ListModel{
        id: elements_model_rotation
        ListElement {value: 50; verbose:"50%"}
        ListElement {value: 75; verbose:"75%"}
        ListElement {value: 90; verbose:"90%"}
        ListElement {value: 100; verbose:"100%\n(Default)"}
        ListElement {value: 110; verbose:"110%"}
        ListElement {value: 125; verbose:"125%"}
        ListElement {value: 150; verbose:"150%"}
    }
    ListModel{
        id: elements_model_on_off
        ListElement {value: 0; verbose:"OFF"}
        ListElement {value: 1; verbose:"ON"}
    }
    ListModel{
        id: elements_model_libcamera_impl
        ListElement {value: 0; verbose:"libcamerasrc\n(GStreamer)"}
        ListElement {value: 1; verbose:"libcamera\n(native)"}
    }
    ListModel{
        id: elements_model_air_recording
        ListElement {value: 0; verbose:"ALWAYS\nOFF"}
        ListElement {value: 1; verbose:"ALWAYS\nON"}
        ListElement {value: 2; verbose:"AUTO\n(WHEN ARMED)"}
    }
    ListModel{
        id: elements_model_hotspot
        ListElement {value: 0; verbose:"AUTO\n(WHEN DISARMED)"}
        ListElement {value: 1; verbose:"ALWAYS\nOFF"}
        ListElement {value: 2; verbose:"ALWAYS\nON"}
    }
    ListModel{
        id: elements_model_wifi_mode
        ListElement {value: 0; verbose:"WIFI\nOFF"}
        ListElement {value: 1; verbose:"HOTSPOT"}
        ListElement {value: 2; verbose:"CLIENT"}
    }
    ListModel{
        id: elements_model_tx_power_level
        ListElement {value: 20; verbose:"20%"}
        ListElement {value: 40; verbose:"40%"}
        ListElement {value: 60; verbose:"60%"}
        ListElement {value: 80; verbose:"80%"}
        ListElement {value: 100; verbose:"100%"}
    }
    ListModel {
        id: elements_model_streaming_format
        ListElement {value: 0; verbose: "H.264"}
        ListElement {value: 1; verbose: "H.265"}
    }
    ListModel{
        id: elements_model_camera_rotation_degree
        ListElement {value: 0; verbose:"0 deg (default)"}
        ListElement {value: 90; verbose:"90 deg"}
        ListElement {value: 180; verbose:"180 deg"}
        ListElement {value: 270; verbose:"270 deg"}
    }
    ListModel{
        id: elements_model_camera_rotation_flip
        ListElement {value: 0; verbose:"0°\n(Default)"}
        ListElement {value: 1; verbose:"Horizontal mirror"}
        ListElement {value: 2; verbose:"Vertical flip"}
        ListElement {value: 3; verbose:"Both (180°)"}
    }

    ListModel{
        id: elements_model_undefined
        ListElement {value: 0; verbose:"0\nUNDEFINED"}
        ListElement {value: 1; verbose:"1\nUNDEFINED"}
        ListElement {value: 2; verbose:"2\nUNDEFINED"}
    }

    // NOTE: This is for a string param !
    ListModel{
        id: elements_model_camera_resolution_bup
        ListElement {value: "640x480@60"; verbose:"VGA 4:3\n60fps"}
        ListElement {value: "1280x720@60"; verbose:"HD 16:9\n60fps"}
        ListElement {value: "1920x1080@30"; verbose:"FHD 16:9\n30fps"}
    }
    ListModel{
        id: elements_model_camera_resolution_dynamic
    }
    // Built dynamically depending on the used camera
    function get_camera_resolution_model(){
        var metadata = _airCameraSettingsModel.get_ui_metadata("RESOLUTION_FPS");
        if (metadata.fromDevice && metadata.control === "dropdown" && metadata.values) {
            elements_model_camera_resolution_dynamic.clear();
            for (var n=0; n<metadata.values.length; ++n)
                elements_model_camera_resolution_dynamic.append({value: String(metadata.values[n]), verbose: String(metadata.keys[n])});
            return elements_model_camera_resolution_dynamic;
        }
        if(_cameraStreamModelPrimary.camera_type<0){
            return elements_model_camera_resolution_bup;
        }
        var supported_resolutions=_cameraStreamModelPrimary.get_supported_resolutions();
        if (_airCameraSettingsModel.param_int_exists("RK_CAM_MODE")) {
            var mode = _airCameraSettingsModel.get_cached_int("RK_CAM_MODE");
            var id = mode === 0 ? "RK_FMT_FULL" : mode === 1 ? "RK_FMT_CROP" : "RK_FMT_HDR";
            // The air unit supplies the actual pipeline choices. An empty list
            // must not fall back to unrelated static resolutions.
            supported_resolutions = _airCameraSettingsModel.param_string_exists(id) ?
                        _airCameraSettingsModel.get_cached_string(id).split(";").filter(function(x) { return x.length > 0; }) : [];
        }
        if (_airCameraSettingsModel.param_int_exists("ARDUCAM_HDR") &&
                _airCameraSettingsModel.get_cached_int("ARDUCAM_HDR") === 1)
            supported_resolutions = ["1280x720@30", "1920x1080@30"];
        elements_model_camera_resolution_dynamic.clear()
        for (var i=0; i<supported_resolutions.length; i++) {
            var format = String(supported_resolutions[i]);
            var parts = format.split("@");
            var label = parts[0].split("x")[1] + "p\n" + parts[1] + "fps";
            if (_airCameraSettingsModel.param_int_exists("RK_CAM_MODE") &&
                    _airCameraSettingsModel.get_cached_int("RK_CAM_MODE") === 2 && parts[0] === "1280x720")
                label += "\nExperimental crop";
            elements_model_camera_resolution_dynamic.append({value: format, verbose: label});
        }
        return elements_model_camera_resolution_dynamic;
    }

    // Built dynamically depending on the settings
    // 5700,5745,5785,5825,5865,5260,5280
    ListModel{
        id: frequencies_model
        ListElement {value: 5700; verbose:"5700Mhz\nOHD 1"}
        ListElement {value: 5745; verbose:"5745Mhz\nOHD 2"}
        ListElement {value: 5785; verbose:"5785Mhz\nOHD 3"}
        ListElement {value: 5825; verbose:"5825Mhz\nOHD 4"}
        ListElement {value: 5865; verbose:"5865Mhz\nOHD 5"}
        ListElement {value: 5260; verbose:"5260Mhz\nOHD 6"}
        ListElement {value: 5280; verbose:"5280Mhz\nOHD 7"}
    }
    ListModel{
        id: frequencies_model_with_5180mhz_lowband
        ListElement {value: 5180; verbose:"5180Mhz\n{CUSTOM LB}"}
        ListElement {value: 5220; verbose:"5220Mhz\n{CUSTOM LB}"}
        ListElement {value: 5260; verbose:"5260Mhz\n{CUSTOM LB}"}
        ListElement {value: 5300; verbose:"5300Mhz\n{CUSTOM LB}"}
        //
        ListElement {value: 5700; verbose:"5700Mhz\nOHD 1"}
        ListElement {value: 5745; verbose:"5745Mhz\nOHD 2"}
        ListElement {value: 5785; verbose:"5785Mhz\nOHD 3"}
        ListElement {value: 5825; verbose:"5825Mhz\nOHD 4"}
        ListElement {value: 5865; verbose:"5865Mhz\nOHD 5"}
        ListElement {value: 5260; verbose:"5260Mhz\nOHD 6"}
        ListElement {value: 5280; verbose:"5280Mhz\nOHD 7"}
    }
    ListModel{
        id: elements_model_channel_width
    }
    function rebuildChannelWidths() {
        elements_model_channel_width.clear();
        if (_wbLinkSettingsHelper.supports_10mhz)
            elements_model_channel_width.append({value: 10, verbose: "10Mhz"});
        elements_model_channel_width.append({value: 20, verbose: "20Mhz"});
        elements_model_channel_width.append({value: 40, verbose: "40Mhz\n(HIGH BW)"});
    }
    Component.onCompleted: rebuildChannelWidths()
    Connections {
        target: _wbLinkSettingsHelper
        function onSupports_10mhzChanged() { rebuildChannelWidths(); }
    }
    ListModel { id: supported_frequencies_model }

    function get_frequency_model() {
        supported_frequencies_model.clear();
        var frequencies = _frequencyHelper.get_frequencies(settings.qopenhd_frequency_filter_selection);
        var metadata = _ohdSystemAirSettingsModel.get_ui_metadata("WB_FREQUENCY");
        if (!metadata.fromDevice) metadata = _ohdSystemGroundSettings.get_ui_metadata("WB_FREQUENCY");
        for (var i = 0; i < frequencies.length; ++i) {
            if (metadata.fromDevice && metadata.values && metadata.values.indexOf(frequencies[i]) < 0) continue;
            supported_frequencies_model.append({
                value: frequencies[i],
                verbose: _frequencyHelper.get_frequency_description(frequencies[i])
            });
        }
        return supported_frequencies_model;
    }
    ListModel{
        id: elements_model_rate
        ListElement {value: 0; verbose:"MCS0\n(LONG RANGE)"}
        ListElement {value: 1; verbose:"MCS1\n(RANGE)"}
        ListElement {value: 2; verbose:"MCS2\n(QUALITY)"}
        ListElement {value: 8; verbose:"MCS8\n(2SS PARTIAL 0)"}
        ListElement {value: 9; verbose:"MCS9\n(2SS PARTIAL 1)"}
        ListElement {value: 10; verbose:"MCS10\n(2SS PARTIAL 2)"}
    }


    ListModel { id: gx_choices }
    function gx_model(param_id) {
        gx_choices.clear();
        var values = [];
        var labels = [];
        if (param_id === "GX_DAYNIGHT") {
            values = [0, 1, 2]; labels = ["Day / IR-cut", "Night / clear", "External trigger"];
        } else if (param_id === "GX_EXPOSURE" || param_id === "GX_WB_MODE") {
            values = [2, 0]; labels = ["Auto", "Manual"];
        } else if (param_id === "GX_IRCUT_DIR") {
            values = [0, 1]; labels = ["Normal", "Reversed"];
        } else if (param_id === "GX_IRCUT_TIMER") {
            values = [0, 1]; labels = ["Off", "On"];
        } else if (param_id === "GX_AE_STRATEGY") {
            values = [0, 1]; labels = ["Highlight priority", "Shadow priority"];
        } else if (param_id === "GX_GAIN" || param_id === "GX_AE_MAX_GAIN") {
            values = [0, 30, 60, 90, 120, 180, 240, 300, 360, 420, 453, 480, 540, 600, 660, 720];
        } else if (param_id === "GX_SHUTTER_US" || param_id === "GX_AE_MAX_US") {
            values = [100, 250, 500, 1000, 2000, 4000, 8000, 10000, 16666, 20000, 33333];
        } else if (param_id === "GX_WB_RED" || param_id === "GX_WB_BLUE") {
            values = [0, 128, 256, 512, 768, 1024, 1536, 2048, 3072, 4095];
        } else if (param_id === "GX_GAMMA") {
            values = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
            labels = ["Linear", "Default", "1.6", "1.8", "2.0", "2.2", "Style 1", "Style 2", "Style 3", "Style 4", "Style 5", "Style 6"];
        } else if (param_id === "GX_SATURATION" || param_id === "GX_CONTRAST" || param_id === "GX_HUE") {
            values = [0, 10, 25, 40, 50, 60, 75, 90, 100];
        } else {
            values = [0, 16, 32, 48, 64, 96, 128, 160, 192, 224, 255];
        }
        for (var i = 0; i < values.length; ++i) {
            var label = labels.length ? labels[i] : String(values[i]);
            if (param_id === "GX_GAIN" || param_id === "GX_AE_MAX_GAIN") label = (values[i] / 10).toFixed(1) + " dB";
            if (param_id === "GX_SHUTTER_US" || param_id === "GX_AE_MAX_US") label = (values[i] / 1000).toFixed(2) + " ms";
            gx_choices.append({value: values[i], verbose: label});
        }
        return gx_choices;
    }
    ListModel { id: readout_modes }
    function get_readout_modes() {
        readout_modes.clear();
        readout_modes.append({value: 0, verbose: "Full frame"});
        readout_modes.append({value: 1, verbose: "Crop"});
        var hdr = _airCameraSettingsModel.param_string_exists("RK_FMT_HDR") &&
                _airCameraSettingsModel.get_cached_string("RK_FMT_HDR").length > 0;
        if (hdr) readout_modes.append({value: 2, verbose: "HDR"});
        return readout_modes;
    }
    ListModel {
        id: arducam_hdr_modes
        ListElement { value: 0; verbose: "Standard" }
        ListElement { value: 1; verbose: "3-exposure HDR (experimental)" }
    }
      ListModel {
          id: arducam_ae_modes
          ListElement { value: 0; verbose: "Auto" }
          ListElement { value: 1; verbose: "Manual" }
      }
    property var metadataModels: ({})
      ListModel {
          id: arducam_ae_profiles
          ListElement { value: 0; verbose: "Normal" }
          ListElement { value: 1; verbose: "Sport (2 ms shutter)" }
          ListElement { value: 2; verbose: "Fly (ground priority, experimental)" }
      }
    function metadata_model(param_id) {
        var aliases = {ROTATION: "ROTATION_DEG", CHANNEL_WIDTH: "WB_CHANNEL_W", RATE: "WB_MCS_INDEX"};
        var id = aliases[param_id] || param_id;
        var providers = [_airCameraSettingsModel, _ohdSystemAirSettingsModel, _ohdSystemGroundSettings];
        for (var p=0; p<providers.length; ++p) {
            var metadata = providers[p].get_ui_metadata(id);
            if (!metadata.values || !metadata.keys) continue;
            var key = String(p) + "/" + id;
            var fingerprint = JSON.stringify([metadata.values, metadata.keys]);
            var cached = metadataModels[key];
            if (!cached) {
                cached = {model: Qt.createQmlObject('import QtQuick 2.12; ListModel { dynamicRoles: true }', mappedMavlinkChoices), fingerprint: ""};
                metadataModels[key] = cached;
            }
            if (cached.fingerprint !== fingerprint) {
                cached.model.clear();
                for (var i=0; i<metadata.values.length; ++i)
                    cached.model.append({value: metadata.values[i], verbose: String(metadata.keys[i])});
                cached.fingerprint = fingerprint;
            }
            return cached.model;
        }
        return null;
    }
    ListModel { id: cameraGammaPresets }
    ListModel {
        id: detectionModels
        ListElement { value: 0; verbose: qsTr("320 Fast") }
        ListElement { value: 1; verbose: qsTr("640 Detail") }
    }
    ListModel {
        id: detectors
        ListElement { value: 0; verbose: "YOLOv5n" }
        ListElement { value: 1; verbose: "NanoDet+" }
    }
    ListModel {
        id: detectionFilters
        ListElement { value: 0; verbose: qsTr("All") }
        ListElement { value: 1; verbose: qsTr("People") }
        ListElement { value: 2; verbose: qsTr("Cars") }
        ListElement { value: 3; verbose: qsTr("Items") }
    }
    function get_model(param_id){
        if (param_id === "NPU_MODEL") return detectionModels;
        if (param_id === "NPU_DETECTOR") return detectors;
        if (param_id === "NPU_FILTER") return detectionFilters;
        if (param_id === "RESOLUTION_FPS" || param_id === "SENSOR_MODE") return get_camera_resolution_model();
        if (param_id === "FREQUENCY") return get_frequency_model();
        if (param_id === "ISP_GAMMA") {
            if (!cameraGammaPresets.count) {
                cameraGammaPresets.append({value: 0, verbose: qsTr("Camera default")});
                for (var gamma = 50; gamma <= 200; gamma += 10)
                    cameraGammaPresets.append({value: gamma, verbose: gamma + "%"});
            }
            return cameraGammaPresets;
        }
        var resolved = metadata_model(param_id);
        if (resolved) return resolved;
        if (param_id === "RK_CAM_MODE") return get_readout_modes();
        if (param_id === "ARDUCAM_HDR") return arducam_hdr_modes;
        if (param_id === "ISP_WB_AUTO") return elements_model_on_off;
         if (param_id === "ISP_AE_MODE") return arducam_ae_modes;
          if (param_id === "ISP_AE_PROFILE") return arducam_ae_profiles;
        if (param_id.indexOf("GX_") === 0) return gx_model(param_id);
        if(param_id=="BRIGHTNESS"){
            return elements_model_brightness;
        }else if(param_id=="SATURATION"){
            return elements_model_saturation;
        }else if(param_id=="CONTRAST"){
            return elements_model_contrast;
        }else if(param_id=="SHARPNESS"){
            return elements_model_sharpness;
        }else if(param_id=="ROTATION"){
            return elements_model_rotation;
        }else if(param_id=="ENABLE_JOY_RC"){
            return elements_model_on_off;
        }else if(param_id=="AIR_RECORDING_E"){
            return elements_model_air_recording;
        }else if(param_id=="WIFI_HOTSPOT_E"){
            return elements_model_hotspot
        }else if(param_id=="WIFI_MODE"){
            return elements_model_wifi_mode
        }else if(param_id=="TX_PWR_LVL"){
            return elements_model_tx_power_level
        }else if(param_id=="VIDEO_CODEC"){
            return elements_model_streaming_format
        }else if(param_id=="ROTATION_DEG"){
            return elements_model_camera_rotation_degree
        }else if(param_id=="ROTATION_FLIP"){
            return elements_model_camera_rotation_flip
        }else if(param_id=="LIBCAMERA_IMPL"){
            return elements_model_libcamera_impl
        }else if(param_id=="SENSOR_MODE"){
            return get_camera_resolution_model();
        }else if(param_id=="RESOLUTION_FPS"){
            return get_camera_resolution_model();
        }else if(param_id=="FREQUENCY"){
            return get_frequency_model();
        }else if(param_id=="CHANNEL_WIDTH"){
            return elements_model_channel_width;
        }else if(param_id=="RATE"){
            return elements_model_rate;
        }
        return elements_model_undefined;
    }

}

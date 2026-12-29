import QtQuick 2.15
import QtTest 1.2
import "../qml/ui/configpopup/openhd_settings"

Item {
    width: 720; height: 900
    property var settings: ({dev_simulate_wifibroadcast_link:false, qopenhd_frequency_filter_selection:0})
    property var settings_form: ({accentColor:"red",darkMode:false,errorColor:"red",goodColor:"green",lineColor:"gray",
        panelBackground:"white",panelBackgroundRaised:"white",primaryText:"black",secondaryText:"gray",showAdvancedSettings:false})
    property var _ohdSystemAir: ({is_alive:true, curr_mcs_index:2, curr_channel_mhz:5745, curr_channel_width_mhz:40})
    property var _ohdSystemGround: ({is_alive:true, curr_channel_mhz:5745, curr_channel_width_mhz:40})
    property var _wifi_card_air: ({card_type_as_string:"RTL8812EU"})
    property var _qopenhd: ({debugMenuPreview:false})
    property var writes: []
    component Model: QtObject {
        property int update_count: 0
        property bool has_params_fetched: true
        property bool ui_is_busy: false
        property string failId: ""
        property var values: ({})
        signal parameterWriteFinished(string id, bool success)
        function system_is_alive() { return true }
        function param_int_exists(id) { return values[id] !== undefined }
        function get_cached_int(id) { return param_int_exists(id) ? values[id] : -1 }
        function get_ui_metadata(id) { return {control:"toggle"} }
        function try_set_param_int_async(id, v, log) {
            writes.push(id)
            if (id !== failId) { values[id] = v; update_count++ }
            parameterWriteFinished(id, id !== failId)
        }
    }
    property Model _ohdSystemGroundSettings: Model { id: ground }
    property Model _ohdSystemAirSettingsModel: Model { id: air }
    WaveLinkCard {
        id: card
        width: 640
        air: _ohdSystemAirSettingsModel
        ground: _ohdSystemGroundSettings
        airAlive: true
        groundAlive: true
        localExpanded: true
    }
    TestCase {
        name: "AdaptiveFeedback"; when: windowShown
        function test_smartlink() {
            air.values = {WAVE_MAX_KBITS:30000, V_AUTO_BITRATE:0}
            air.update_count++
            wait(80)
            var toggle = findChild(card, "switch_V_AUTO_BITRATE")
            verify(toggle.visible && toggle.enabled)
            mouseClick(toggle)
            tryCompare(toggle, "checked", true)
            compare(writes.join(","), "V_AUTO_BITRATE")
            air.failId = "V_AUTO_BITRATE"
            mouseClick(toggle)
            tryCompare(toggle, "checked", true)
            card.sample = ({passive:true,cards:[],recovered:0})
            verify(!toggle.enabled)
        }
    }
}

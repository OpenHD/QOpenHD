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
    WifiBroadcastLinkCard {
        id: card; width: 640; height: implicitHeight
        host: ({usageFor:function(){return null},showIndividualLinkUsage:false,linkRouted:function(){return true},
            formatFrequency:function(){return "5745"}})
    }
    TestCase {
        name: "AdaptiveFeedback"; when: windowShown
        property var toggle
        function locate(item, key) {
            if (item.paramId === key) return item
            for (var i = 0; i < item.children.length; ++i) {
                var result = locate(item.children[i], key)
                if (result) return result
            }
        }
        function init() {
            ground.values = {WB_FAST_REPAIR:0, WB_AUTO_RATE:0, WB_UART_FB:0, OHD_UART_EN:0, WB_PASSIVE_MODE:0}
            air.values = {WB_REPAIR_CAP:1, WB_AUTO_CAP:1, WB_UART_CAP:1, OHD_UART_EN:1, V_AUTO_BITRATE:0}
            ground.failId = ""
            air.failId = ""
            ground.update_count++
            air.update_count++
            writes = []
            toggle = findChild(card, "adaptiveLinkSwitch")
            verify(!!toggle)
            wait(40)
        }
        function test_one_click() {
            verify(toggle.visible && toggle.enabled)
            mouseClick(toggle)
            tryCompare(ground.values, "WB_AUTO_RATE", 1)
            compare(writes.join(","), "V_AUTO_BITRATE,WB_FAST_REPAIR,WB_AUTO_RATE")
            verify(toggle.checked)
            verify(!locate(card, "WB_FAST_REPAIR"))
            mouseClick(toggle)
            compare(ground.values.WB_AUTO_RATE, 0)
            tryCompare(ground.values, "WB_FAST_REPAIR", 0)
            compare(writes.slice(-2).join(","), "WB_AUTO_RATE,WB_FAST_REPAIR")
            compare(air.values.V_AUTO_BITRATE, 1)
            verify(!toggle.checked)
        }
        function test_drag() {
            air.values.V_AUTO_BITRATE = 1
            air.update_count++
            ground.update_count++
            var indicator = toggle.indicator
            mouseDrag(toggle, indicator.x + indicator.width * 0.2,
                      indicator.y + indicator.height / 2, indicator.width * 0.7, 0)
            tryCompare(ground.values, "WB_AUTO_RATE", 1, 1500)
            mouseDrag(toggle, indicator.x + indicator.width * 0.8,
                      indicator.y + indicator.height / 2, -indicator.width * 0.7, 0)
            tryCompare(ground.values, "WB_AUTO_RATE", 0, 1500)
            tryCompare(ground.values, "WB_FAST_REPAIR", 0)
        }

        function test_no_unnecessary_writes() {
            air.values.V_AUTO_BITRATE = 1
            air.update_count++
            ground.update_count++
            mouseClick(toggle)
            tryCompare(ground.values, "WB_AUTO_RATE", 1)
            compare(writes.join(","), "WB_FAST_REPAIR,WB_AUTO_RATE")
        }
        function test_legacy_repair_only() {
            ground.values.WB_FAST_REPAIR = 1
            ground.update_count++
            verify(toggle.checked)
            compare(toggle.text, "Partial")
            mouseClick(toggle)
            compare(ground.values.WB_FAST_REPAIR, 0)
            compare(writes.join(","), "WB_FAST_REPAIR")
        }
        function test_rollback() {
            ground.failId = "WB_AUTO_RATE"
            mouseClick(toggle)
            tryCompare(toggle, "checked", false)
            compare(ground.values.WB_FAST_REPAIR, 0)
            compare(writes.join(","), "V_AUTO_BITRATE,WB_FAST_REPAIR,WB_AUTO_RATE,WB_FAST_REPAIR")
        }
        function test_failed_disable() {
            mouseClick(toggle)
            tryCompare(ground.values, "WB_AUTO_RATE", 1)
            ground.failId = "WB_FAST_REPAIR"
            mouseClick(toggle)
            tryCompare(toggle, "text", "Partial")
            ground.failId = ""
            mouseClick(toggle)
            compare(ground.values.WB_FAST_REPAIR, 0)
        }
        function test_failed_prerequisite() {
            ground.failId = "WB_FAST_REPAIR"
            mouseClick(toggle)
            tryCompare(toggle, "checked", false)
            compare(writes.join(","), "V_AUTO_BITRATE,WB_FAST_REPAIR")
            compare(ground.values.WB_AUTO_RATE, 0)
            ground.failId = ""
            mouseClick(toggle)
            tryCompare(ground.values, "WB_AUTO_RATE", 1)
        }
        function test_blocks_incompatible() {
            ground.values.WB_PASSIVE_MODE = 1
            ground.update_count++
            verify(!toggle.enabled)
            ground.values.WB_PASSIVE_MODE = 0
            ground.update_count++
            air.values.WB_AUTO_CAP = 0
            air.update_count++
            verify(!toggle.enabled)
            ground.values.WB_AUTO_RATE = 1
            ground.update_count++
            verify(toggle.enabled)
            mouseClick(toggle)
            compare(ground.values.WB_AUTO_RATE, 0)
        }
        function test_uart() {
            ground.values.WB_FAST_REPAIR = 1
            ground.update_count++
            var uart = locate(card, "WB_UART_FB")
            verify(uart.visible && !uart.editorEnabled)
            ground.values.OHD_UART_EN = 1
            ground.update_count++
            verify(uart.editorEnabled)
            wait(40)
            mouseClick(uart.focusControl.parent.children[1])
            compare(uart.cachedValue, 1)
            ground.values.OHD_UART_EN = 0
            ground.update_count++
            verify(uart.editorEnabled)
            mouseClick(uart.focusControl.parent.children[0])
            compare(uart.cachedValue, 0)
        }
    }
}

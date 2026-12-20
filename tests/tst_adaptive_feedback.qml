import QtQuick 2.12
import QtTest 1.2
import "../qml/ui/configpopup/openhd_settings"
Item {
 width: 720; height: 900
 property var settings: ({dev_simulate_wifibroadcast_link:true, qopenhd_frequency_filter_selection:0})
 property var settings_form: ({accentColor:"red",darkMode:false,errorColor:"red",goodColor:"green",lineColor:"gray",panelBackground:"white",panelBackgroundRaised:"white",primaryText:"black",secondaryText:"gray",showAdvancedSettings:false})
 property var _ohdSystemAir: ({is_alive:true, onboard_uptime_ms:0})
 property var _ohdSystemGround: ({is_alive:true})
 property var _wifi_card_air: ({card_type_as_string:"RTL8812EU"})
 property var _qopenhd: ({debugMenuPreview:false})
 property QtObject _ohdSystemGroundSettings: QtObject {
   property int update_count: 0
   property int value: 0
   property int passive: 0
   property int autoValue: 0
   property int uart: 0
   property int port: 0
   function system_is_alive(){return false}
   function param_int_exists(id){return ["WB_FAST_REPAIR","WB_AUTO_RATE","WB_UART_FB","OHD_UART_EN"].indexOf(id)>=0}
   function get_cached_int(id){return id==="WB_UART_FB"?uart:id==="OHD_UART_EN"?port:id==="WB_PASSIVE_MODE"?passive:(id==="WB_AUTO_RATE"?autoValue:value)}
   function get_ui_metadata(id){return {control:"toggle"}}
   function try_set_param_int_async(id,v,x){ if(id==="WB_FAST_REPAIR"){value=v;update_count++} else if(id==="WB_AUTO_RATE"){autoValue=v;update_count++} else if(id==="WB_UART_FB"){uart=v;update_count++} }
 }
 property QtObject _ohdSystemAirSettingsModel: QtObject {
   property int update_count: 0
   property bool cap: false; property bool has_params_fetched: false
   function system_is_alive(){return false}
   function param_int_exists(id){return (["WB_REPAIR_CAP","WB_AUTO_CAP","WB_UART_CAP","OHD_UART_EN"].indexOf(id)>=0) && cap}
   property int dynamicRate: 0
   function get_cached_int(id){return id==="VARIABLE_BITRATE"?dynamicRate:1}
   function get_ui_metadata(id){return {}}
 }
 WifiBroadcastLinkCard {id: card; width: 640; height:800; host: ({usageFor:function(){return null},showIndividualLinkUsage:false,linkRouted:function(){return true},formatFrequency:function(){return "5805"}})}
 TestCase {
 name:"FastRepair"; when:windowShown
 function locate(item, key) {
   if(item.paramId===key)return item
   for(var i=0;i<item.children.length;i++){var r=locate(item.children[i],key);if(r)return r}
 }
 function test_toggle(){
   var ui=locate(card,"WB_FAST_REPAIR")
   var auto=locate(card,"WB_AUTO_RATE");verify(!auto.visible)
   verify(!!ui); verify(ui.visible); verify(!ui.editorEnabled)
   _ohdSystemAirSettingsModel.cap=true; _ohdSystemAirSettingsModel.update_count++
   verify(ui.editorEnabled); mouseClick(ui.focusControl.parent.children[1]);compare(ui.cachedValue,1)
   verify(auto.visible);verify(!auto.editorEnabled)
   _ohdSystemAirSettingsModel.dynamicRate=1; _ohdSystemAirSettingsModel.update_count++
   verify(auto.editorEnabled);wait(50);mouseClick(auto.focusControl.parent.children[1]);compare(auto.cachedValue,1)
   mouseClick(auto.focusControl.parent.children[0]);compare(auto.cachedValue,0)
   var uart=locate(card,"WB_UART_FB"); verify(uart.visible); verify(!uart.editorEnabled)
   _ohdSystemGroundSettings.port=1; _ohdSystemGroundSettings.update_count++
   verify(uart.editorEnabled);wait(30);mouseClick(uart.focusControl.parent.children[1]);compare(uart.cachedValue,1)
   _ohdSystemGroundSettings.port=0; _ohdSystemGroundSettings.update_count++
   verify(uart.editorEnabled);mouseClick(uart.focusControl.parent.children[0]);compare(uart.cachedValue,0)
   _ohdSystemAirSettingsModel.cap=false; _ohdSystemAirSettingsModel.update_count++
   verify(ui.editorEnabled); mouseClick(ui.focusControl.parent.children[0]);compare(ui.cachedValue,0);verify(!ui.editorEnabled)
   _ohdSystemGroundSettings.passive=1; _ohdSystemAirSettingsModel.cap=true; _ohdSystemGroundSettings.update_count++
   verify(!ui.editorEnabled)
 }
 }
}

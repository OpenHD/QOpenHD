import QtQuick 2.12
import QtTest 1.2
import "../../qml/ui/widgets/WaveHud.js" as Hud
import "../../qml/ui/configpopup/openhd_settings" as Cards

Item {
    width: 720; height: 840
    QtObject {
        id: source
        property int update_count: 0
        property bool ui_is_busy: false
        property bool has_params_fetched: true
        property int writes: 0
        property int last: -1
        function system_is_alive() { return true }
        function param_int_exists(key) { return true }
        function get_cached_int(key) {
            return ({"WAVE_CUR_CH":149,"WAVE_CHANNEL":149,"WAVE_SMART":0,
                     "WAVE_MAX_KBITS":30000,"WAVE_LOSS_BP":100,"WAVE_PWR_IDX":8,"WAVE_MCS":5})[key] || 0
        }
        function get_ui_metadata(key) { return {control:"slider", minimum:0, maximum:key === "WAVE_MCS" ? 5 : 30000} }
        function try_set_param_int_async(key, value, notify) { writes++; last = value }
    }
    Cards.WaveLinkCard {
        id: card
        width: 600
        air: source; ground: source; airAlive: true; groundAlive: true
        sample: ({video:true, loss:1.04, recovered:39, mcs:5, width:40,
                  cards:[{fresh:true,rssi:-47,snr:29.5,seen:1983,video:1800,parity:108},
                         {fresh:true,rssi:-57,snr:22,seen:1800,video:74,parity:5}]})
    }
    TestCase {
        name: "Wave"; when: windowShown
        function test_card() {
            compare(card.profile,"MCS 5 · 40 MHz")
            compare(card.activeCards,2)
            card.transmitter = ({link_smart:1, link_parity:2})
            compare(card.parity,2)
            compare(card.smart,1)
            card.transmitter = null
            compare(Hud.best(card.rows, "rssi"), -47)
            compare(Hud.best(card.rows, "snr"), 29.5)
            compare(Hud.best([{fresh:false,rssi:-24}], "rssi"), -128)
            compare(Hud.loss(card.sample), "1.04%")
            compare(Hud.loss({}), "—")
            card.toggle()
            wait(100)
            var edit = findChild(card, "edit_WAVE_MCS")
            verify(edit && edit.enabled)
            edit.forceActiveFocus()
            edit.text = "6"
            verify(!edit.acceptableInput)
            edit.text = "3"
            keyClick(Qt.Key_Return)
            compare(source.writes,1)
            compare(source.last,3)
            card.preview = true
            verify(!edit.enabled)
            card.width = 300
            wait(80)
            verify(card.implicitHeight < 840)
            card.sample = ({})
            compare(card.profile,"—")
            compare(card.activeCards,0)
        }
    }
}

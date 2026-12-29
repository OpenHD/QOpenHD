"""Check the production Link page scroll geometry with deterministic transport cards."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

TEST = '''import QtQuick 2.12
import QtTest 1.2
Item {
    id: scene; width: 850; height: 300
    QtObject { id: _qopenhd; property bool debugMenuPreview: false }
    QtObject {
        id: settings_form
        property bool darkMode: true
        property bool showDeveloperSettings: true
        property color accentColor: "#278cff"
        property color primaryText: "white"
        property color secondaryText: "#aebdcb"
        property color panelBackgroundRaised: "#15283b"
        property color panelBackground: "#102235"
        property color lineColor: "#26394c"
        property color errorColor: "red"
        property color goodColor: "#4bdf90"
        function side_bar_regain_focus() {}
    }
    QtObject {
        id: settings
        property bool dev_show_link_routing: false
        property bool dev_show_link_usage: true
        property bool dev_simulate_wifibroadcast_link: false
        property bool dev_simulate_ethernet_link: false
        property bool dev_simulate_uart_link: false
        property int qopenhd_frequency_filter_selection: 0
    }
    QtObject {
        id: _ohdSystemAir
        property var wave_rx: ({})
        property bool is_alive: false
        property int primary_link_type: 0
        property int microhard_enabled: 0
        property bool artosyn_link_detected: false
        property int curr_channel_mhz: 5805
        property var link_usage: []
        property bool fleetcontrol_lte_active: false
        property int fleetcontrol_lte_max_kbit: 0
    }
    property var _ohdSystemGround: _ohdSystemAir
    QtObject { id: _wifi_card_air; property bool alive: true; property string card_type_as_string: "RTL" }
    property var _wifi_card_gnd0: _wifi_card_air
    QtObject { id: _mlrsController; property bool alive: false }
    QtObject {
        id: _ohdSystemAirSettingsModel
        property int update_count: 0
        property bool has_params_fetched: false
        property bool ui_is_busy: false
        function system_is_alive() { return false }
        property bool staleEthernet: false
        property bool multi: false
        property int ethernetValue: 0
        function param_int_exists(id) { return (staleEthernet && id === "ETH_LINK_EN") || (multi && id === "MULTI_LINK_EN") }
        function get_cached_int(id) { return id === "MULTI_LINK_EN" ? 1 : ethernetValue }
    }
    property var _ohdSystemGroundSettings: _ohdSystemAirSettingsModel
    QtObject { id: _wbLinkSettingsHelper; property int ui_rebuild_models: 0; property int curr_channel_mhz: 5805 }
    QtObject { id: _frequencyHelper; function get_frequencies(filter) { return [5805] } function get_frequency_description(value) { return String(value) } }
    LinkQuickPanel { id: page; anchors.fill: parent }
    TestCase {
        name: "LinkPageLayout"; when: windowShown
        function test_wave_card() {
            _ohdSystemAir.wave_rx = ({cards:[{fresh:true,seen:17,video:12,parity:2,rssi:-61,snr:18}],mcs:3,width:20,recovered:1,loss:2.5})
            wait(100)
            var cards = findChild(page, "linkTransportCards")
            var wave = cards.children[0].loadedCard
            compare(wave.objectName, "waveLinkCard")
            compare(wave.profile, "MCS 3 · 20 MHz")
            compare(wave.activeCards, 1)
            _ohdSystemAir.wave_rx = ({})
            wait(50)
            compare(cards.children[0].loadedCard.objectName, "waveLinkCard")
        }
        function test_developer_link_visibility() {
            settings_form.showDeveloperSettings=false
            _qopenhd.debugMenuPreview=true
            settings.dev_show_link_routing=true
            wait(30)
            compare(page.linkVisible("ethernet"),true)
            compare(page.linkVisible("wifi"),true)
            compare(page.linkVisible("fleetcontrol"),true)
            var kinds=["uart","microhard","artosyn","mlrs"]
            for(var i=0;i<kinds.length;i++) compare(page.linkVisible(kinds[i]),false,kinds[i])
            compare(findChild(page,"linkRoutingSection").visible,false)
            var cards=findChild(page,"linkTransportCards")
            compare(cards.children[0].loadedCard.objectName,"waveLinkCard")
            settings_form.showDeveloperSettings=true
            wait(30)
            compare(findChild(page,"linkRoutingSection").visible,true)
            for(var j=0;j<kinds.length;j++) compare(page.linkVisible(kinds[j]),true,kinds[j])
            _qopenhd.debugMenuPreview=false
            settings.dev_show_link_routing=false
        }
        function test_parameter_update_retains_active_card() {
            var cards = findChild(page, "linkTransportCards")
            var first = cards.children[0].loadedCard
            verify(first !== null)
            page.enterCard(0)
            _ohdSystemAirSettingsModel.update_count++
            compare(cards.children[0].loadedCard, first)
            compare(page.expandedCardIndex, 0)
            page.collapseCard(0)
        }
        function test_live_ethernet_overrides_cached_wifi() {
            settings_form.showDeveloperSettings=false
            _ohdSystemAirSettingsModel.staleEthernet=true
            _ohdSystemAirSettingsModel.update_count++
            _ohdSystemAir.is_alive=true
            _ohdSystemAir.primary_link_type=2
            _ohdSystemAir.link_usage=[{id:2,total_bps:13000000,capacity_bps:1000000000,categories:[]}]
            wait(60)
            compare(page.wifiActive(),false)
            compare(page.ethernetActive(),true)
            compare(page.linkRouted("wifi"),false)
            compare(page.linkRouted("ethernet"),true)
            var cards=findChild(page,"linkTransportCards")
            compare(cards.children[0].loadedCard.objectName,"testSimulatedLinkCard")
            compare(page.showIndividualLinkUsage,false)
            var scroll=findChild(page,"linkPageScroll")
            scroll.contentY=scroll.contentHeight-scroll.height
            wait(200)
            var track=findChild(page,"linkAllocationTrack")
            mouseClick(track)
            var popup=findChild(page,"linkAllocationPopup")
            tryCompare(popup,"visible",true)
            popup.close()
            scroll.contentY=0
            _ohdSystemAir.link_usage=[]
            compare(page.ethernetActive(),true)
            _ohdSystemAir.primary_link_type=1
            compare(page.wifiActive(),true)
            compare(page.ethernetActive(),false)
            _ohdSystemAirSettingsModel.multi=true
            _ohdSystemAirSettingsModel.ethernetValue=1
            _ohdSystemAirSettingsModel.update_count++
            compare(page.bothMultiEnabled,true)
            compare(page.linkRouted("ethernet"),true)
            compare(page.ethernetActive(),true)
            _ohdSystemAirSettingsModel.ethernetValue=0
            _ohdSystemAir.primary_link_type=2
            compare(page.linkRouted("ethernet"),false)
            _ohdSystemAirSettingsModel.multi=false
            _ohdSystemAirSettingsModel.staleEthernet=false
            _ohdSystemAirSettingsModel.update_count++
            _ohdSystemAir.is_alive=false
            _ohdSystemAir.primary_link_type=0
            settings_form.showDeveloperSettings=true
        }
        function test_normal_wave_usage() {
            settings_form.showDeveloperSettings=false
            _qopenhd.debugMenuPreview=false
            _ohdSystemAir.link_usage=[{id:1,total_bps:1000000,capacity_bps:40000000,categories:[]}]
            wait(60)
            var cards=findChild(page,"linkTransportCards")
            compare(cards.children[0].loadedCard.objectName,"waveLinkCard")
            compare(findChild(page,"totalLinkUsageSection").visible,true)
            compare(page.visibleReportedUsage.length,1)
            compare(page.visibleReportedUsage[0].id,1)
            compare(page.showIndividualLinkUsage,false)
            _ohdSystemAir.link_usage=[
                {id:1,total_bps:1000000,capacity_bps:40000000,categories:[{id:1,bps:900000},{id:4,bps:100000}]},
                {id:2,total_bps:2000000,capacity_bps:100000000,categories:[{id:1,bps:1900000},{id:4,bps:100000}]}]
            wait(60)
            compare(page.showIndividualLinkUsage,true)
            compare(page.totalUsage.total_bps,3000000)
            compare(page.totalUsage.capacity_bps,140000000)
            compare(page.totalUsage.categories[0].bps,2800000)
            _ohdSystemAir.link_usage=[{id:1,total_bps:1000000,capacity_bps:40000000,categories:[]}]
            wait(60)
            compare(page.showIndividualLinkUsage,false)
            settings_form.showDeveloperSettings=true
        }
        function test_scroll_geometry_data() {
            return [{tag:"normal-offline",w:750,h:300,live:false},
                    {tag:"normal-live",w:750,h:300,live:true},
                    {tag:"wide",w:1024,h:480,live:true},
                    {tag:"narrow",w:420,h:500,live:false}]
        }
        function test_scroll_geometry(data) {
            scene.width=data.w; scene.height=data.h
            _ohdSystemAir.link_usage=data.live ? [{id:1,total_bps:1000000,capacity_bps:40000000,categories:[]}] : []
            wait(220)
            var scroll=findChild(page,"linkPageScroll")
            var cards=findChild(page,"linkTransportCards")
            var usage=findChild(page,"totalLinkUsageSection")
            verify(scroll !== null && cards !== null && usage !== null)
            verify(scroll.height >= scene.height-20, "Usage must not consume a separate fixed viewport")
            verify(cards.height > 0)
            for (var i = 0; i < cards.children.length; ++i) {
                var cell = cards.children[i]
                if (cell.loadedCard)
                    verify(cell.height >= cell.loadedCard.implicitHeight, "Transport controls must retain their full height")
            }
            verify(usage.y >= cards.y+cards.height, "Usage must follow, never cover, transport controls")
            verify(scroll.contentHeight >= usage.y+usage.height, "Usage must be reachable by scrolling")
            verify(usage.height < 260, "Offline and live summaries must remain compact")
            tryVerify(function() {
                scroll.contentY=scroll.contentHeight-scroll.height
                var bottom=usage.mapToItem(scroll,0,usage.height).y
                return bottom <= scroll.height+1 && bottom > 0
            },1000,"Allocation controls must be visible at scroll end")
        }
    }
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qt-bin", type=Path, required=True)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="qopenhd-link-layout-") as temp:
        folder = Path(temp)
        source = ROOT / "qml/ui/configpopup/openhd_settings"
        for name in ("WaveLinkCard", "LinkQuickPanel", "LinkUsageMeter", "LinkSegmentsBar", "LinkAllocationPopup", "LinkAllocationSection", "LinkEncryptionControl"):
            content = (source / (name + ".qml")).read_text(encoding="utf-8")
            (folder / (name + ".qml")).write_text(content.replace('../MenuTypography.js', 'MenuTypography.js'), encoding="utf-8")
        shutil.copy(source.parent / "MenuTypography.js", folder)
        shutil.copy(source.parent / "AdvancedActionButton.qml", folder)
        (folder / "DynamicLinkSetting.qml").write_text("import QtQuick 2.12\nItem {property var settingsModel;property string paramId;property string label;property string valueSuffix;property bool editorEnabled;property var commitHandler}\n", encoding="utf-8")
        # Keep the real scrolling/Flow/Loader hierarchy; replace backend-heavy
        # card contents with a tall deterministic card that reproduces clipping.
        stub = '''import QtQuick 2.12
Item {
    implicitHeight: 650
    property var host
    property int cardIndex: 0
    property bool keyboardSelected: false
    property string linkKind
    function gainFocus() {}
    function animateScan() {}
}
'''
        for name in ("SimulatedLinkCard", "MicrohardLinkCard", "ArtosynLinkCard", "MLRSLinkCard", "FleetControlLinkCard"):
            (folder / (name + ".qml")).write_text(stub.replace("implicitHeight: 650", 'objectName: "test' + name + '"; implicitHeight: 650'), encoding="utf-8")
        for name in ("PopupScanChannels", "PopupAnalyzeChannels", "DialoqueFreqChangeGndOnly", "DialoqueFreqChangeAirGnd"):
            (folder / (name + ".qml")).write_text("import QtQuick.Controls 2.12\nPopup {}\n", encoding="utf-8")
        module = folder / "OpenHD"
        module.mkdir()
        (module / "qmldir").write_text("module OpenHD\nDummy 1.0 Dummy.qml\n")
        (module / "Dummy.qml").write_text("import QtQuick 2.12\nQtObject {}\n")
        (folder / "tst_layout.qml").write_text(TEST, encoding="utf-8")
        env = os.environ.copy()
        env.update(QT_QUICK_BACKEND="software", QT_QUICK_CONTROLS_STYLE="Basic",
                   QT_FORCE_STDERR_LOGGING="1",
                   QML_DISABLE_DISK_CACHE="1",
                   QML2_IMPORT_PATH=str(args.qt_bin.parent / "qml"),
                   QT_QPA_PLATFORM_PLUGIN_PATH=str(args.qt_bin.parent / "plugins/platforms"))
        return subprocess.run([str(args.qt_bin / ("qmltestrunner.exe" if os.name == "nt" else "qmltestrunner")), "-input", str(folder), "-import", str(folder)], env=env).returncode


if __name__ == "__main__":
    raise SystemExit(main())

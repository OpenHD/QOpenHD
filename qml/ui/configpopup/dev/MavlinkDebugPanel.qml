import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import ".."

AdvancedPage {
 id:root;objectName:"debugMenu"
 pageIcon:"\uf188";pageTitle:qsTr("DEBUG")
 pageSubtitle:qsTr("MAVLink messages and unit hardware diagnostics")
 initialFocusItem:debugTabs
 onBackRequested:settings_form.side_bar_regain_focus()
 ColumnLayout {
     anchors.fill:parent;spacing:10
     Item {
         Layout.fillWidth: true
         implicitHeight: debugTabs.implicitHeight
         AdvancedTabBar {
             id:debugTabs;objectName:"debugTabs";width:parent.width;spacing:6
             AdvancedTabButton {objectName:"debugMavlinkTab";text:qsTr("MAVLINK");iconText:"\uf1e6"}
             AdvancedTabButton {objectName:"debugAirTab";text:qsTr("AIR");iconText:"\uf1d8"}
             AdvancedTabButton {objectName:"debugGroundTab";text:qsTr("GROUND");iconText:"\uf519"}
             AdvancedTabButton {objectName:"debugLatencyTab";text:qsTr("LATENCY");iconText:"\uf017"}
             AdvancedTabButton {objectName:"debugLogsTab";text:qsTr("LOGS");iconText:"\uf03a"}
             AdvancedTabButton {objectName:"debugUsbTab";text:qsTr("USB");iconText:"\uf287"}
         }
     }
     StackLayout {
         Layout.fillWidth:true;Layout.fillHeight:true;currentIndex:debugTabs.currentIndex
         AdvancedPageLoader {objectName:"debugMavlinkPage";selected:root.visible&&debugTabs.currentIndex===0;source:"MavlinkMessagesView.qml"}
         HardwareDiagnosticsPanel {objectName:"debugAirPage";settingsModel:_ohdSystemAirSettingsModel;systemModel:_ohdSystemAir}
         HardwareDiagnosticsPanel {objectName:"debugGroundPage";settingsModel:_ohdSystemGroundSettings;systemModel:_ohdSystemGround}
         AdvancedPageLoader {objectName:"debugLatencyPage";selected:root.visible&&debugTabs.currentIndex===3;source:"VideoLatencyPanel.qml"}
         AdvancedPageLoader {objectName:"debugLogsPage";selected:root.visible&&debugTabs.currentIndex===4;source:"../log/SupportLogsPanel.qml"}
         AdvancedPageLoader {objectName:"debugUsbPage";selected:root.visible&&debugTabs.currentIndex===5;source:"UsbDiagnosticsPanel.qml"}
     }
 }
}

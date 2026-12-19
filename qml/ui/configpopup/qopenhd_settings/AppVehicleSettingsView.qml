import ".."
import "../MenuTypography.js" as MenuTypography
import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12

import QtQuick.Controls.Material 2.12

import Qt.labs.settings 1.0

import OpenHD 1.0

import "../../../ui" as Ui
import "../../elements"

ScrollView {
    id: appVehicleSettingsView
    width: parent.width
    height: parent.height
    contentHeight: vehicleColumn.height

    clip: true
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    ScrollBar.horizontal.opacity: 0
    ScrollBar.vertical.policy: ScrollBar.AlwaysOff
    ScrollBar.vertical.opacity: 0

    Item {
        anchors.fill: parent

        Column {
            id: vehicleColumn
            spacing: 5
            anchors.left: parent.left
            anchors.right: parent.right

            SettingBaseElement{
                m_short_description: qsTr("Vehicle Battery Cells")
                m_long_description: qsTr("When show voltage per cell is selected (off by dfault) in the HUD, set this to the N of cells your air battery has.")
                SpinBox {
                    height: elementHeight
                    width: 210
                    font.pixelSize: MenuTypography.body; font.family: MenuTypography.family
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    from: 1
                    to: 32
                    stepSize: 1
                    anchors.rightMargin: Qt.inputMethod.visible ? 78 : 18

                    value: settings.vehicle_battery_n_cells
                    onValueChanged: {
                        settings.vehicle_battery_n_cells=value
                    }
                }
            }

            SettingBaseElement{
                m_short_description: qsTr("Set FC Battery Capacity")
                visible: _qopenhd.debugMenuPreview || (Object.keys(_fcMavlinkSystem.battery_capacity_parameter).length > 0)
                m_long_description: qsTr("Writes the battery capacity to a supported flight controller over MAVLink. QOpenHD continues to display the percentage reported by the FC. Unsupported FCs show a warning and are not changed.")
                Row {
                    height: elementHeight
                    spacing: 6
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.rightMargin: Qt.inputMethod.visible ? 78 : 18

                    SpinBox {
                        width: 155
                        height: elementHeight
                        font.pixelSize: MenuTypography.body; font.family: MenuTypography.family
                        from: 100
                        to: 100000
                        stepSize: 100
                        editable: true
                        value: settings.air_battery_capacity_mah
                        textFromValue: function(value, locale) {
                            return Number(value).toLocaleString(locale, 'f', 0) + " mAh"
                        }
                        valueFromText: function(text, locale) {
                            return Number.fromLocaleString(locale, text.replace(/[^0-9]/g, ""))
                        }
                        onValueModified: settings.air_battery_capacity_mah = value
                    }

                    AdvancedActionButton { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                        height: elementHeight
                        text: qsTr("Apply")
                        onClicked: _fcMavlinkAction.set_battery_capacity_async(settings.air_battery_capacity_mah)
                    }
                }
            }

            SettingBaseElement{
                m_short_description: qsTr("Show FC Messages in HUD")
                Switch { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                    width: 32
                    height: elementHeight
                    anchors.rightMargin: Qt.inputMethod.visible ? 96 : 36
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: settings.show_fc_messages_in_hud
                    onCheckedChanged: settings.show_fc_messages_in_hud = checked
                }
            }
            SettingBaseElement{
                m_short_description: qsTr("Set mavlink message rates")
                m_long_description: "Set mavlink message rate(s) that should work for most users. NOTE: When disabling this feature, you have to manually set the mavlink message rate(s)
 via mission planner for your autpilot running ardupilot/ PX4 ! After disabling, a reboot of the FC is required."
                Switch { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                    width: 32
                    height: elementHeight
                    anchors.rightMargin: Qt.inputMethod.visible ? 96 : 36
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: settings.set_mavlink_message_rates
                    onCheckedChanged: {
                        settings.set_mavlink_message_rates = checked
                    }
                }
            }
            SettingBaseElement{
                m_short_description: qsTr("High mavlink message rates")
                m_long_description: qsTr("Doubles the rates for all mavlink messages - this requires more telemetry bandwidth, but results in an even smoother OSD.")
                Switch { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                    width: 32
                    height: elementHeight
                    anchors.rightMargin: Qt.inputMethod.visible ? 96 : 36
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: settings.mavlink_message_rates_high_speed
                    onCheckedChanged: {
                        if(settings.mavlink_message_rates_high_speed != checked){
                            settings.mavlink_message_rates_high_speed = checked
                            _mavlinkTelemetry.re_apply_rates()
                        }
                    }
                }
            }
            SettingBaseElement{
                m_short_description: qsTr("High mavlink message rates RC")
                m_long_description: qsTr("Increases the rate for mavlink down rc channel messages (This does not affect your RC over openhd latency !)")
                Switch { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                    width: 32
                    height: elementHeight
                    anchors.rightMargin: Qt.inputMethod.visible ? 96 : 36
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: settings.mavlink_message_rates_high_speed_rc_channels
                    onCheckedChanged: {
                        if(settings.mavlink_message_rates_high_speed_rc_channels != checked){
                            settings.mavlink_message_rates_high_speed_rc_channels = checked
                            _mavlinkTelemetry.re_apply_rates()
                        }
                    }
                }
            }
            SettingBaseElement{
                m_short_description: qsTr("Log quiet FC warning")
                m_long_description: qsTr("Log a warning when we get heartbeats from the FC, but not proper data")
                Switch { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                    width: 32
                    height: elementHeight
                    anchors.rightMargin: Qt.inputMethod.visible ? 96 : 36
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: settings.log_quiet_fc_warning_to_hud
                    onCheckedChanged: settings.log_quiet_fc_warning_to_hud = checked
                }
            }
        }
    }
}

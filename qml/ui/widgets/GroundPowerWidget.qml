import QtQuick 2.12
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.12

import Qt.labs.settings 1.0

import OpenHD 1.0
import "../elements"

BaseWidget {
    id: groundPowerWidget
    width: 96
    height: 55

    readonly property bool voltageOnly: previewTelemetry("_ohdSystemGround", "ina219_current_milliamps", _ohdSystemGround.ina219_current_milliamps) === -1
    visible: settings.show_ground_battery && settings.show_widgets &&
             (!voltageOnly || previewTelemetry("_ohdSystemGround", "ina219_voltage_millivolt", _ohdSystemGround.ina219_voltage_millivolt) > 0)

    // Follow telemetry directly; do not poll or persist a live value in settings.
    readonly property bool percentageReported: previewTelemetry("_ohdSystemGround", "ina219_current_milliamps", _ohdSystemGround.ina219_current_milliamps) === 1337
                                               || previewTelemetry("_ohdSystemGround", "ina219_current_milliamps", _ohdSystemGround.ina219_current_milliamps) === 1338
    readonly property int batteryPercentage: percentageReported
                                             ? previewTelemetry("_ohdSystemGround", "ina219_voltage_millivolt", _ohdSystemGround.ina219_voltage_millivolt)
                                             : calculateBatteryPercentage(previewTelemetry("_ohdSystemGround", "ina219_voltage_millivolt", _ohdSystemGround.ina219_voltage_millivolt))

    widgetPreviewContent: widgetInner
    widgetIdentifier: "ground_battery_widget"
    bw_verbose_name: qsTr("GROUND BATTERY")

    defaultAlignment: 2
    defaultXOffset: 188
    defaultYOffset: 0
    defaultHCenter: false
    defaultVCenter: false

    hasWidgetDetail: true

    widgetDetailComponent: ScrollView {
        contentHeight: idBaseWidgetDefaultUiControlElements.height
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.horizontal.opacity: 0
        clip: true

        BaseWidgetDefaultUiControlElements {
            id: idBaseWidgetDefaultUiControlElements

            ColumnLayout {
                width: 230 // Set the width of the layout
                spacing: 10 // Adjust spacing between elements if needed
                Layout.alignment: Qt.AlignHCenter // Center the layout horizontally

                Item {
                    width: 230
                    height: 32
                    Text {
                        text: qsTr("Show single cell voltage")
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Switch {
                        width: 32
                        height: parent.height
                        anchors.rightMargin: 6
                        anchors.right: parent.right
                        checked: settings.ground_battery_show_single_cell
                        onCheckedChanged: settings.ground_battery_show_single_cell = checked
                    }
                }

                Item {
                    Layout.fillWidth: true // Expand to fill the width of the layout
                    height: 32

                    Text {
                        text: qsTr("Battery Type")
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.pixelSize: detailPanelFontPixels
                        Layout.alignment: Qt.AlignLeft
                        verticalAlignment: Text.AlignVCenter
                    }

                    DarkComboBox {
                        id: batteryComboBox
                        width: 100
                        height: parent.height
                        Layout.alignment: Qt.AlignRight | Qt.AlignVCenter // Align to the right and vertically center
                        model: ["Lipo", "LiIon", "LiFe", "Custom"]
                        onCurrentIndexChanged: {
                            switch (batteryComboBox.currentIndex) {
                            case 0:
                                settings.ground_battery_type = 0;
                                settings.ground_battery_low = 33;
                                settings.ground_battery_mid = 37;
                                settings.ground_battery_full = 42;
                                break;
                            case 1:
                                settings.ground_battery_type = 1;
                                settings.ground_battery_low = 27;
                                settings.ground_battery_mid = 34;
                                settings.ground_battery_full = 42;
                                break;
                            case 2:
                                settings.ground_battery_type = 2;
                                settings.ground_battery_low = 31;
                                settings.ground_battery_mid = 35;
                                settings.ground_battery_full = 37;
                                break;
                            case 3:
                                customType.visible=true;
                                break;
                            }
                        }
                    }
                }
                Text {
                    id:customType
                    text: qsTr("Battery Low")
                    visible: false
                    color: "white"
                    height: 32
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    Layout.topMargin: 25
                    Layout.alignment: Qt.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                }
                TextField {
                    id: battery_low
                    visible: customType.visible
                    color: "white"
                    width: 200
                    height: 40
                    placeholderText: (settings.ground_battery_low/10)
                }

                Text {
                    text: qsTr("Battery Mid")
                    visible: customType.visible
                    color: "white"
                    height: 32
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    Layout.alignment: Qt.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                }
                TextField {
                    id: battery_mid
                    visible: customType.visible
                    color: "white"
                    width: 200
                    height: 40
                    placeholderText: (settings.ground_battery_mid/10)
                }

                Text {
                    text: qsTr("Battery Full")
                    visible: customType.visible
                    color: "white"
                    height: 32
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    Layout.alignment: Qt.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                }
                TextField {
                    id: battery_full
                    visible: customType.visible
                    color: "white"
                    width: 200
                    height: 40
                    placeholderText: (settings.ground_battery_full/10)
                }
                Button {
                    text: qsTr("Save")
                    visible: customType.visible
                    Layout.alignment: Qt.AlignHCenter // Center the button horizontally
                    onClicked: {
                        settings.ground_battery_type = 3;
                        settings.ground_battery_low = (battery_low.text*10);
                        settings.ground_battery_mid = (battery_mid.text*10);
                        settings.ground_battery_full = (battery_full.text*10);
                    }
                }
            }
        }
    }

    function calculateBatteryPercentage(currentVoltage) {
        var currentVoltage2 = ((currentVoltage/settings.ground_battery_cells) / 100).toFixed(0);
        var fullVoltage = settings.ground_battery_full;
        var midVoltage = settings.ground_battery_mid;
        var emptyVoltage = settings.ground_battery_low;
        var percentage;

        if (currentVoltage2 >= fullVoltage) {
            percentage = 100;
        } else if (currentVoltage2 <= emptyVoltage) {
            percentage = 0;
        } else {
            var voltageRange = fullVoltage - emptyVoltage;
            var voltageProgress = currentVoltage2 - emptyVoltage;
            percentage = (voltageProgress / voltageRange) * 100;

            if (percentage >= 100) {
                percentage = 100;
            } else if (percentage <= 0) {
                percentage = 0;
            }
        }
        return percentage; // Ensure the percentage is within [0, 100]

    }


    Item {
        id: widgetInner

        anchors.fill: parent
        opacity: widgetGalleryPreview ? 1 : bw_current_opacity
        scale: bw_current_scale

        Text {
            id: gndTag
            y: 0
            rotation: -90
            color: settings.color_text
            text: qsTr("gnd")
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: -2
            clip: !widgetGalleryPreview
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 14
            font.family: settings.font_text
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            id: battery_percent
            visible: !groundPowerWidget.voltageOnly
            y: 0
            color: settings.color_text
            text: groundPowerWidget.batteryPercentage + "%"
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: batteryGauge.right
            anchors.leftMargin: 0
            clip: !widgetGalleryPreview
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 14
            font.family: settings.font_text
            style: Text.Outline
            styleColor: settings.color_glow

        }

        Text {
            id: battery_amp_text
            visible: !groundPowerWidget.percentageReported && !groundPowerWidget.voltageOnly
            y: 0
            text: previewTelemetry("_ohdSystemGround", "ina219_current_milliamps", _ohdSystemGround.ina219_current_milliamps) + "mA"
            color: settings.color_text
            anchors.bottom: battery_percent.top
            anchors.left: batteryGauge.right
            anchors.leftMargin: 0
            clip: !widgetGalleryPreview
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 14
            font.family: settings.font_text
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            id: battery_volt_text
            visible: !groundPowerWidget.percentageReported
            text: {
                if (!groundPowerWidget.voltageOnly && settings.ground_battery_show_single_cell) {
                    return (previewTelemetry("_ohdSystemGround", "ina219_voltage_millivolt", _ohdSystemGround.ina219_voltage_millivolt) / settings.ground_battery_cells / 1000).toFixed(2) + "mVpC";
                } else {
                    return (previewTelemetry("_ohdSystemGround", "ina219_voltage_millivolt", _ohdSystemGround.ina219_voltage_millivolt) / 1000).toFixed(2) + "V";
                }
            }
            color: settings.color_text
            anchors.top: groundPowerWidget.voltageOnly ? undefined : battery_percent.bottom
            anchors.verticalCenter: groundPowerWidget.voltageOnly ? parent.verticalCenter : undefined
            anchors.left: groundPowerWidget.voltageOnly ? gndTag.right : batteryGauge.right
            anchors.leftMargin: 0
            clip: !widgetGalleryPreview
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 14
            font.family: settings.font_text
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            id: batteryGauge
            visible: !groundPowerWidget.voltageOnly
            y: 8
            width: 36
            height: 48
            // @disable-check M223
            color: {
                var percent = groundPowerWidget.batteryPercentage;

                // 20% warning, 15% critical
                return percent < 50 ? (percent < 20 ? "#ff0000" : "#fbfd15") : settings.color_shape;
            }
            opacity: widgetGalleryPreview ? 1 : bw_current_opacity
            text: {
                var percent = groundPowerWidget.batteryPercentage;

                // Define symbols based on battery level
                var symbol;
                if (previewTelemetry("_ohdSystemGround", "ina219_current_milliamps", _ohdSystemGround.ina219_current_milliamps)===1337) {
                    symbol = "\uF084"; // Charging
                }
                else if (percent < 10) {
                    symbol = "\uf07a"; // Change the symbol for battery level below 10%
                } else if (percent < 20) {
                    symbol = "\uf07b"; // Change the symbol for battery level below 20%
                } else if (percent < 30) {
                    symbol = "\uf07c"; // Change the symbol for battery level below 30%
                } else if (percent < 40) {
                    symbol = "\uf07d"; // Change the symbol for battery level below 40%
                } else if (percent < 50) {
                    symbol = "\uf07e"; // Change the symbol for battery level below 50%
                } else if (percent < 60) {
                    symbol = "\uf07f"; // Change the symbol for battery level below 60%
                } else if (percent < 70) {
                    symbol = "\uf080"; // Change the symbol for battery level below 70%
                } else if (percent < 80) {
                    symbol = "\uf081"; // Change the symbol for battery level below 80%
                } else if (percent < 90) {
                    symbol = "\uf082"; // Change the symbol for battery level below 90%
                } else {
                    symbol = "\uf079"; // Default symbol for battery level above or equal to 100%
                }

                return symbol;
            }
            anchors.left: parent.left
            anchors.leftMargin: 12
            fontSizeMode: Text.VerticalFit
            anchors.verticalCenter: parent.verticalCenter
            clip: !widgetGalleryPreview
            elide: Text.ElideMiddle
            font.family: "Material Design Icons"
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 36
            style: Text.Outline
            styleColor: settings.color_glow
        }
    }
}

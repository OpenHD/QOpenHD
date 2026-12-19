import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12

import Qt.labs.settings 1.0

import OpenHD 1.0

BaseWidget {
    id: pressTempWidget
    width: 30
    height: 30

    visible: settings.show_press_temp && settings.show_widgets

    widgetPreviewContent: widgetInner
    widgetIdentifier: "press_temp_widget"
    bw_verbose_name: qsTr("PRESSURE SENSOR TEMP")

    readonly property int selectedTemperature: settings.press_temp_source === 1
        ? previewTelemetry("_fcMavlinkSystem", "preasure_sensor2_temperature_degree", _fcMavlinkSystem.preasure_sensor2_temperature_degree)
        : settings.press_temp_source === 2
          ? previewTelemetry("_fcMavlinkSystem", "preasure_sensor3_temperature_degree", _fcMavlinkSystem.preasure_sensor3_temperature_degree)
          : previewTelemetry("_fcMavlinkSystem", "preasure_sensor_temperature_degree", _fcMavlinkSystem.preasure_sensor_temperature_degree)

    defaultAlignment: 1
    defaultXOffset: 140
    defaultYOffset: 55
    defaultHCenter: false
    defaultVCenter: false

    hasWidgetDetail: true

    widgetDetailComponent: ScrollView {

        contentHeight: idBaseWidgetDefaultUiControlElements.height
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.horizontal.opacity: 0
        clip: true

        BaseWidgetDefaultUiControlElements{
            id: idBaseWidgetDefaultUiControlElements
            Item {
                width: parent.width
                height: 64
                Text {
                    text: qsTr("Temperature source")
                    font.family: settings.font_text
                    color: "white"
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    anchors.left: parent.left
                }
                ComboBox {
                    id: temperatureSource
                    font.family: settings.font_text
                    objectName: "pressureTemperatureSource"
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 36
                    model: [qsTr("Barometer 1"), qsTr("Barometer 2"), qsTr("Barometer 3")]
                    currentIndex: settings.press_temp_source >= 0 && settings.press_temp_source <= 2
                        ? settings.press_temp_source : 0
                    onActivated: settings.press_temp_source = currentIndex
                }
            }
            Item {
                width: parent.width
                height: 32
                Text {
                    text: qsTr("Declutter Upon Arm")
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
                    checked: settings.press_temp_declutter
                    onCheckedChanged: settings.press_temp_declutter = checked
                }
            }
            Item {
                id: press_temp_warn_label
                width: parent.width
                height: 32
                Text {
                    text: qsTr("Warn Temp")
                    color: "white"
                    height: parent.height
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    anchors.left: parent.left
                    verticalAlignment: Text.AlignVCenter
                }
                Text {
                    text: settings.press_temp_warn
                    color: settings.color_warn
                    height: parent.height
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    anchors.left: parent.right
                    verticalAlignment: Text.AlignVCenter
                }
                Slider {
                    id: press_temp_warn_Slider
                    orientation: Qt.Horizontal
                    from: 75
                    value: settings.press_temp_warn
                    to: 150
                    stepSize: 1
                    height: parent.height
                    anchors.rightMargin: 0
                    anchors.right: parent.right
                    width: parent.width - 96

                    onValueChanged: {
                        settings.press_temp_warn = Math.round(
                                    press_temp_warn_Slider.value * 10) / 10.0
                    }
                }
            }
            Item {
                id: press_temp_caution_label
                width: parent.width
                height: 32
                Text {
                    text: qsTr("Caution Temp")
                    color: "white"
                    height: parent.height
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    anchors.left: parent.left
                    verticalAlignment: Text.AlignVCenter
                }
                Text {
                    text: settings.press_temp_caution
                    color: settings.color_caution
                    height: parent.height
                    font.bold: true
                    font.pixelSize: detailPanelFontPixels
                    anchors.left: press_temp_caution_label.right
                    verticalAlignment: Text.AlignVCenter
                }
                Slider {
                    id: press_temp_caution_Slider
                    orientation: Qt.Horizontal
                    from: 30
                    value: settings.press_temp_caution
                    to: 74
                    stepSize: 1
                    height: parent.height
                    anchors.rightMargin: 0
                    anchors.right: parent.right
                    width: parent.width - 96

                    onValueChanged: {
                        settings.press_temp_caution = Math.round(
                                    press_temp_caution_Slider.value * 10) / 10.0
                    }
                }
            }
        }
    }

    Item {
        id: widgetInner

        anchors.fill: parent
        scale: bw_current_scale
        opacity: widgetGalleryPreview ? 1 : bw_current_opacity

        Text {
            id: temp_glyph
            objectName: "pressureTemperatureGlyph"
            color: pressTempWidget.selectedTemperature >= settings.press_temp_caution ? (pressTempWidget.selectedTemperature >= settings.press_temp_warn ? settings.color_warn : settings.color_caution) : settings.color_shape
            text: pressTempWidget.selectedTemperature >= settings.press_temp_caution ? (pressTempWidget.selectedTemperature >= settings.press_temp_warn ? "\uf2c7" : "\uf2c9") : "\uf2cb"
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            font.family: "Font Awesome 5 Free"
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 16
            verticalAlignment: Text.AlignTop
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            style: Text.Outline
            styleColor: settings.color_glow
        }

        Text {
            id: press_temp
            objectName: "pressureTemperatureValue"
            color: {
                if (pressTempWidget.selectedTemperature >= settings.press_temp_warn) {
                    widgetInner.visible = true
                    return settings.color_warn
                } else if (pressTempWidget.selectedTemperature > settings.press_temp_caution) {
                    widgetInner.visible = true
                    return settings.color_caution
                } else if (settings.press_temp_declutter == true
                           && _fcMavlinkSystem.armed == true) {
                    widgetInner.visible = false
                    return settings.color_text
                } else {
                    widgetInner.visible = true
                    return settings.color_text
                }
            }
            text: pressTempWidget.selectedTemperature == 0 ? qsTr("N/A") : pressTempWidget.selectedTemperature + "°"
            anchors.left: temp_glyph.right
            anchors.leftMargin: 2
            anchors.bottom: parent.bottom
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 14
            font.family: settings.font_text
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            style: Text.Outline
            styleColor: settings.color_glow
        }
    }
}
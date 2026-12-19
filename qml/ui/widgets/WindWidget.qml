    import QtQuick 2.12
    import QtQuick.Controls 2.12
    import QtQuick.Controls.Material 2.12
    import QtQuick.Layouts 1.12

    import Qt.labs.settings 1.0
    import QtQuick.Shapes 1.0

    import OpenHD 1.0
    import "../elements"


    /* Plane or Copter decides if the widget will use mavlink wind msg (only available for planes)
    or openhd calculated wind messages which are based on expected tilt vs actual tilt.

    Within our own openhd calculated wind there are two modes calculated. Both modes rely on
    no climbing and unaccelerated flight. One mode is in position hold type of flight mode and the
    other mode is in unaccelerated level motion */
    BaseWidget {
        id: windWidget
        width: 50
        height: 50

        visible: settings.show_wind && settings.show_widgets

        widgetPreviewContent: widgetInner
    widgetIdentifier: "wind_widget"
        bw_verbose_name: qsTr("WIND")

        defaultAlignment: 3
        defaultXOffset: 6
        defaultYOffset: 128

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
                    height: 32
                    Text {
                        text: qsTr("Style: Arrow / Circle")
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
                        checked: settings.wind_arrow_circle
                        onCheckedChanged: settings.wind_arrow_circle = checked
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    Text {
                        text: qsTr("Plane / Copter")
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
                        checked: settings.wind_plane_copter
                        onCheckedChanged: settings.wind_plane_copter = checked
                    }
                }
                Item {
                    width: parent.width
                    height: 32
                    visible: settings.wind_plane_copter ? true : false

                    Text {
                        text: qsTr("45 Degree Speed M/S")
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }
                    Rectangle {
                        id: decimalRect
                        height: 40
                        width: 30
                        anchors.rightMargin: 0
                        anchors.right: parent.right
                        antialiasing: true

                        Tumbler {
                            id: decimalTumbler
                            model: 10

                            visibleItemCount: 1
                            anchors.fill: parent

                            currentIndex: settings.wind_tumbler_decimal

                            Component.onCompleted: {
                                currentIndex = settings.wind_tumbler_decimal
                            }

                            delegate: Text {
                                text: modelData
                                color: "white"
                                font.family: "Arial"
                                font.weight: Font.Thin
                                font.pixelSize: 14

                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                //opacity: 1.0 - Math.abs(Tumbler.displacement) / root.visibleItemCount
                                scale: opacity
                            }

                            onCurrentIndexChanged: {
                                settings.wind_tumbler_decimal = currentIndex
                                //  console.log("decimal Changed-",settings.wind_tumbler_decimal)
                            }
                        }
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Material.color(Material.Grey,
                                                    Material.Shade500)
                            }
                            GradientStop {
                                position: 0.5
                                color: "transparent"
                            }
                            GradientStop {
                                position: 1.0
                                color: Material.color(Material.Grey,
                                                    Material.Shade500)
                            }
                        }
                    }
                    Text {
                        id: decimalText
                        text: "."
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.pixelSize: detailPanelFontPixels
                        anchors.right: decimalRect.left
                        rightPadding: 5
                        leftPadding: 5
                        verticalAlignment: Text.AlignVCenter
                    }
                    Rectangle {
                        id: tensRect
                        height: 40
                        width: 30
                        anchors.right: decimalText.left
                        antialiasing: true

                        Tumbler {
                            id: tensTumbler
                            model: 60
                            visibleItemCount: 1
                            anchors.fill: parent

                            currentIndex: settings.wind_tumbler_tens

                            Component.onCompleted: {
                                // rounds it due to int
                                currentIndex = settings.wind_tumbler_tens
                            }
                            delegate: Text {
                                text: modelData
                                color: "white"

                                font.family: "Arial"
                                font.weight: Font.Thin
                                font.pixelSize: 14
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                //opacity: 1.0 - Math.abs(Tumbler.displacement) / root.visibleItemCount
                                scale: opacity
                            }
                            onCurrentIndexChanged: {
                                settings.wind_tumbler_tens = currentIndex
                                //   console.log("tens Changed-",settings.wind_tumbler_tens);
                            }
                        }
                        gradient: Gradient {
                            GradientStop {
                                position: 0.0
                                color: Material.color(Material.Grey,
                                                    Material.Shade500)
                            }
                            GradientStop {
                                position: 0.5
                                color: "transparent"
                            }
                            GradientStop {
                                position: 1.0
                                color: Material.color(Material.Grey,
                                                    Material.Shade500)
                            }
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: 32

                    Text {
                        text: qsTr("Wind Unit")
                        color: "white"
                        height: parent.height
                        font.bold: true
                        font.pixelSize: detailPanelFontPixels
                        anchors.left: parent.left
                        verticalAlignment: Text.AlignVCenter
                    }

                    DarkComboBox {
                        id: windUnitCombo
                        width: 80
                        height: parent.height
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        model: ["m/s", "km/h", "mph"]

                        currentIndex: {
                            var idx = model.indexOf(settings.wind_unit);
                            return idx >= 0 ? idx : 1; // 1 = "km/h"
                        }

                        onCurrentIndexChanged: settings.wind_unit = model[currentIndex]
                    }
                }
            }
        }

        Item {
            id: widgetInner
            anchors.fill: parent
            antialiasing: true

            opacity: widgetGalleryPreview ? 1 : bw_current_opacity

            Item {
                anchors.fill: parent
                anchors.centerIn: parent
                transform: Scale {
                    origin.x: 25
                    origin.y: 25
                    xScale: bw_current_scale
                    yScale: bw_current_scale
                }

                Shape {
                    id: arrow
                    anchors.fill: parent
                    antialiasing: true

                    visible: settings.wind_arrow_circle ? false : true

                    ShapePath {
                        capStyle: ShapePath.RoundCap
                        strokeColor: settings.color_glow
                        fillColor: settings.color_shape
                        strokeWidth: 1
                        strokeStyle: ShapePath.SolidLine

                        startX: 4
                        startY: 0
                        PathLine {
                            x: 8
                            y: 12
                        } //right edge of arrow
                        PathLine {
                            x: 5
                            y: 12
                        } //inner right edge
                        PathLine {
                            x: 5
                            y: 40
                        } //bottom right edge
                        PathLine {
                            x: 3
                            y: 40
                        } //bottom left edge
                        PathLine {
                            x: 3
                            y: 12
                        } //inner left edge
                        PathLine {
                            x: 0
                            y: 12
                        } //outer left
                        PathLine {
                            x: 3
                            y: 0
                        } //back to start
                    }

                    transform: Rotation {
                        origin.x: 3
                        origin.y: 20
                        Behavior on angle {NumberAnimation { duration: settings.smoothing }}
                        angle: (settings.wind_plane_copter ? previewTelemetry("_fcMavlinkSystem", "wind_direction", _fcMavlinkSystem.wind_direction) : previewTelemetry("_fcMavlinkSystem", "mav_wind_direction", _fcMavlinkSystem.mav_wind_direction)) - previewTelemetry("_fcMavlinkSystem", "hdg", _fcMavlinkSystem.hdg) - 180
                    }
                }
                Rectangle {
                    id: outerCircleGlow

                    anchors.centerIn: parent
                    visible: settings.wind_arrow_circle ? true : false
                    width: ((parent.width < parent.height ? parent.width : parent.height)) + 2
                    height: width
                    color: "transparent"
                    radius: width * 0.5
                    border.color: settings.color_glow
                    border.width: 3
                }
                Rectangle {
                    id: innerCircleGlow

                    anchors.centerIn: parent
                    visible: settings.wind_arrow_circle ? true : false
                    width: ((parent.width < parent.height ? parent.width : parent.height) / 2) + 2
                    height: width
                    color: "transparent"
                    radius: width * 0.5

                    border.color: settings.color_glow
                    border.width: 3
                }
                Shape {
                    id: lowerPointer
                    anchors.fill: parent
                    antialiasing: true

                    visible: settings.wind_arrow_circle ? true : false

                    ShapePath {
                        capStyle: ShapePath.FlatCap
                        strokeColor: settings.color_glow
                        strokeWidth: 3
                        strokeStyle: ShapePath.SolidLine

                        startX: 25
                        startY: 37
                        PathLine {
                            x: 25
                            y: 49
                        }
                    }
                    ShapePath {
                        capStyle: ShapePath.FlatCap
                        strokeColor: settings.color_shape
                        strokeWidth: 1
                        strokeStyle: ShapePath.SolidLine

                        startX: 25
                        startY: 37
                        PathLine {
                            x: 25
                            y: 49
                        }
                    }

                    transform: Rotation {
                        origin.x: 25
                        origin.y: 25
                        angle: (settings.wind_plane_copter ? previewTelemetry("_fcMavlinkSystem", "wind_direction", _fcMavlinkSystem.wind_direction) : previewTelemetry("_fcMavlinkSystem", "mav_wind_direction", _fcMavlinkSystem.mav_wind_direction) - 10) - previewTelemetry("_fcMavlinkSystem", "hdg", _fcMavlinkSystem.hdg) - 190
                    }
                }
                Shape {
                    id: upperPointer

                    anchors.fill: parent
                    antialiasing: true

                    visible: settings.wind_arrow_circle ? true : false

                    ShapePath {
                        capStyle: ShapePath.FlatCap
                        strokeColor: settings.color_glow
                        strokeWidth: 3
                        strokeStyle: ShapePath.SolidLine
                        startX: 25
                        startY: 38
                        PathLine {
                            x: 25
                            y: 49
                        }
                    }
                    ShapePath {
                        capStyle: ShapePath.FlatCap
                        strokeColor: settings.color_shape
                        strokeWidth: 1
                        strokeStyle: ShapePath.SolidLine
                        startX: 25
                        startY: 38
                        PathLine {
                            x: 25
                            y: 49
                        }
                    }

                    transform: Rotation {
                        origin.x: 25
                        origin.y: 25
                        angle: {
                            // @disable-check M223

                            //   var wind=getWindDirection();
                            //  var wind_direction=wind.direction - previewTelemetry("_fcMavlinkSystem", "hdg", _fcMavlinkSystem.hdg) + 185;
                            //   return wind_direction;
                            (settings.wind_plane_copter ? previewTelemetry("_fcMavlinkSystem", "wind_direction", _fcMavlinkSystem.wind_direction) : previewTelemetry("_fcMavlinkSystem", "mav_wind_direction", _fcMavlinkSystem.mav_wind_direction)) - previewTelemetry("_fcMavlinkSystem", "hdg", _fcMavlinkSystem.hdg) - 170
                        }
                    }
                }

                Rectangle {
                    id: outerCircle

                    anchors.centerIn: parent
                    visible: settings.wind_arrow_circle ? true : false
                    width: (parent.width < parent.height ? parent.width : parent.height)
                    height: width
                    color: "transparent"
                    radius: width * 0.5
                    border.color: settings.color_shape
                    border.width: .5
                }
                Rectangle {
                    id: innerCircle

                    anchors.centerIn: parent
                    visible: settings.wind_arrow_circle ? true : false
                    width: (parent.width < parent.height ? parent.width : parent.height) / 2
                    height: width
                    color: "transparent"
                    radius: width * 0.5

                    border.color: settings.color_shape
                    border.width: .5
                }

                Text {
                    id: wind_text
                    color: settings.color_text
                    anchors.centerIn: parent
                    font.pixelSize: 12
                    text: {
                        var raw = settings.wind_plane_copter ? previewTelemetry("_fcMavlinkSystem", "wind_speed", _fcMavlinkSystem.wind_speed) : previewTelemetry("_fcMavlinkSystem", "mav_wind_speed", _fcMavlinkSystem.mav_wind_speed);
                        var factor = 1.0;
                        var unitLabel = "m/s";

                        if (settings.wind_unit === "km/h") {
                            factor = 3.6;
                            unitLabel = "km/h";
                        } else if (settings.wind_unit === "mph") {
                            factor = 2.237;
                            unitLabel = "mph";
                        }

                        Number(raw * factor).toLocaleString(Qt.locale(), 'f', 0) + " " + unitLabel;
                    }
                    anchors.fill: parent
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    style: Text.Outline
                    styleColor: settings.color_glow
                }
            }
        }
    }

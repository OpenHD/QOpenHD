import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12

BaseWidget {
    id: widget
    width: 292
    height: 177
    visible: settings.show_video_latency_widget && settings.show_widgets
    widgetIdentifier: "video_latency_widget"
    bw_verbose_name: qsTr("VIDEO FPS & LATENCY")
    defaultAlignment: 1
    defaultXOffset: 8
    defaultYOffset: 256
    defaultHCenter: false
    defaultVCenter: false
    widgetPreviewContent: content
    hasWidgetDetail: true
    widgetDetailHeight: 165
    hasWidgetAction: true
    widgetActionWidth: 430
    widgetActionHeight: 295

    readonly property bool secondary: settings.qopenhd_switch_primary_secondary
    property alias sampleTime: metrics.sampleTime
    property int renderedCount: -1
    property double renderFps: -1
    property double renderedAt: 0
    readonly property alias camera: metrics.camera
    readonly property alias decoder: metrics.decoder
    readonly property alias unavailable: metrics.unavailable
    readonly property alias encoderFps: metrics.encoderFps
    readonly property alias rxFps: metrics.rxFps
    readonly property alias txMs: metrics.txMs
    readonly property alias airEncodeMs: metrics.airEncodeMs
    readonly property alias airStages: metrics.airStages
    readonly property alias groundStages: metrics.groundStages
    readonly property alias airTotalMs: metrics.airTotalMs
    readonly property alias groundTotalMs: metrics.groundTotalMs
    readonly property alias trackedTotalMs: metrics.trackedTotalMs
    readonly property alias barScaleMs: metrics.barScaleMs
    readonly property alias airHeld: metrics.airHeld
    readonly property alias groundHeld: metrics.groundHeld
    readonly property alias sections: metrics.sections

    VideoLatencyMetrics {
        id: metrics
        secondary: widget.secondary
        widgetGalleryPreview: widget.widgetGalleryPreview
        renderedAt: widget.renderedAt
    }

    function averageMs(text) { return metrics.averageMs(text) }
    function formatMs(ms) { return metrics.formatMs(ms) }

    function fps(value) {
        return value >= 0 ? Number(value).toFixed(1) : unavailable
    }

    onSecondaryChanged: {
        renderedCount = -1
        renderFps = -1
        renderedAt = 0
    }
    onVisibleChanged: if (visible) sampleTime = Date.now()
    Timer {
        interval: 1000
        repeat: true
        running: widget.visible && !widget.widgetGalleryPreview
        onTriggered: {
            var now = Date.now()
            var elapsed = now - widget.sampleTime
            var count = widget.decoder.n_rendered_frames
            if (widget.renderedCount >= 0 && count > widget.renderedCount && elapsed > 0) {
                widget.renderFps = (count - widget.renderedCount) * 1000 / elapsed
                widget.renderedAt = now
            } else if (count < 0 || count < widget.renderedCount) {
                widget.renderFps = -1
                widget.renderedAt = 0
            }
            widget.renderedCount = count
            widget.sampleTime = now
        }
    }

    widgetDetailComponent: ColumnLayout {
        BaseWidgetDefaultUiControlElements {
            Layout.alignment: Qt.AlignHCenter
        }
        Button {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("Done")
            onClicked: widget.widgetDetail.close()
        }
    }

    widgetActionComponent: ScrollView {
        clip: true
        contentWidth: availableWidth
        ColumnLayout {
            width: parent ? parent.width : 0
            spacing: 8
            Label {
                text: qsTr("FPS   Encoder %1   RX %2   Render %3")
                    .arg(widget.fps(widget.encoderFps)).arg(widget.fps(widget.rxFps)).arg(widget.fps(widget.renderFps))
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Tracked total adds the available Air and Ground stages. Handoff runs from first encoder output to transport dispatch. Radio handoff is estimated by subtracting Encode from TX processing time. Link transit and display scanout are outside the tracked total.")
            }
            Button {
                text: qsTr("Widget options")
                onClicked: {
                    widget.widgetAction.close()
                    widget.widgetDetail.open()
                }
            }
        }
    }

    Item {
        id: content
        anchors.fill: parent
        opacity: widget.widgetGalleryPreview ? 1 : bw_current_opacity
        scale: bw_current_scale

        Rectangle {
            anchors.fill: parent
            radius: 5
            color: "#e6101c27"
            border.color: "#6684a2bb"
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 9
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: widget.secondary ? qsTr("CAM 2 LATENCY") : qsTr("CAM 1 LATENCY")
                    color: "white"
                    font.bold: true
                    font.pixelSize: 11
                }
                Text {
                    objectName: "trackedLatencyTotal"
                    text: widget.trackedTotalMs >= 0
                          ? qsTr("%1 tracked").arg(widget.formatMs(widget.trackedTotalMs))
                          : widget.unavailable
                    color: "white"
                    font.bold: true
                    font.pixelSize: 12
                }
            }

            Repeater {
                model: widget.sections.length
                delegate: ColumnLayout {
                    id: section
                    objectName: "latencySection" + index
                    readonly property var sectionData: widget.sections[index]
                    Layout.fillWidth: true
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            text: section.sectionData.held
                                  ? qsTr("%1 · Last known").arg(section.sectionData.label)
                                  : section.sectionData.label
                            color: "#d4e0ea"
                            font.bold: true
                            font.pixelSize: 11
                        }
                        Text {
                            text: widget.formatMs(section.sectionData.total)
                            color: "white"
                            font.bold: true
                            font.pixelSize: 12
                        }
                    }

                    Rectangle {
                        id: track
                        Layout.fillWidth: true
                        Layout.preferredHeight: 10
                        radius: 3
                        color: "#324456"
                        clip: true
                        Row {
                            height: track.height
                            Repeater {
                                model: section.sectionData.stages
                                delegate: Rectangle {
                                    height: track.height
                                    width: modelData.ms > 0 && widget.barScaleMs > 0
                                           ? track.width * modelData.ms / widget.barScaleMs : 0
                                    color: modelData.color
                                }
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 2
                        Repeater {
                            model: section.sectionData.stages
                            delegate: RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 125
                                spacing: 4
                                Rectangle {
                                    Layout.preferredWidth: 7
                                    Layout.preferredHeight: 7
                                    radius: 2
                                    color: modelData.ms >= 0 ? modelData.color : "#536477"
                                }
                                Text {
                                    text: modelData.label
                                    color: "#d4e0ea"
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: modelData.estimated ? qsTr("≈%1").arg(widget.formatMs(modelData.ms))
                                                              : widget.formatMs(modelData.ms)
                                    color: modelData.ms >= 0 ? "#ffffff" : "#b2c1ce"
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

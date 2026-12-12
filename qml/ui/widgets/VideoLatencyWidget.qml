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
    readonly property var camera: secondary ? _cameraStreamModelSecondary : _cameraStreamModelPrimary
    readonly property var decoder: _decodingStatistics
    readonly property bool airLive: _ohdSystemAir.is_alive
    readonly property bool groundLive: _ohdSystemGround.is_alive
    readonly property string unavailable: qsTr("N/A")
    property double sampleTime: 0
    property int renderedCount: -1
    property double renderFps: -1
    property double renderedAt: 0
    readonly property real encoderFps: camera.encoder_fps_sample_ms > 0
                                      && camera.curr_video_measured_encoder_fps_int > 0
                                      ? camera.curr_video_measured_encoder_fps_int : -1
    readonly property real rxFps: decoder.rtp_picture_sample_ms > 0 ? decoder.rtp_picture_fps : -1
    readonly property bool localVideoSeen: rxFps >= 0 || renderedAt > 0
    readonly property real txMs: camera.air_fec_sample_ms > 0 && camera.tx_handoff_avg_us >= 0
                                ? camera.tx_handoff_avg_us / 1000 : -1
    readonly property bool airTimingSeen: camera.air_latency_sample_ms > 0
    readonly property real airCaptureMs: airTimingSeen && camera.air_capture_avg_us >= 0
                                         ? camera.air_capture_avg_us / 1000 : -1
    readonly property real airEncodeMs: airTimingSeen && camera.air_encode_avg_us >= 0
                                        ? camera.air_encode_avg_us / 1000 : -1
    readonly property real airHandoffMs: airTimingSeen && camera.air_handoff_avg_us >= 0
                                         ? camera.air_handoff_avg_us / 1000 : -1
    readonly property var airStages: {
        var encode = widgetGalleryPreview ? 5.2 : airEncodeMs
        var tx = widgetGalleryPreview ? 8.3 : txMs
        var radioHandoff = encode >= 0 && tx >= encode ? tx - encode : -1
        var combinedTx = tx >= 0 && encode < 0
        return [
            {label: qsTr("Capture"), color: "#f1d371", ms: widgetGalleryPreview ? 2.4 : airCaptureMs},
            {label: qsTr("Encode"), color: "#f5ad5d", ms: encode},
            {label: combinedTx ? qsTr("Encode + TX") : qsTr("Handoff"), color: "#ec8567",
             ms: combinedTx ? tx : Math.max(radioHandoff, airHandoffMs),
             estimated: !combinedTx && radioHandoff >= 0 && radioHandoff > airHandoffMs}
        ]
    }
    readonly property var groundStages: {
        var rx = camera.ground_fec_sample_ms > 0
                ? averageMs(camera.curr_fec_decode_time_avg_min_max) : -1
        var parse = localVideoSeen ? averageMs(decoder.parse_and_enqueue_time) : -1
        var decode = localVideoSeen ? averageMs(decoder.decode_time) : -1
        var render = localVideoSeen ? averageMs(decoder.render_queue_and_upload_time) : -1
        var combined = localVideoSeen ? averageMs(decoder.decode_and_render_time) : -1
        var stages = [
            {label: qsTr("RX FEC"), color: "#55cba9", ms: widgetGalleryPreview ? 0.4 : rx},
            {label: qsTr("RTP queue"), color: "#63b6fc", ms: widgetGalleryPreview ? 1.2 : parse}
        ]
        if (!widgetGalleryPreview && (decode < 0 || render < 0) && combined >= 0) {
            stages.push({label: qsTr("Decode + render"), color: "#a99afa", ms: combined})
        } else {
            stages.push({label: qsTr("Decode"), color: "#a99afa", ms: widgetGalleryPreview ? 4.5 : decode})
            stages.push({label: qsTr("Render"), color: "#f589b4", ms: widgetGalleryPreview ? 2.1 : render})
        }
        return stages
    }
    readonly property real airTotalMs: totalMs(airStages)
    readonly property real groundTotalMs: totalMs(groundStages)
    readonly property real trackedTotalMs: airTotalMs < 0 && groundTotalMs < 0
                                           ? -1 : Math.max(0, airTotalMs) + Math.max(0, groundTotalMs)
    readonly property real barScaleMs: Math.max(airTotalMs, groundTotalMs, 0)
    readonly property bool airHeld: !widgetGalleryPreview && airTotalMs >= 0 &&
                                    (!airLive || (airTimingSeen && !fresh(camera.air_latency_sample_ms)) ||
                                     (txMs >= 0 && !fresh(camera.air_fec_sample_ms)))
    readonly property bool groundHeld: !widgetGalleryPreview && groundTotalMs >= 0 &&
        ((groundStages[0].ms >= 0 && (!groundLive || !fresh(camera.ground_fec_sample_ms))) ||
         (groundStages.slice(1).some(function(stage) { return stage.ms >= 0 }) &&
          !(decoder.video_timing_sample_ms > 0 ? fresh(decoder.video_timing_sample_ms)
             : fresh(decoder.rtp_picture_sample_ms) || fresh(renderedAt))))
    readonly property var sections: [
        {label: qsTr("Air"), stages: airStages, total: airTotalMs, held: airHeld},
        {label: qsTr("Ground"), stages: groundStages, total: groundTotalMs, held: groundHeld}
    ]

    function totalMs(stages) {
        var total = -1
        for (var i = 0; i < stages.length; ++i) {
            if (stages[i].ms >= 0)
                total = Math.max(total, 0) + stages[i].ms
        }
        return total
    }

    function averageMs(text) {
        var value = String(text).trim()
        var match = value.match(/avg\s*[:=]?\s*(\d+(?:[.,]\d+)?)\s*(ns|us|µs|μs|ms|s)\b/i)
                 || value.match(/^(\d+(?:[.,]\d+)?)\s*(ns|us|µs|μs|ms|s)$/i)
        if (!match)
            return -1
        var scale = {ns: 0.000001, us: 0.001, "µs": 0.001, "μs": 0.001, ms: 1, s: 1000}
        var ms = Number(match[1].replace(",", ".")) * scale[match[2].toLowerCase()]
        return isFinite(ms) ? ms : -1
    }

    function formatMs(ms) {
        if (ms < 0)
            return unavailable
        if (ms > 0 && ms < 0.01)
            return qsTr("<0.01 ms")
        return qsTr("%1 ms").arg(ms.toFixed(ms < 1 ? 2 : 1))
    }

    function fresh(timestamp) {
        return timestamp > 0 && sampleTime - timestamp < 3500
    }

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

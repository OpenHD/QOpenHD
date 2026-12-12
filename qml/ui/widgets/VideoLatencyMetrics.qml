import QtQuick 2.12

QtObject {
    property bool secondary: false
    property bool widgetGalleryPreview: false
    readonly property var camera: secondary ? _cameraStreamModelSecondary : _cameraStreamModelPrimary
    readonly property var decoder: _decodingStatistics
    readonly property bool airLive: _ohdSystemAir.is_alive
    readonly property bool groundLive: _ohdSystemGround.is_alive
    readonly property string unavailable: qsTr("N/A")
    property double sampleTime: 0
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
    readonly property real radioMs: camera.wb_video_latency_us >= 0
                                   ? camera.wb_video_latency_us / 1000 : -1
    readonly property bool captureFromFrameStart: camera.air_capture_from_frame_start === true
    readonly property var stageDescriptions: [
        [qsTr("WiFiBroadcast transit"), "#80c2d6"],
        [qsTr("Capture buffer age"), "#f1d371"],
        [qsTr("Encode"), "#f5ad5d"],
        [qsTr("Handoff"), "#ec8567"],
        [qsTr("Encode + TX"), "#ec8567"],
        [qsTr("RX FEC"), "#55cba9"],
        [qsTr("RTP queue"), "#63b6fc"],
        [qsTr("Decode"), "#a99afa"],
        [qsTr("Render"), "#f589b4"],
        [qsTr("Decode + render"), "#a99afa"],
        [qsTr("CSI / ISP capture"), "#f1d371"]
    ]

    function stage(key, ms, estimated) {
        return {key: key, label: stageDescriptions[key][0], color: stageDescriptions[key][1],
                ms: ms, estimated: estimated === true}
    }

    readonly property var airStages: {
        var encode = widgetGalleryPreview ? 5.2 : airEncodeMs
        var tx = widgetGalleryPreview ? 8.3 : txMs
        var radioHandoff = encode >= 0 && tx >= encode ? tx - encode : -1
        var combinedTx = tx >= 0 && encode < 0
        return [
            stage(captureFromFrameStart ? 10 : 1, widgetGalleryPreview ? 2.4 : airCaptureMs),
            stage(2, encode),
            stage(combinedTx ? 4 : 3, combinedTx ? tx : Math.max(radioHandoff, airHandoffMs),
                  !combinedTx && radioHandoff >= 0 && radioHandoff > airHandoffMs)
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
            stage(5, widgetGalleryPreview ? 0.4 : rx),
            stage(6, widgetGalleryPreview ? 1.2 : parse)
        ]
        if (!widgetGalleryPreview && (decode < 0 || render < 0) && combined >= 0) {
            stages.push(stage(9, combined))
        } else {
            stages.push(stage(7, widgetGalleryPreview ? 4.5 : decode))
            stages.push(stage(8, widgetGalleryPreview ? 2.1 : render))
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

    // Camera number, flags, stages 1–9, radio, uncertainty, camera FPS, and display Hz.
    // Keep this layout in sync with LanPlatformDiscovery.
    function snapshot(displayHz) {
        var flags = (airHeld ? 1 : 0) | (groundHeld ? 2 : 0) | (airStages[2].estimated ? 4 : 0) |
                    (captureFromFrameStart ? 16 : 0)
        var sample = [secondary ? 2 : 1, flags, -1, -1, -1, -1, -1, -1, -1, -1, -1, radioMs, -1,
                      encoderFps, displayHz]
        airStages.concat(groundStages).forEach(function(value) {
            sample[value.key === 10 ? 2 : value.key + 1] = value.ms
        })
        if (radioMs >= 0) {
            sample[1] = (flags & ~4) | (fresh(camera.wb_video_latency_sample_ms) ? 0 : 8)
            sample[4] = airHandoffMs
            sample[5] = -1
            sample[12] = camera.wb_video_clock_uncertainty_us / 1000
        }
        return sample
    }

    function stagesFromSnapshot(sample) {
        var available = sample && sample.length >= 11
        var radio = available && sample.length >= 13 ? sample[11] : -1
        function read(key) { return available ? sample[key + 1] : -1 }
        var flags = available ? sample[1] : 0
        var handoff = read(4) >= 0 ? 4 : 3
        var ground = radio < 0 ? [stage(5, read(5)), stage(6, read(6))]
                               : [stage(6, read(6))]
        if (read(9) >= 0)
            ground.push(stage(9, read(9)))
        else
            ground.push(stage(7, read(7)), stage(8, read(8)))
        return {
            air: [stage((flags & 16) !== 0 ? 10 : 1, read(1)), stage(2, read(2)),
                  stage(handoff, read(handoff), (flags & 4) !== 0)],
            radio: stage(0, radio, radio >= 0),
            ground: ground,
            airHeld: (flags & 1) !== 0,
            groundHeld: (flags & 2) !== 0,
            radioHeld: (flags & 8) !== 0,
            clockUncertainty: radio >= 0 ? sample[12] : -1,
            cameraFps: available && sample.length >= 15 ? sample[13] : -1,
            displayHz: available && sample.length >= 15 ? sample[14] : -1
        }
    }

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

}

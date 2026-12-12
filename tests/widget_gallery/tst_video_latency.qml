import QtQuick 2.12
import QtTest 1.2
import "../../qml/ui/widgets" as HUD

Item {
    width: 640
    height: 480
    property bool globalDragLock: false
    property int detailPanelFontPixels: 13
    QtObject {
        id: settings
        property bool show_video_latency_widget: true
        property bool show_widgets: true
        property bool qopenhd_switch_primary_secondary: false
        property int smoothing: 0
        property var saved: ({})
        function value(key, fallback) { return saved[key] === undefined ? fallback : saved[key] }
        function setValue(key, value) { saved[key] = value }
        function sync() {}
    }
    QtObject {
        id: hudOverlayGrid
        property bool widgetGalleryPreviewActive: false
        property bool m_show_horizontal_center_indicator: false
        property bool m_show_vertical_center_indicator: false
        property Item colorPicker: null
    }
    QtObject { id: _ohdSystemAir; property bool is_alive: true }
    QtObject { id: _ohdSystemGround; property bool is_alive: true }
    QtObject {
        id: _cameraStreamModelPrimary
        property int curr_set_video_fps_int: 60
        property int curr_video_measured_encoder_fps_int: 58
        property double encoder_fps_sample_ms: 0
        property double air_fec_sample_ms: 0
        property double ground_fec_sample_ms: 0
        property string curr_time_until_tx_min_max_avg: "avg 6 ms"
        property int tx_handoff_avg_us: 6000
        property int air_capture_avg_us: -1
        property int air_encode_avg_us: -1
        property int air_handoff_avg_us: -1
        property double air_latency_sample_ms: 0
        property string curr_fec_encode_time_avg_min_max: "avg 1 ms"
        property string curr_fec_decode_time_avg_min_max: "avg 1 ms"
    }
    QtObject {
        id: _cameraStreamModelSecondary
        property int curr_set_video_fps_int: 30
        property int curr_video_measured_encoder_fps_int: 29
        property double encoder_fps_sample_ms: 0
        property double air_fec_sample_ms: 0
        property double ground_fec_sample_ms: 0
        property string curr_time_until_tx_min_max_avg: "avg 8 ms"
        property int tx_handoff_avg_us: 8000
        property int air_capture_avg_us: -1
        property int air_encode_avg_us: -1
        property int air_handoff_avg_us: -1
        property double air_latency_sample_ms: 0
        property string curr_fec_encode_time_avg_min_max: "avg 2 ms"
        property string curr_fec_decode_time_avg_min_max: "avg 2 ms"
    }
    QtObject {
        id: _decodingStatistics
        property double rtp_picture_fps: 57
        property double rtp_picture_sample_ms: 0
        property double video_timing_sample_ms: 0
        property int n_rendered_frames: 0
        property string parse_and_enqueue_time: "1 ms"
        property string decode_time: "2 ms"
        property string decode_and_render_time: "4 ms"
        property string render_queue_and_upload_time: "2 ms"
        property int n_decoder_dropped_frames: 1
        property int n_renderer_dropped_frames: 2
    }
    HUD.VideoLatencyWidget { id: widget }
    TestCase {
        name: "VideoLatencyWidget"
        when: windowShown
        function test_drag_keeps_position_and_exposes_options() {
            compare(widget.parent.width, 640)
            var oldX = widget.x
            var oldY = widget.y
            mousePress(widget, 85, 50)
            tryCompare(widget, "dragging", true)
            mouseMove(widget, 64, 34, 30)
            mouseMove(widget, 43, 18, 30)
            mouseRelease(widget, 43, 18)
            tryCompare(widget.widgetDetail, "visible", true)
            verify(findChild(widget.widgetDetailComponent, "widgetTransparencySlider"))
            verify(widget.x !== oldX || widget.y !== oldY)
            var movedX = widget.x
            var movedY = widget.y
            widget.widgetDetail.close()
            tryCompare(widget, "dragging", false)
            widget.loadAlignment()
            compare(widget.x, movedX)
            compare(widget.y, movedY)
        }

        function test_air_capture_and_encode_with_and_without_tx() {
            var now = Date.now()
            settings.qopenhd_switch_primary_secondary = false
            widget.sampleTime = now
            _cameraStreamModelPrimary.air_fec_sample_ms = 0
            _cameraStreamModelPrimary.air_latency_sample_ms = now
            _cameraStreamModelPrimary.air_capture_avg_us = 2000
            _cameraStreamModelPrimary.air_encode_avg_us = 5000
            compare(widget.airTotalMs, 7)
            compare(widget.groundTotalMs, -1)
            compare(widget.airStages[0].ms, 2)
            compare(widget.airStages[1].label, "Encode")
            compare(widget.airStages[2].ms, -1)
            compare(widget.trackedTotalMs, 7)
            _cameraStreamModelPrimary.air_handoff_avg_us = 500
            compare(widget.airStages[2].label, "Handoff")
            compare(widget.airStages[2].ms, 0.5)
            verify(!widget.airStages[2].estimated)
            compare(widget.trackedTotalMs, 7.5)
            _cameraStreamModelPrimary.air_fec_sample_ms = now
            compare(widget.airStages[2].ms, 1)
            verify(widget.airStages[2].estimated)
            compare(widget.airEncodeMs, 5)
            compare(widget.airTotalMs, 8)
            _cameraStreamModelPrimary.tx_handoff_avg_us = 4000
            compare(widget.airStages[2].ms, 0.5)
            verify(!widget.airStages[2].estimated)
            widget.sampleTime = now + 4000
            compare(widget.airTotalMs, 7.5)
            verify(widget.airHeld)
            compare(widget.groundTotalMs, -1)
            compare(widget.trackedTotalMs, 7.5)
            _cameraStreamModelPrimary.air_latency_sample_ms = 0
            _cameraStreamModelPrimary.air_fec_sample_ms = 0
            _cameraStreamModelPrimary.air_handoff_avg_us = -1
            _cameraStreamModelPrimary.tx_handoff_avg_us = 6000
        }

        function test_updates_and_expires() {
            var now = Date.now()
            widget.sampleTime = now
            _cameraStreamModelPrimary.encoder_fps_sample_ms = now
            _cameraStreamModelPrimary.air_fec_sample_ms = now
            _cameraStreamModelSecondary.encoder_fps_sample_ms = now
            _decodingStatistics.rtp_picture_sample_ms = now
            compare(widget.encoderFps, 58)
            compare(widget.rxFps, 57)
            compare(widget.txMs, 6)
            settings.qopenhd_switch_primary_secondary = true
            compare(widget.encoderFps, 29)
            compare(widget.renderFps, -1)
            widget.sampleTime = now + 4000
            compare(widget.encoderFps, 29)
            compare(widget.rxFps, 57)
            compare(widget.txMs, -1)
            compare(widget.airTotalMs, -1)
            compare(widget.groundTotalMs, 5)
            verify(widget.groundHeld)
        }

        function test_milliseconds_and_nonoverlapping_stages() {
            var now = Date.now()
            settings.qopenhd_switch_primary_secondary = false
            widget.sampleTime = now
            _cameraStreamModelPrimary.air_fec_sample_ms = now
            _cameraStreamModelPrimary.ground_fec_sample_ms = now
            _decodingStatistics.rtp_picture_sample_ms = now
            _decodingStatistics.render_queue_and_upload_time = "2 ms"
            compare(widget.averageMs("min=10us max=1ms avg=500us"), 0.5)
            compare(widget.averageMs("Min:1ms, Max:2msAvg:1.50ms, "), 1.5)
            compare(widget.averageMs("1.2s"), 1200)
            compare(widget.averageMs("?"), -1)
            compare(widget.formatMs(0.5), "0.50 ms")
            compare(widget.airTotalMs, 6)
            compare(widget.groundTotalMs, 6)
            compare(widget.airStages[2].label, "Encode + TX")
            compare(widget.trackedTotalMs, 12)
            compare(findChild(widget, "trackedLatencyTotal").text, "12.0 ms tracked")
            _cameraStreamModelPrimary.tx_handoff_avg_us = 9000
            compare(widget.airTotalMs, 9)
            compare(widget.groundTotalMs, 6)
            compare(widget.trackedTotalMs, 15)
            compare(widget.barScaleMs, 9)
            var air = findChild(widget, "latencySection0")
            var ground = findChild(widget, "latencySection1")
            verify(air)
            verify(ground)
            tryVerify(function() { return air.height > 0 && ground.y >= air.y + air.height })
            verify(ground.y + ground.height <= widget.height)
            _cameraStreamModelPrimary.tx_handoff_avg_us = 6000
            _decodingStatistics.render_queue_and_upload_time = "?"
            compare(widget.groundStages.length, 3)
            compare(widget.groundStages[2].ms, 4)
            compare(widget.groundTotalMs, 6)
            _decodingStatistics.video_timing_sample_ms = now
            widget.sampleTime = now + 5000
            _decodingStatistics.rtp_picture_sample_ms = now + 5000
            verify(widget.groundHeld)
            compare(widget.groundTotalMs, 6)
            _cameraStreamModelPrimary.ground_fec_sample_ms = now + 5000
            _decodingStatistics.video_timing_sample_ms = now + 5000
            verify(!widget.groundHeld)
            _decodingStatistics.video_timing_sample_ms = 0
        }
    }
}

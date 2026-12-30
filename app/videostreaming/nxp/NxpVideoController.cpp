#include "NxpVideoController.hpp"
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
#include "../rockchip/GroundOsdRecorder.hpp"
#endif
#include "videostreaming/vscommon/QOpenHDVideoHelper.hpp"
#include "videostreaming/vscommon/decodingstatistcs.h"
#include <QGuiApplication>
#include <qpa/qplatformnativeinterface.h>
#include <QDebug>
#include <QDateTime>
#include <QPlatformSurfaceEvent>
#include <QThread>
#include <wayland-client.h>
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <private/qguiapplication_p.h>
#include <qpa/qplatformintegration.h>
#endif

namespace {
QPlatformNativeInterface* nativeInterface() {
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    return QGuiApplicationPrivate::platformIntegration()->nativeInterface();
#else
    return QGuiApplication::platformNativeInterface();
#endif
}
}

#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
NxpVideoController::NxpVideoController(QQuickWindow* window, GroundOsdRecorder* recorder)
    : window_(window), recorder_(recorder) {
#else
NxpVideoController::NxpVideoController(QQuickWindow* window) : window_(window) {
#endif
    window->installEventFilter(this);
    timer_.setInterval(1000);
    connect(&timer_, &QTimer::timeout, this, [this] { refresh(); });
    // Stop the native child before Qt destroys its parent surface.
    connect(window, &QObject::destroyed, this, [this] { timer_.stop(); input_.reset(); presenter_.reset(); });
    timer_.start(); refresh();
    // Opt-in hardware regression: prove video presentation survives a blocked
    // GUI thread. This is never enabled by a product setting or UI action.
    const int blockMs = qEnvironmentVariableIntValue("QOPENHD_NXP_TEST_BLOCK_GUI_MS");
    if (blockMs > 0 && blockMs <= 10000) QTimer::singleShot(4000, this, [this, blockMs] {
        if (!presenter_) return;
        const auto before = presenter_->presented.load();
        qWarning() << "Native test: blocking GUI for" << blockMs << "ms";
        QThread::msleep(blockMs);
        qWarning() << "Native test: video presentations while GUI blocked:" << (presenter_->presented.load() - before);
    });
}
NxpVideoController::~NxpVideoController() { input_.reset(); presenter_.reset(); }
bool NxpVideoController::eventFilter(QObject* object, QEvent* event) {
    if (object == window_ && event->type() == QEvent::PlatformSurface &&
        static_cast<QPlatformSurfaceEvent*>(event)->surfaceEventType() == QPlatformSurfaceEvent::SurfaceAboutToBeDestroyed) {
        input_.reset(); presenter_.reset(); config_.clear();
    }
    return QObject::eventFilter(object, event);
}
void NxpVideoController::refresh() {
    if (!window_) return;
    if (!presenter_) {
        if (!QGuiApplication::platformName().startsWith("wayland")) {
            qWarning() << "Native video requires the Qt Wayland platform; no software decoder fallback";
            timer_.stop(); return;
        }
        auto native = nativeInterface();
        auto display = static_cast<wl_display*>(native->nativeResourceForIntegration("wl_display"));
        auto surface = static_cast<wl_surface*>(native->nativeResourceForWindow("surface", window_));
        if (!display || !surface) return; // Window has not been exposed yet.
        presenter_ = std::make_unique<nxp::WaylandVideo>(display, surface, [this, surface] {
            // Stacking and position are double-buffered on the parent. Queue
            // only setup and layout changes on its Qt thread. The video thread
            // can keep presenting even when the HUD is busy.
            QMetaObject::invokeMethod(this, [this, surface] {
                if (!window_ || !presenter_ || presenter_->state != 1) return;
                auto native = nativeInterface();
                if (native->nativeResourceForWindow("surface", window_) != surface) return;
                auto display = static_cast<wl_display*>(native->nativeResourceForIntegration("wl_display"));
                if (!display) return;
                wl_surface_commit(surface);
                wl_display_flush(display);
                if (!input_) refresh();
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
                if (presenter_->committed.load() > 0) window_->setProperty("liveVideoReady", true);
#endif
                window_->update();
            }, Qt::QueuedConnection);
        });
    }
    auto settings = QOpenHDVideoHelper::read_config_from_settings();
    if (presenter_->state < 0) {
        input_.reset();
        DecodingStatistcs::instance().set_decoding_type("Native presentation unavailable: check compositor log");
        return;
    }
    if (presenter_->state == 0) return;
    if (input_) {
        auto& stats = DecodingStatistcs::instance();
        const auto now = nxp::monotonicUs();
        const auto received = input_->received.load();
        if (lastRxSampleUs_ && received > lastPictureCount_ && now > lastRxSampleUs_) {
            stats.set_rtp_picture_fps((received - lastPictureCount_) * 1000000.0 / (now - lastRxSampleUs_));
            stats.set_rtp_picture_sample_ms(QDateTime::currentMSecsSinceEpoch());
        }
        lastPictureCount_ = received;
        lastRxSampleUs_ = now;
        stats.set_n_decoder_dropped_frames(int(input_->dropped.load()));
        stats.set_n_rendered_frames(presenter_->hasPresentationFeedback ? int(presenter_->presented.load()) : -1);
        stats.set_n_renderer_dropped_frames(int(presenter_->replaced.load()));
        const auto timing = presenter_->takeTiming();
        const auto decodeTiming = input_->takeDecodeTiming();
        const auto stage = [&timing](uint64_t total) {
            return timing.samples ? QString::number(total / (1000.0 * timing.samples), 'f', 3) + " ms" : QStringLiteral("?");
        };
        if (timing.samples) {
            stats.set_parse_and_enqueue_time(stage(timing.queueUs));
            stats.set_decode_time(stage(timing.decodeUs));
            stats.set_render_queue_and_upload_time(stage(timing.renderUs));
            stats.set_video_timing_sample_ms(QDateTime::currentMSecsSinceEpoch());
        } else if (decodeTiming.samples) {
            // Some compositors do not advertise usable presentation feedback.
            // The input queue and decode timestamps are still measured locally.
            const auto measuredStage = [&decodeTiming](uint64_t total) {
                return QString::number(total / (1000.0 * decodeTiming.samples), 'f', 3) + " ms";
            };
            stats.set_parse_and_enqueue_time(measuredStage(decodeTiming.queueUs));
            stats.set_decode_time(measuredStage(decodeTiming.decodeUs));
            stats.set_render_queue_and_upload_time("?");
            stats.set_video_timing_sample_ms(QDateTime::currentMSecsSinceEpoch());
        }
        if (qEnvironmentVariableIntValue("QOPENHD_NXP_VIDEO_STATS")) {
            const auto shown = presenter_->presented.load();
            qWarning() << "Native stats: decoded" << input_->decoded.load() << "input-dropped" << input_->dropped.load()
                       << "errors" << input_->errors.load() << "submitted" << presenter_->committed.load()
                       << "presented" << shown << "superseded" << presenter_->replaced.load()
                       << "compositor-discarded" << presenter_->discarded.load()
                       << "mean-complete-AU-to-feedback-us" << (shown ? presenter_->totalPresentUs.load()/shown : 0)
                       << "max-us" << presenter_->maxPresentUs.load()
                       << "damaged" << input_->damaged.load();
            if (timing.samples) {
                qWarning() << "Native RX ms queue" << stage(timing.queueUs)
                           << "decode" << stage(timing.decodeUs)
                           << "render" << stage(timing.renderUs)
                           << "total" << stage(timing.queueUs + timing.decodeUs + timing.renderUs)
                           << "presented samples" << timing.samples
                           << "max-presentation-gap-us" << timing.maxGapUs;
            }
        }
    }
    auto stream = settings.generic.qopenhd_switch_primary_secondary ? settings.secondary_stream_config : settings.primary_stream_config;
    QString config = QString("%1:%2:%3:%4").arg(QString::fromStdString(stream.udp_rtp_input_ip_address))
        .arg(stream.udp_rtp_input_port).arg(int(stream.video_codec)).arg(settings.generic.dev_disable_primary_video);
    const bool stretch = QOpenHDVideoHelper::get_primary_video_scale_to_fit();
    const int rotation = settings.generic.extra_screen_rotation;
    presenter_->resize(window_->width(), window_->height(), stretch, rotation);
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    recorder_->setVideoLayout(stretch, rotation);
#endif
    if (config == config_) return;
    input_.reset();
    lastPictureCount_ = 0;
    lastRxSampleUs_ = 0;
    auto& stats = DecodingStatistcs::instance();
    stats.set_rtp_picture_sample_ms(0);
    stats.set_video_timing_sample_ms(0);
    stats.set_parse_and_enqueue_time("?");
    stats.set_decode_time("?");
    stats.set_render_queue_and_upload_time("?");
    (void)presenter_->takeTiming();
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    recorder_->clearVideo();
#endif
    if (settings.generic.dev_disable_primary_video) { config_ = config; return; }
    if (stream.video_codec != QOpenHDVideoHelper::VideoCodecH264 && stream.video_codec != QOpenHDVideoHelper::VideoCodecH265) {
        qWarning() << "Native video supports H.264 and H.265"; config_ = config; return;
    }
    try {
        input_ = std::make_unique<nxp::UdpVideo>(stream.video_codec == QOpenHDVideoHelper::VideoCodecH265,
            stream.udp_rtp_input_ip_address, stream.udp_rtp_input_port,
            [this](std::shared_ptr<nxp::DecodedFrame> frame) {
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
                recorder_->submitVideo(frame);
#endif
                presenter_->submit(std::move(frame));
            });
#if defined(QOPENHD_ENABLE_RPI_VIDEO)
        DecodingStatistcs::instance().set_decoding_type("Pi FFmpeg / independent Wayland DMA-BUF");
#elif defined(QOPENHD_ENABLE_ROCKCHIP_VIDEO)
        DecodingStatistcs::instance().set_decoding_type("Rockchip MPP / independent Wayland DMA-BUF");
#else
        DecodingStatistcs::instance().set_decoding_type("NXP Hantro / independent Wayland DMA-BUF");
#endif
        config_ = config;
        qWarning() << "Native video listening" << config;
    } catch (const std::exception& error) { qWarning() << "Native video:" << error.what(); }
}

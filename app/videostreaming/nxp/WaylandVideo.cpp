#include "WaylandVideo.hpp"
#include "linux-dmabuf-client-protocol.h"
#include "viewporter-client-protocol.h"
#include "presentation-time-client-protocol.h"
#include "UdpVideo.hpp"
#include <wayland-client.h>
#include <drm_fourcc.h>
#include <sys/eventfd.h>
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
#include <sys/mman.h>
#endif
#include <unistd.h>
#include <poll.h>
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#include <cerrno>
#include <vector>

namespace nxp {
namespace {
struct Buffer {
    wl_buffer* proxy = nullptr;
    std::shared_ptr<DecodedFrame> frame;
    bool busy = true;
};
void bufferRelease(void* data, wl_buffer*) {
    auto buffer = static_cast<Buffer*>(data);
    buffer->busy = false; buffer->frame.reset();
}
const wl_buffer_listener bufferListener{bufferRelease};
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
void frameReady(void* data, wl_callback* callback, uint32_t) {
    *static_cast<wl_callback**>(data) = nullptr;
    wl_callback_destroy(callback);
}
const wl_callback_listener frameListener{frameReady};
#endif
struct Feedback {
    struct wp_presentation_feedback* proxy = nullptr;
    WaylandVideo* video;
    uint64_t receivedUs;
    uint64_t decodeStartUs;
    uint64_t decodedUs;
    bool monotonicClock;
};
void syncOutput(void*, struct wp_presentation_feedback*, wl_output*) {}
void presented(void* data, struct wp_presentation_feedback* proxy, uint32_t secondsHigh,
               uint32_t secondsLow, uint32_t nanoseconds,
               uint32_t, uint32_t, uint32_t, uint32_t) {
    auto& feedback = *static_cast<Feedback*>(data);
    auto elapsed = monotonicUs() - feedback.receivedUs;
    const uint64_t timestamp = ((uint64_t(secondsHigh) << 32) | secondsLow) * 1000000 + nanoseconds / 1000;
    if (feedback.monotonicClock && feedback.receivedUs > 0 &&
        feedback.receivedUs <= feedback.decodeStartUs && feedback.decodeStartUs <= feedback.decodedUs &&
        feedback.decodedUs <= timestamp) {
        feedback.video->addTiming(feedback.decodeStartUs - feedback.receivedUs,
                                  feedback.decodedUs - feedback.decodeStartUs,
                                  timestamp - feedback.decodedUs, timestamp);
    }
    ++feedback.video->presented;
    feedback.video->totalPresentUs += elapsed;
    feedback.video->maxPresentUs = std::max(feedback.video->maxPresentUs.load(), elapsed);
    wp_presentation_feedback_destroy(proxy); feedback.proxy = nullptr;
}
void discarded(void* data, struct wp_presentation_feedback* proxy) {
    auto& feedback = *static_cast<Feedback*>(data);
    ++feedback.video->discarded;
    wp_presentation_feedback_destroy(proxy); feedback.proxy = nullptr;
}
const wp_presentation_feedback_listener feedbackListener{syncOutput, presented, discarded};
void clockId(void* data, wp_presentation*, uint32_t id) {
    *static_cast<bool*>(data) = id == CLOCK_MONOTONIC;
}
const wp_presentation_listener presentationListener{clockId};
struct Globals {
    wl_compositor* compositor = nullptr;
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    wl_shm* shm = nullptr;
#endif
    wl_subcompositor* subcompositor = nullptr;
    zwp_linux_dmabuf_v1* dmabuf = nullptr;
    wp_viewporter* viewporter = nullptr;
    wp_presentation* presentation = nullptr;
    bool linearNv12 = false;
    bool monotonicPresentationClock = false;
};
void format(void*, zwp_linux_dmabuf_v1*, uint32_t) {}
void modifier(void* data, zwp_linux_dmabuf_v1*, uint32_t f, uint32_t hi, uint32_t lo) {
    if (f == DRM_FORMAT_NV12 && hi == 0 && lo == 0) static_cast<Globals*>(data)->linearNv12 = true;
}
const zwp_linux_dmabuf_v1_listener dmaListener{format, modifier};
void global(void* data, wl_registry* registry, uint32_t id, const char* name, uint32_t version) {
    auto& g = *static_cast<Globals*>(data);
    if (!std::strcmp(name, "wl_compositor"))
        g.compositor = static_cast<wl_compositor*>(wl_registry_bind(registry, id, &wl_compositor_interface, std::min(version, 4u)));
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    else if (!std::strcmp(name, "wl_shm"))
        g.shm = static_cast<wl_shm*>(wl_registry_bind(registry, id, &wl_shm_interface, 1));
#endif
    else if (!std::strcmp(name, "wl_subcompositor"))
        g.subcompositor = static_cast<wl_subcompositor*>(wl_registry_bind(registry, id, &wl_subcompositor_interface, 1));
    else if (!std::strcmp(name, "wp_viewporter"))
        g.viewporter = static_cast<wp_viewporter*>(wl_registry_bind(registry, id, &wp_viewporter_interface, 1));
    else if (!std::strcmp(name, "wp_presentation")) {
        g.presentation = static_cast<wp_presentation*>(wl_registry_bind(registry, id, &wp_presentation_interface, 1));
        wp_presentation_add_listener(g.presentation, &presentationListener, &g.monotonicPresentationClock);
    }
    else if (!std::strcmp(name, "zwp_linux_dmabuf_v1") && version >= 3) {
        g.dmabuf = static_cast<zwp_linux_dmabuf_v1*>(wl_registry_bind(registry, id, &zwp_linux_dmabuf_v1_interface, 3));
        zwp_linux_dmabuf_v1_add_listener(g.dmabuf, &dmaListener, &g);
    }
}
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
// Map the child before Qt starts constructing the HUD. Weston can then
// repaint the first live buffer without waiting for another parent commit.
// A zero-filled ARGB pixel is transparent and never counts as video.
void mapTransparentPixel(wl_shm* shm, wl_surface* surface) {
    if (!shm) return;
    const int fd = memfd_create("qopenhd-startup", MFD_CLOEXEC);
    if (fd < 0) return;
    auto pool = ftruncate(fd, 4) == 0 ? wl_shm_create_pool(shm, fd, 4) : nullptr;
    close(fd);
    if (!pool) return;
    auto pixel = wl_shm_pool_create_buffer(pool, 0, 1, 1, 4, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    if (!pixel) return;
    wl_surface_attach(surface, pixel, 0, 0);
    wl_surface_damage(surface, 0, 0, 1, 1);
    wl_surface_commit(surface);
    wl_buffer_destroy(pixel);
}
#endif
void removed(void*, wl_registry*, uint32_t) {}
const wl_registry_listener registryListener{global, removed};
}
WaylandVideo::WaylandVideo(wl_display* display, wl_surface* parent, std::function<void()> notifyParent) {
    wake_ = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (wake_ < 0) throw std::runtime_error("video eventfd failed");
    try { thread_ = std::thread([this, display, parent, notifyParent] { run(display, parent, notifyParent); }); }
    catch (...) { close(wake_); throw; }
}
WaylandVideo::~WaylandVideo() {
    stop_ = true; uint64_t one = 1; (void)write(wake_, &one, sizeof(one));
    thread_.join(); close(wake_);
}
void WaylandVideo::resize(int width, int height, bool stretch, int rotation) {
    std::lock_guard<std::mutex> lock(mutex_);
    width_ = width; height_ = height; stretch_ = stretch; rotation_ = rotation;
}
void WaylandVideo::submit(std::shared_ptr<DecodedFrame> frame) {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (latest_) ++replaced;
        latest_ = std::move(frame);
    }
    uint64_t one = 1; (void)write(wake_, &one, sizeof(one));
}
void WaylandVideo::addTiming(uint64_t queueUs, uint64_t decodeUs, uint64_t renderUs, uint64_t presentedUs) {
    std::lock_guard<std::mutex> lock(timingMutex_);
    // Keep the previous presentation across stats windows, including windows
    // with no video. A stalled picture would otherwise hide its own gap.
    if (lastPresentedUs_ && presentedUs > lastPresentedUs_)
        timing_.maxGapUs = std::max(timing_.maxGapUs, presentedUs - lastPresentedUs_);
    lastPresentedUs_ = std::max(lastPresentedUs_, presentedUs);
    ++timing_.samples;
    timing_.queueUs += queueUs;
    timing_.decodeUs += decodeUs;
    timing_.renderUs += renderUs;
}
WaylandVideo::Timing WaylandVideo::takeTiming() {
    std::lock_guard<std::mutex> lock(timingMutex_);
    const auto sample = timing_;
    timing_ = {};
    return sample;
}
void WaylandVideo::run(wl_display* display, wl_surface* parent, const std::function<void()>& notifyParent) {
    Globals g;
    auto queue = wl_display_create_queue(display);
    auto wrapper = static_cast<wl_display*>(wl_proxy_create_wrapper(display));
    wl_proxy_set_queue(reinterpret_cast<wl_proxy*>(wrapper), queue);
    auto registry = wl_display_get_registry(wrapper);
    wl_proxy_wrapper_destroy(wrapper);
    wl_registry_add_listener(registry, &registryListener, &g);
    wl_surface* surface = nullptr; wl_subsurface* sub = nullptr; wp_viewport* viewport = nullptr;
    std::vector<std::unique_ptr<Buffer>> buffers;
    std::vector<std::unique_ptr<Feedback>> feedbacks;
    std::array<int, 9> appliedLayout{};
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    // A KMS plane can retain the current and pending buffers until the
    // page-flip event releases the previous scanout buffer.
    constexpr size_t maxBuffers = 3;
    wl_callback* repaintPending = nullptr;
    const auto* mailbox = std::getenv("QOPENHD_ROCKCHIP_MAILBOX");
    const bool paceAtRepaint = !mailbox || std::strcmp(mailbox, "1") != 0;
#else
    constexpr size_t maxBuffers = 2;
#endif
    try {
        if (wl_display_roundtrip_queue(display, queue) < 0 || wl_display_roundtrip_queue(display, queue) < 0)
            throw std::runtime_error("Wayland registry failed");
        if (!g.compositor || !g.subcompositor || !g.dmabuf || !g.viewporter || !g.linearNv12)
            throw std::runtime_error("Wayland requires subcompositor, viewporter, linux-dmabuf v3 and linear NV12");
        surface = wl_compositor_create_surface(g.compositor);
        sub = wl_subcompositor_get_subsurface(g.subcompositor, surface, parent);
        wl_subsurface_place_below(sub, parent);
        wl_subsurface_set_desync(sub);
        viewport = wp_viewporter_get_viewport(g.viewporter, surface);
        auto region = wl_compositor_create_region(g.compositor);
        wl_surface_set_input_region(surface, region); wl_region_destroy(region);
        std::fprintf(stderr, "Native video: independent desynchronized DMA-BUF subsurface ready\n");
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
        mapTransparentPixel(g.shm, surface);
#endif
        hasPresentationFeedback = g.presentation != nullptr;
        state = 1;
        notifyParent();
        while (!stop_) {
            if (wl_display_dispatch_queue_pending(display, queue) < 0) break;
            for (auto i = buffers.begin(); i != buffers.end();) {
                if (!(*i)->busy) { wl_buffer_destroy((*i)->proxy); i = buffers.erase(i); ++released; }
                else ++i;
            }
            feedbacks.erase(std::remove_if(feedbacks.begin(), feedbacks.end(),
                [](const auto& feedback) { return feedback->proxy == nullptr; }), feedbacks.end());
            std::shared_ptr<DecodedFrame> next;
            int width, height, rotation; bool stretch;
            {
                std::lock_guard<std::mutex> lock(mutex_);
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
                // Leave a submitted frame in place until the compositor has
                // repainted it. Keep only the newest waiting decoder output.
                const bool canCommit = !repaintPending && buffers.size() < maxBuffers;
#else
                const bool canCommit = buffers.size() < maxBuffers;
#endif
                if (canCommit) next.swap(latest_);
                width = width_; height = height_; rotation = rotation_; stretch = stretch_;
            }
            if (next && width > 0 && height > 0) {
                const auto& m = *next;
                int fd = next->dmaFd();
                if (fd < 0) throw std::runtime_error("VPU allocator did not export a DMA-BUF fd");
                auto params = zwp_linux_dmabuf_v1_create_params(g.dmabuf);
                zwp_linux_buffer_params_v1_add(params, fd, 0, m.yOffset, m.yStride, 0, 0);
                zwp_linux_buffer_params_v1_add(params, fd, 1, m.uvOffset, m.uvStride, 0, 0);
                auto buffer = std::make_unique<Buffer>(); buffer->frame = next;
                buffer->proxy = zwp_linux_buffer_params_v1_create_immed(params, m.paddedWidth,
                    m.paddedHeight, DRM_FORMAT_NV12, 0);
                zwp_linux_buffer_params_v1_destroy(params);
                wl_buffer_add_listener(buffer->proxy, &bufferListener, buffer.get());
                int transform = rotation == 90 ? WL_OUTPUT_TRANSFORM_90 : rotation == 180 ? WL_OUTPUT_TRANSFORM_180 :
                                rotation == 270 ? WL_OUTPUT_TRANSFORM_270 : WL_OUTPUT_TRANSFORM_NORMAL;
                // Source coordinates are expressed after buffer transform. Use actual
                // visible size; padding is excluded by the viewport source rectangle.
                double sw = next->width, sh = next->height;
                double sx = next->cropLeft, sy = next->cropTop;
                if (rotation == 90) { std::swap(sw, sh); std::swap(sx, sy); sy = m.paddedWidth - next->cropLeft - next->width; }
                else if (rotation == 180) { sx = m.paddedWidth - sx - sw; sy = m.paddedHeight - sy - sh; }
                else if (rotation == 270) { std::swap(sw, sh); std::swap(sx, sy); sx = m.paddedHeight - next->cropTop - next->height; }
                int dw = width, dh = height;
                if (!stretch) {
                    double scale = std::min(width / sw, height / sh);
                    dw = std::max(1, int(sw * scale)); dh = std::max(1, int(sh * scale));
                }
                const auto sourceX = wl_fixed_from_double(sx), sourceY = wl_fixed_from_double(sy);
                const auto sourceW = wl_fixed_from_double(sw), sourceH = wl_fixed_from_double(sh);
                const int x = (width-dw)/2, y = (height-dh)/2;
                const std::array<int, 9> layout{transform, sourceX, sourceY, sourceW, sourceH, dw, dh, x, y};
                // Wayland retains layout state across commits. A new picture
                // normally changes only the buffer, damage and timestamps.
                const bool layoutChanged = layout != appliedLayout;
                if (layoutChanged) {
                    wl_surface_set_buffer_transform(surface, transform);
                    wp_viewport_set_source(viewport, sourceX, sourceY, sourceW, sourceH);
                    wp_viewport_set_destination(viewport, dw, dh);
                    // NV12 has no alpha. Let the compositor skip blending it.
                    auto opaque = wl_compositor_create_region(g.compositor);
                    wl_region_add(opaque, 0, 0, dw, dh);
                    wl_surface_set_opaque_region(surface, opaque);
                    wl_region_destroy(opaque);
                    wl_subsurface_set_position(sub, x, y);
                    appliedLayout = layout;
                }
                wl_surface_attach(surface, buffer->proxy, 0, 0);
                wl_surface_damage(surface, 0, 0, dw, dh);
                if (g.presentation && feedbacks.size() < 16) {
                    auto feedback = std::make_unique<Feedback>();
                    feedback->video = this; feedback->receivedUs = next->receivedUs;
                    feedback->decodeStartUs = next->decodeStartUs;
                    feedback->decodedUs = next->decodedUs;
                    feedback->monotonicClock = g.monotonicPresentationClock;
                    feedback->proxy = wp_presentation_feedback(g.presentation, surface);
                    wp_presentation_feedback_add_listener(feedback->proxy, &feedbackListener, feedback.get());
                    feedbacks.push_back(std::move(feedback));
                }
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
                if (paceAtRepaint) {
                    repaintPending = wl_surface_frame(surface);
                    wl_callback_add_listener(repaintPending, &frameListener, &repaintPending);
                }
#endif
                wl_surface_commit(surface);
                buffers.push_back(std::move(buffer)); ++committed;
                if (layoutChanged) notifyParent();
            }
            // Use libwayland's multi-reader protocol alongside Qt's event reader.
            while (wl_display_prepare_read_queue(display, queue) != 0)
                if (wl_display_dispatch_queue_pending(display, queue) < 0) throw std::runtime_error("Wayland dispatch failed");
            int flushed = wl_display_flush(display);
            if (flushed < 0 && errno != EAGAIN) {
                wl_display_cancel_read(display);
                throw std::runtime_error("Wayland flush failed");
            }
            pollfd fds[] = {{wl_display_get_fd(display), short(POLLIN | (flushed < 0 ? POLLOUT : 0)), 0}, {wake_, POLLIN, 0}};
            int result = poll(fds, 2, 100);
            if (result > 0 && (fds[0].revents & POLLIN)) {
                if (wl_display_read_events(display) < 0) throw std::runtime_error("Wayland read failed");
            } else wl_display_cancel_read(display);
            if (result > 0 && (fds[0].revents & (POLLERR | POLLHUP | POLLNVAL)))
                throw std::runtime_error("Wayland connection closed");
            if (fds[1].revents & POLLIN) { uint64_t value; (void)read(wake_, &value, sizeof(value)); }
        }
    } catch (const std::exception& error) { std::fprintf(stderr, "Native presentation: %s\n", error.what()); }
    state = -1;
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    if (repaintPending) wl_callback_destroy(repaintPending);
#endif
    if (surface) { wl_surface_attach(surface, nullptr, 0, 0); wl_surface_commit(surface); }
    if (viewport) wp_viewport_destroy(viewport);
    if (sub) wl_subsurface_destroy(sub);
    if (surface) wl_surface_destroy(surface);
    for (auto& buffer : buffers) wl_buffer_destroy(buffer->proxy);
    for (auto& feedback : feedbacks) if (feedback->proxy) wp_presentation_feedback_destroy(feedback->proxy);
    if (g.presentation) wp_presentation_destroy(g.presentation);
    if (g.viewporter) wp_viewporter_destroy(g.viewporter);
    if (g.dmabuf) zwp_linux_dmabuf_v1_destroy(g.dmabuf);
    if (g.subcompositor) wl_subcompositor_destroy(g.subcompositor);
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    if (g.shm) wl_shm_destroy(g.shm);
#endif
    if (g.compositor) wl_compositor_destroy(g.compositor);
    wl_registry_destroy(registry); wl_display_flush(display); wl_event_queue_destroy(queue);
}
}

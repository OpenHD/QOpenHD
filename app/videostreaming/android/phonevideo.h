#pragma once
#include "nativeavc.h"
#include <android/native_window_jni.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>
#include <sys/resource.h>
#include <nalu/NALU.hpp>
#include <QDebug>

namespace phoneavc {
class Video {
    ANativeWindow *window;
    AMediaCodec *codec = nullptr;
    Bytes sps, pps;
    std::thread output;
    std::atomic<bool> drain{false}, failed{false};
    std::atomic<int64_t> lastOutput{0};
    bool priority, requestLowLatency;
    static int64_t micros() {
        return std::chrono::duration_cast<std::chrono::microseconds>(Clock::now().time_since_epoch())
            .count();
    }
    void prioritize() const {
        // Best effort only. Android can deny a negative nice value.
        if (priority)
            setpriority(PRIO_PROCESS, 0, -4);
    }
    void stop() {
        drain = false;
        if (output.joinable())
            output.join();
        if (codec) {
            AMediaCodec_stop(codec);
            AMediaCodec_delete(codec);
            codec = nullptr;
        }
    }
    void readOutput() {
        prioritize();
        while (drain) {
            AMediaCodecBufferInfo info{};
            auto i = AMediaCodec_dequeueOutputBuffer(codec, &info, 10000);
            if (i >= 0) {
                const bool render =
                    info.size > 0 && !(info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG);
                if (AMediaCodec_releaseOutputBuffer(codec, size_t(i), render) != AMEDIA_OK ||
                    (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM)) {
                    failed = true;
                    break;
                }
                if (render) {
                    const auto now = micros();
                    lastOutput = now;
                    latencyMs = int((now - info.presentationTimeUs) / 1000);
                    ++rendered;
                }
            } else if (i == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
                auto *f = AMediaCodec_getOutputFormat(codec);
                int32_t w = 0, h = 0;
                if (f) {
                    AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_WIDTH, &w);
                    AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_HEIGHT, &h);
                    if (w > 0 && h > 0) {
                        width = w;
                        height = h;
                    }
                    AMediaFormat_delete(f);
                }
            } else if (i != AMEDIACODEC_INFO_TRY_AGAIN_LATER &&
                       i != AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) {
                failed = true;
                break;
            }
        }
    }
    bool configure(const Picture &pic, bool low) {
        const auto wh = NALU(pic.sps.data(), pic.sps.size()).sps_get_width_height();
        if (wh[0] <= 0 || wh[1] <= 0 || wh[0] > 8192 || wh[1] > 8192)
            return false;
        codec = AMediaCodec_createDecoderByType("video/avc");
        if (!codec)
            return false;
        auto *f = AMediaFormat_new();
        AMediaFormat_setString(f, AMEDIAFORMAT_KEY_MIME, "video/avc");
        AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_WIDTH, wh[0]);
        AMediaFormat_setInt32(f, AMEDIAFORMAT_KEY_HEIGHT, wh[1]);
        AMediaFormat_setBuffer(f, "csd-0", pic.sps.data(), pic.sps.size());
        AMediaFormat_setBuffer(f, "csd-1", pic.pps.data(), pic.pps.size());
        if (priority)
            AMediaFormat_setInt32(f, "priority", 0);
        if (low)
            AMediaFormat_setInt32(f, "low-latency", 1);
        auto result = AMediaCodec_configure(codec, f, window, nullptr, 0);
        AMediaFormat_delete(f);
        if (result != AMEDIA_OK || AMediaCodec_start(codec) != AMEDIA_OK) {
            AMediaCodec_delete(codec);
            codec = nullptr;
            return false;
        }
        sps = pic.sps;
        pps = pic.pps;
        failed = false;
        lastOutput = micros();
        drain = true;
        output = std::thread([this] { readOutput(); });
        return true;
    }
    bool submit(const Picture &pic) {
        if (codec &&
            (failed || micros() - lastOutput.load() > 300000 || sps != pic.sps || pps != pic.pps)) {
            ++resets;
            stop();
        }
        if (!codec) {
            if (!pic.idr)
                return false;
            prioritize();
            if (!configure(pic, requestLowLatency)) {
                if (!requestLowLatency)
                    return false;
                requestLowLatency = false;
                if (!configure(pic, false))
                    return false;
            }
        }
        auto i = AMediaCodec_dequeueInputBuffer(codec, 8000);
        if (i < 0) {
            ++resets;
            stop();
            return false;
        }
        size_t capacity = 0;
        auto *ptr = AMediaCodec_getInputBuffer(codec, size_t(i), &capacity);
        if (!ptr || capacity < pic.data.size()) {
            ++resets;
            stop();
            return false;
        }
        std::copy(pic.data.begin(), pic.data.end(), ptr);
        if (AMediaCodec_queueInputBuffer(codec, size_t(i), 0, pic.data.size(), micros(), 0) !=
            AMEDIA_OK) {
            ++resets;
            stop();
            return false;
        }
        return true;
    }

  public:
    std::atomic<int> width{0}, height{0}, latencyMs{0};
    std::atomic<unsigned> rendered{0}, resets{0};
    Clock::time_point sampled = Clock::now();
    uint64_t previousPictures = 0;
    unsigned previousReleased = 0;
    std::unique_ptr<Receiver> rx;
    Video(JNIEnv *env, jobject surface, bool preferVideo, bool low)
        : window(ANativeWindow_fromSurface(env, surface)), priority(preferVideo),
          requestLowLatency(low) {}
    bool start(int port) {
        rx = std::make_unique<Receiver>();
        return window && rx->start(port, [this](const Picture &pic) { return submit(pic); });
    }
    ~Video() {
        rx.reset(); // join both workers before touching codec or surface
        stop();
        if (window)
            ANativeWindow_release(window);
    }
};
} // namespace phoneavc

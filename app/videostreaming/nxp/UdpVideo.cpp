#include "UdpVideo.hpp"
#include "RtpAccessUnit.hpp"
#if !defined(QOPENHD_ENABLE_ROCKCHIP_VIDEO) && !defined(QOPENHD_ENABLE_RPI_VIDEO)
#include "VpuApi.hpp"
#endif
#include <arpa/inet.h>
#include <sys/socket.h>
#include <poll.h>
#include <unistd.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>

#ifdef QOPENHD_RX_PROBE
#include "../../../tests/rx_socket.hpp"
#endif

namespace nxp {
#ifdef QOPENHD_RX_PROBE
// Defined only by the diagnostic client. No per-packet clock read in the UI.
void traceRtp(const uint8_t* data, size_t size, const RxSocket& sample);
void tracePicture(uint64_t receivedUs);
#endif
uint64_t monotonicUs() {
    return std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}
UdpVideo::UdpVideo(bool hevc, const std::string& bindAddress, int port, Output output)
    : hevc_(hevc), output_(std::move(output)) {
    // Resolve the vendor dependency tree before accepting packets, so loader
    // startup cannot turn the first keyframe into an input-queue overrun.
#if !defined(QOPENHD_ENABLE_ROCKCHIP_VIDEO) && !defined(QOPENHD_ENABLE_RPI_VIDEO)
    (void)vpu();
#endif
    socket_ = ::socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (socket_ < 0) throw std::runtime_error("Native UDP socket failed");
    sockaddr_in addr{}; addr.sin_family = AF_INET; addr.sin_port = htons(port);
#ifdef QOPENHD_RX_PROBE
    if (!RxSocket::enable(socket_)) {
        ::close(socket_);
        throw std::runtime_error("UDP probe requires SO_TIMESTAMPNS and SO_RXQ_OVFL");
    }
#endif
    int size = 256 * 1024;
    setsockopt(socket_, SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
    if (port < 1 || port > 65535 || inet_pton(AF_INET, bindAddress.c_str(), &addr.sin_addr) != 1 ||
        ::bind(socket_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0) {
        ::close(socket_); socket_ = -1;
        throw std::runtime_error("Native UDP bind failed (address or port already in use)");
    }
    try {
        decodeThread_ = std::thread([this] { decode(); });
        rxThread_ = std::thread([this, hevc] { receive(hevc); });
    } catch (...) {
        stop_ = true; ready_.notify_all();
        if (decodeThread_.joinable()) decodeThread_.join();
        ::close(socket_); throw;
    }
}
UdpVideo::~UdpVideo() {
    stop_ = true; ready_.notify_all();
    if (rxThread_.joinable()) rxThread_.join();
    if (decodeThread_.joinable()) decodeThread_.join();
    ::close(socket_);
}
void UdpVideo::receive(bool hevc) {
    std::array<std::vector<uint8_t>, 3> config;
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    constexpr bool allowAvcRefresh = true;
#else
    constexpr bool allowAvcRefresh = false;
#endif
    // Bench only. MPP can propagate the damage flag to later references.
    const auto* partial = std::getenv("QOPENHD_TEST_PARTIAL_AVC");
    const bool allowPartial = allowAvcRefresh && partial && std::strcmp(partial, "1") == 0;
    RtpAccessUnit parser(hevc, [&](std::vector<uint8_t> data, bool key) {
        bool picture = false, parametersChanged = false;
        // Keep the latest parameter sets for decoder restarts after loss/overload.
        for (size_t pos = 0; pos + 4 < data.size();) {
            size_t end = pos + 4;
            while (end + 3 < data.size() && !(data[end] == 0 && data[end+1] == 0 && data[end+2] == 0 && data[end+3] == 1)) ++end;
            if (end + 3 >= data.size()) end = data.size();
            unsigned type = hevc ? (data[pos+4] >> 1) & 63 : data[pos+4] & 31;
            picture |= hevc ? type < 32 : (type == 1 || type == 5);
            int slot = hevc ? int(type) - 32 : (type == 7 ? 0 : (type == 8 ? 1 : -1));
            if (slot >= 0 && slot < (hevc ? 3 : 2)) {
                std::vector<uint8_t> updated(data.begin()+pos, data.begin()+end);
                parametersChanged |= !config[slot].empty() && config[slot] != updated;
                config[slot] = std::move(updated);
            }
            pos = end;
        }
        if (parametersChanged) {
            std::lock_guard<std::mutex> lock(mutex_);
            dropped += queue_.size(); queue_.clear(); discontinuity_ = true;
        }
        if (!picture) return;
        ++received;
        if (allowPartial) partialPictures.store(parser.partialPictures, std::memory_order_relaxed);
        const bool refresh = parser.recoveryFrames().has_value() &&
                             !config[0].empty() && !config[1].empty();
        const bool entry = key || refresh;
        if (key) {
            std::vector<uint8_t> withConfig;
            for (const auto& part : config) withConfig.insert(withConfig.end(), part.begin(), part.end());
            withConfig.insert(withConfig.end(), data.begin(), data.end()); data = std::move(withConfig);
        }
        std::lock_guard<std::mutex> lock(mutex_);
        if (queue_.size() >= 2) {
            dropped += queue_.size(); queue_.clear(); discontinuity_ = true;
        }
        if (discontinuity_ && !entry) { ++dropped; return; }
        if (discontinuity_ && refresh && !key) {
            std::vector<uint8_t> initial;
            for (const auto& part : config) initial.insert(initial.end(), part.begin(), part.end());
            initial.insert(initial.end(), data.begin(), data.end());
            data = std::move(initial);
        }
        queue_.push_back({std::move(data), entry, discontinuity_, monotonicUs()});
#ifdef QOPENHD_RX_PROBE
        tracePicture(queue_.back().receivedUs);
#endif
        if (entry) discontinuity_ = false;
        ready_.notify_one();
    }, allowAvcRefresh, allowPartial);
    std::array<uint8_t, 65536> packet;
#ifdef QOPENHD_RX_PROBE
    RxSocket sample;
#endif
    while (!stop_) {
        pollfd pfd{socket_, POLLIN, 0};
        if (::poll(&pfd, 1, 100) <= 0) continue;
#ifdef QOPENHD_RX_PROBE
        auto size = sample.receive(socket_, packet.data(), packet.size());
#else
        auto size = ::recv(socket_, packet.data(), packet.size(), 0);
#endif
        if (size > 0) {
#ifdef QOPENHD_RX_PROBE
            traceRtp(packet.data(), size_t(size), sample);
#endif
            parser.push(packet.data(), size_t(size));
        }
    }
}
UdpVideo::DecodeTiming UdpVideo::takeDecodeTiming() {
    std::lock_guard<std::mutex> lock(timingMutex_);
    const auto sample = timing_;
    timing_ = {};
    return sample;
}

void UdpVideo::decode() {
#if defined(QOPENHD_ENABLE_RPI_VIDEO)
    using NativeDecoder = PiDecoder;
#elif defined(QOPENHD_ENABLE_ROCKCHIP_VIDEO)
    using NativeDecoder = MppDecoder;
#else
    using NativeDecoder = HantroDecoder;
#endif
    std::shared_ptr<NativeDecoder> decoder;
    std::deque<std::pair<uint64_t, uint64_t>> decodeStarts;
    auto output = [this, &decodeStarts](std::shared_ptr<DecodedFrame> frame) {
        frame->decodedUs = monotonicUs();
        auto start = std::find_if(decodeStarts.begin(), decodeStarts.end(),
                                 [&](const auto& entry) { return entry.first == frame->receivedUs; });
        if (start != decodeStarts.end()) {
            frame->decodeStartUs = start->second;
            decodeStarts.erase(start);
            if (frame->receivedUs > 0 && frame->receivedUs <= frame->decodeStartUs &&
                frame->decodeStartUs <= frame->decodedUs) {
                std::lock_guard<std::mutex> lock(timingMutex_);
                ++timing_.samples;
                timing_.queueUs += frame->decodeStartUs - frame->receivedUs;
                timing_.decodeUs += frame->decodedUs - frame->decodeStartUs;
            }
        }
        ++decoded;
        if (frame->damaged) ++damaged;
        output_(std::move(frame));
    };
    while (!stop_) {
        Input input;
        {
            std::unique_lock<std::mutex> lock(mutex_);
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
            ready_.wait_for(lock, std::chrono::milliseconds(2), [&] { return stop_ || !queue_.empty(); });
#else
            ready_.wait(lock, [&] { return stop_ || !queue_.empty(); });
#endif
            if (stop_) return;
            if (!queue_.empty()) { input = std::move(queue_.front()); queue_.pop_front(); }
        }
        try {
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
            if (decoder) decoder->poll(output);
#endif
            if (input.data.empty()) continue;
            if (input.reset) {
                decoder.reset();
                decodeStarts.clear();
            }
            const auto start = monotonicUs();
            if (!decoder && input.entry) decoder = std::make_shared<NativeDecoder>(hevc_);
            if (!decoder) continue;
            if (decodeStarts.size() >= 64) decodeStarts.pop_front();
            decodeStarts.emplace_back(input.receivedUs, start);
            decoder->push(input.data, input.receivedUs, output);
        } catch (const std::exception& error) {
            ++errors; std::fprintf(stderr, "Native decode: %s\n", error.what());
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
            // Mark the failed generation before potentially blocking vendor
            // teardown. RX can then prepare a self-contained refresh picture
            // (including parameter sets) while the old decoder is closing.
            {
                std::lock_guard<std::mutex> lock(mutex_);
                dropped += queue_.size();
                queue_.clear();
                discontinuity_ = true;
            }
            decoder.reset();
            decodeStarts.clear();
            // Do not play a stale recovery burst after a long teardown.
            std::lock_guard<std::mutex> lock(mutex_);
            if (!queue_.empty() && monotonicUs() - queue_.front().receivedUs >= 100000) {
                dropped += queue_.size();
                queue_.clear();
                discontinuity_ = true;
            }
#else
            decoder.reset();
            decodeStarts.clear();
            std::lock_guard<std::mutex> lock(mutex_);
            queue_.clear(); discontinuity_ = true;
#endif
        }
    }
}
}

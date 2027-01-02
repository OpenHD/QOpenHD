#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
#include "videostreaming/rockchip/MppDecoder.hpp"
using NativeDecoder = nxp::MppDecoder;
#else
#include "videostreaming/nxp/HantroDecoder.hpp"
using NativeDecoder = nxp::HantroDecoder;
#endif
#include "videostreaming/nxp/UdpVideo.hpp"
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <thread>
#include <chrono>
#include <stdexcept>

#ifdef QOPENHD_RX_PROBE
#include "rx_timeline.hpp"
#include "rx_socket.hpp"
namespace nxp {
// Single receiver, one RX thread. Read only once both workers have joined.
// Capture counters between consecutive accepted pictures, never payloads.
static RxTimeline rx;

void traceRtp(const uint8_t* data, size_t size, const RxSocket& sample) {
    const auto now = monotonicUs();
    rx.socket(now, sample.arrival, sample.read, sample.drops);
    rx.packet(data, size, now);
}

void tracePicture(uint64_t receivedUs) {
    rx.picture(receivedUs);
}

static void reportRx() {
    for (size_t i = 0; i < rx.stalls.size() && i < rx.stallCount; ++i) {
        const auto& s = rx.stalls[i];
        std::printf("RX mono=%.6f picture_ms=%.3f read_ms=%.3f packets=%u markers=%u holes=%u missing=%u "
                    "arrival_ms=%.3f wait_ms=%.3f drops=%u invalid=%u\n",
                    s.end / 1e6, s.interval / 1e3, s.maxReadGap / 1e3,
                    s.packets, s.markers, s.sequenceGaps, s.missing,
                    s.maxArrivalGap / 1e3, s.maxWait / 1e3, s.drops, s.invalid);
    }
    std::printf("RX pictures=%u gaps80=%u socket_drops=%u invalid=%u\n",
                rx.pictures, rx.stallCount, rx.socketDrops, rx.invalidStamps);
}
}
#endif

int main(int argc, char** argv) {
    if (argc < 3) { std::fprintf(stderr, "Usage: nxp-decode-probe h264|h265 file [loops]\n       nxp-decode-probe h264|h265 --udp [seconds]\n"); return 2; }
    bool hevc = std::string(argv[1]) == "h265";
    try {
        if (std::string(argv[2]) == "--udp") {
            // Only the decoder thread writes these samples. Report after the
            // receiver joins, so a slow terminal cannot delay packet handling.
            struct Gap { uint64_t end, gap, age; };
            std::array<Gap, 128> gaps{};
            uint64_t previous = 0, maximum = 0, count = 0, frames = 0;
            uint64_t dropped, errors, damaged, partial;
            {
                nxp::UdpVideo receiver(hevc, "0.0.0.0", 5600, [&](const auto& frame) {
                    const auto now = frame->decodedUs;
                    const auto gap = previous ? now - previous : 0;
                    maximum = std::max(maximum, gap);
                    if (gap >= 100000) {
                        auto age = frame->receivedUs && frame->receivedUs <= now
                            ? now - frame->receivedUs : 0;
                        if (count < gaps.size()) gaps[count] = {now, gap, age};
                        ++count;
                    }
                    previous = now;
                    ++frames;
                });
                std::this_thread::sleep_for(std::chrono::seconds(argc > 3 ? std::atoi(argv[3]) : 10));
                dropped = receiver.dropped.load();
                errors = receiver.errors.load();
                damaged = receiver.damaged.load();
                partial = receiver.partialPictures.load();
            }
#ifdef QOPENHD_RX_PROBE
            nxp::reportRx();
#endif
            for (size_t i = 0; i < gaps.size() && i < count; ++i) {
                const auto& g = gaps[i];
                std::printf("GAP mono=%.6f gap_ms=%.3f frame_age_ms=%.3f\n",
                            g.end / 1e6, g.gap / 1e3, g.age / 1e3);
            }
            std::printf("UDP decoded=%llu dropped=%llu errors=%llu damaged=%llu gaps=%llu max_gap_ms=%.3f partial=%llu\n",
                        (unsigned long long)frames, (unsigned long long)dropped,
                        (unsigned long long)errors, (unsigned long long)damaged,
                        (unsigned long long)count, maximum / 1e3, (unsigned long long)partial);
            return frames > 0 && errors == 0 ? 0 : 1;
        }
        std::ifstream file(argv[2], std::ios::binary);
        if (!file) throw std::runtime_error("cannot open stream");
        std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), {});
        std::vector<std::vector<uint8_t>> units;
        // Probe accepts AUD-separated streams, or one-slice-per-picture IPPP
        // streams produced by the OpenHD/ORQA test encoder.
        std::vector<uint8_t> au; bool picture = false;
        auto prefix = [&](size_t i) -> size_t {
            if (i+3 <= bytes.size() && bytes[i]==0 && bytes[i+1]==0 && bytes[i+2]==1) return 3;
            if (i+4 <= bytes.size() && bytes[i]==0 && bytes[i+1]==0 && bytes[i+2]==0 && bytes[i+3]==1) return 4;
            return 0;
        };
        for (size_t pos=0; pos<bytes.size();) {
            size_t start=prefix(pos);
            if (!start) { ++pos; continue; }
            size_t end=pos+start;
            while (end<bytes.size() && !prefix(end)) ++end;
            unsigned type=hevc ? ((bytes[pos+start]>>1)&63) : bytes[pos+start]&31;
            bool vcl=hevc ? type<32 : type==1 || type==5;
            bool aud=hevc ? type==35 : type==9;
            bool first=vcl && (hevc ? (pos+start+2<end && (bytes[pos+start+2]&128)) :
                                      (pos+start+1<end && (bytes[pos+start+1]&128)));
            bool config=hevc ? type>=32 && type<=34 : type==7 || type==8;
            if (!au.empty() && (aud || (picture && (first || config)))) {
                units.push_back(std::move(au)); au.clear(); picture=false;
            }
            au.insert(au.end(), {0,0,0,1});
            au.insert(au.end(), bytes.begin()+pos+start, bytes.begin()+end); picture |= vcl; pos=end;
        }
        if (!au.empty()) units.push_back(std::move(au));
        unsigned loops=argc>3 ? std::max(1, std::atoi(argv[3])) : 1;
        uint64_t frames=0, totalUs=0, maxUs=0;
        // Keep display-like leases across decoder generation teardown.
        std::vector<std::shared_ptr<nxp::DecodedFrame>> retained;
        uint64_t start=nxp::monotonicUs();
        for (unsigned loop=0; loop<loops; ++loop) {
            auto decoder=std::make_shared<NativeDecoder>(hevc);
            auto output = [&](auto frame) {
                auto elapsed=nxp::monotonicUs()-frame->receivedUs;
                totalUs+=elapsed; maxUs=std::max(maxUs, elapsed); ++frames;
                if (frames==1) {
                    auto& m=*frame;
                    std::printf("First frame: %zux%zu DMA-BUF fd=%d strides=%zu/%zu offsets=%zu/%zu\n",
                        m.width, m.height, frame->dmaFd(),
                        m.yStride,m.uvStride,m.yOffset,m.uvOffset);
                }
                retained.push_back(frame);
                if (retained.size() > 2) retained.erase(retained.begin());
            };
            for (auto& unit: units) {
                auto pushed=nxp::monotonicUs();
                decoder->push(unit, pushed, output);
            }
            decoder->drain(output);
        }
        auto elapsed=nxp::monotonicUs()-start;
        std::printf("decoded=%llu throughput_fps=%.2f mean_submit_to_decode_us=%.1f max_us=%llu\n",
            (unsigned long long)frames, frames*1000000.0/elapsed, frames ? double(totalUs)/frames : 0,
            (unsigned long long)maxUs);
        return frames ? 0 : 1;
    } catch (const std::exception& error) { std::fprintf(stderr,"probe: %s\n", error.what()); return 1; }
}

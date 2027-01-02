#pragma once
#include <array>
#include <cstddef>
#include <cstdint>

namespace nxp {
struct RxTimeline {
    struct Sample {
        uint64_t end = 0, interval = 0, maxReadGap = 0;
        uint64_t maxArrivalGap = 0, maxWait = 0;
        unsigned drops = 0, invalid = 0;
        unsigned packets = 0, markers = 0, sequenceGaps = 0, missing = 0;
    };
    std::array<Sample, 128> stalls{};
    unsigned stallCount = 0, pictures = 0;

    uint32_t socketDrops = 0, invalidStamps = 0;

    // Compare successive wall-clock reads with monotonic time to exclude
    // clock steps. Never subtract a kernel timestamp from steady_clock.
    void socket(uint64_t now, uint64_t arrival, uint64_t read, uint32_t dropped) {
        current.drops += dropped - socketDrops;
        socketDrops = dropped;
        const auto wall = read - lastWall;
        const auto mono = now - lastMono;
        const bool step = lastWall && (wall > mono ? wall - mono : mono - wall) > 5000;
        lastWall = read;
        lastMono = now;
        if (!arrival || arrival > read || step || arrival < lastArrival) {
            ++current.invalid;
            ++invalidStamps;
            lastArrival = 0;
            return;
        }
        if (lastArrival && arrival - lastArrival > current.maxArrivalGap)
            current.maxArrivalGap = arrival - lastArrival;
        lastArrival = arrival;
        if (read - arrival > current.maxWait) current.maxWait = read - arrival;
    }

    // Count forward sequence jumps, not final loss. Late arrivals never
    // move the high-water mark backwards. Forget it on sender restart.
    void packet(const uint8_t* data, size_t size, uint64_t now) {
        if (size < 12 || data[0] >> 6 != 2) return;
        const auto seq = uint16_t(data[2] << 8 | data[3]);
        const uint32_t source = uint32_t(data[8]) << 24 | uint32_t(data[9]) << 16 |
                                uint32_t(data[10]) << 8 | data[11];
        const auto elapsed = now - lastRead;
        if (active && elapsed > current.maxReadGap) current.maxReadGap = elapsed;
        if (!active || source != ssrc || elapsed > 500000) {
            expected = seq;
            ssrc = source;
            active = true;
        }
        const auto delta = uint16_t(seq - expected);
        if (delta < 32768) {
            if (delta) {
                ++current.sequenceGaps;
                current.missing += delta;
            }
            expected = uint16_t(seq + 1);
        }
        lastRead = now;
        ++current.packets;
        if (data[1] & 128) ++current.markers;
    }

    void picture(uint64_t receivedUs) {
        if (pictures && receivedUs - lastPicture >= 80000) {
            current.end = receivedUs;
            current.interval = receivedUs - lastPicture;
            if (stallCount < stalls.size()) stalls[stallCount] = current;
            ++stallCount;
        }
        current = {};
        lastPicture = receivedUs;
        ++pictures;
    }
private:
    Sample current;
    bool active = false;
    uint64_t lastWall = 0, lastMono = 0, lastArrival = 0;
    uint64_t lastRead = 0, lastPicture = 0;
    uint32_t ssrc = 0;
    uint16_t expected = 0;
};
}

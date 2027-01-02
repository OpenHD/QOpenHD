// Exercise the real RTP and queue threads without vendor hardware. Hold the
// failed decoder in teardown while an AVC refresh point arrives over UDP.
#include "videostreaming/nxp/UdpVideo.hpp"
#include <arpa/inet.h>
#include <cassert>
#include <chrono>
#include <stdexcept>
#include <sys/socket.h>
#include <unistd.h>

namespace {
std::atomic<bool> tearingDown{false}, releaseDecoder{false};
unsigned submissions = 0;
template<class Predicate> void until(Predicate ready) {
    auto limit = std::chrono::steady_clock::now() + std::chrono::seconds(3);
    while (!ready()) {
        assert(std::chrono::steady_clock::now() < limit);
        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
}
}

namespace nxp {
MppDecoder::MppDecoder(bool hevc, bool reorder) : hevc_(hevc), reorder_(reorder) {}
MppDecoder::~MppDecoder() {
    tearingDown = true;
    until([] { return releaseDecoder.load(); });
}
void MppDecoder::poll(const Output&) {}
void MppDecoder::push(std::vector<uint8_t>& bytes, uint64_t stamp, const Output& output) {
    if (++submissions == 1) throw std::runtime_error("injected decoder failure");
    // The restarted decoder must receive SPS and PPS before recovery SEI.
    const std::vector<uint8_t> expected{0,0,0,1,7,1,0,0,0,1,8,2,
                                       0,0,0,1,6,6,2,0x13,0x10,0,0,0,1,0x41,0x80};
    assert(bytes == expected);
    auto frame = std::make_shared<DecodedFrame>();
    frame->receivedUs = stamp;
    output(frame);
}
}

int main(int argc, char**) {
    const bool stale = argc > 1;
    sockaddr_in local{};
    local.sin_family = AF_INET;
    local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    auto* addr = reinterpret_cast<sockaddr*>(&local);
    socklen_t len = sizeof local;
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    assert(fd >= 0 && !bind(fd, addr, len) && !getsockname(fd, addr, &len));
    close(fd);
    nxp::UdpVideo rx(false, "127.0.0.1", ntohs(local.sin_port), [](auto) {});
    fd = socket(AF_INET, SOCK_DGRAM, 0);
    uint8_t seq = 0;
    auto send = [&](uint8_t ts, bool marker, std::vector<uint8_t> nal) {
        std::vector<uint8_t> p{0x80, uint8_t(marker ? 0xe0 : 0x60), 0, ++seq,
                               0, 0, 0, ts, 0, 0, 0, 1};
        p.insert(p.end(), nal.begin(), nal.end());
        assert(sendto(fd, p.data(), p.size(), 0, addr, len) == ssize_t(p.size()));
    };
    send(1, false, {7,1});
    send(1, false, {8,2});
    send(1, true, {0x65,0x80});
    until([] { return tearingDown.load(); });
    send(2, true, {0x41,0x80});
    send(3, false, {6,6,2,0x13,0x10});
    send(3, true, {0x41,0x80});
    if (stale) {
        // The next picture confirms the refresh reached the queue.
        send(4, true, {0x41,0x80});
        until([&] { return rx.received == 4; });
        std::this_thread::sleep_for(std::chrono::milliseconds(125));
    } else {
        until([&] { return rx.received == 3; });
    }
    releaseDecoder = true;
    if (stale) {
        until([&] { return rx.dropped == 3; });
        assert(!rx.decoded);
        send(5, false, {6,6,2,0x13,0x10});
        send(5, true, {0x41,0x80});
    }
    until([&] { return rx.decoded == 1; });
    assert(rx.errors == 1 && rx.dropped == (stale ? 3u : 1u));
    close(fd);
}

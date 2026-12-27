#include "../app/videostreaming/android/nativeavc.h"
#include <cassert>
#include <cstdio>
#include <random>
using namespace phoneavc;

static Bytes packet(uint16_t seq, uint8_t ts, bool end, Bytes bytes) {
    Bytes out = {
        128, uint8_t(96 + (end ? 128 : 0)), uint8_t(seq >> 8), uint8_t(seq), 0, 0, 0, ts, 0, 0, 0, 1};
    out.insert(out.end(), bytes.begin(), bytes.end());
    return out;
}
static const Bytes key = {24, 0, 4, 0x67, 66, 0, 31, 0, 2, 0x68, 1, 0, 2, 0x65, 7};
int main() {
    Assembler a;
    std::vector<Picture> got;
    auto feed = [&](Bytes p) { a.push(p.data(), p.size(), [&](Picture &pic) { got.push_back(pic); }); };
    feed(packet(65534, 1, true, key));
    assert(got.size() == 1 && got.back().idr && got.back().sps.size() == 8);
    feed(packet(65535, 2, false, {0x7c, 0x81, 1}));
    feed(packet(0, 2, false, {0x7c, 0x41, 2}));
    feed(packet(1, 2, true, {0x61, 3}));
    assert(got.size() == 2 && got.back().data == Bytes({0, 0, 0, 1, 0x61, 1, 2, 0, 0, 0, 1, 0x61, 3}));
    feed(packet(1, 2, true, {0x61, 3}));
    feed(packet(2, 3, false, {0x7c, 0x81, 9}));
    feed(packet(4, 3, true, {0x7c, 0x41, 2}));
    feed(packet(5, 4, true, {0x61, 4}));
    assert(a.gaps == 1 && a.waiting == 1 && got.size() == 2);
    feed(packet(6, 5, true, {0x65, 9}));
    assert(got.size() == 3);
    feed(packet(7, 6, true, {24, 0, 99, 4}));
    feed(packet(8, 7, true, {0x61, 8}));
    assert(got.size() == 3 && a.rejected == 2);
    Bytes padded = packet(9, 8, true, key);
    padded[0] |= 48;
    padded.insert(padded.begin() + 12, {1, 2, 0, 1, 7, 8, 9, 10});
    padded.insert(padded.end(), {0, 2});
    feed(padded);
    assert(got.size() == 4);
    Mailbox box;
    auto put = [&](int i) {
        Picture copy = got[i];
        box.put(copy);
    };
    put(1);
    assert(box.depth == 0);
    put(0);
    put(1);
    assert(box.depth == 2);
    put(1);
    put(1);
    assert(box.depth == 0);
    put(2);
    Picture frame;
    assert(box.take(frame) && frame.idr);
    box.close();
    assert(!box.take(frame));
    std::mt19937 rng(777);
    for (int i = 0; i < 50000; ++i) {
        Bytes junk(rng() % 160);
        for (auto &c : junk)
            c = uint8_t(rng());
        auto p = packet(uint16_t(i + 10), uint8_t(i), true, junk);
        p[0] |= rng() % 64;
        feed(p);
    }
    // Real UDP, with a forced decoder failure and subsequent IDR recovery.
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    assert(sock >= 0);
    sockaddr_in dst{};
    dst.sin_family = AF_INET;
    dst.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    for (int round = 0; round < 4; ++round) {
        Receiver rx;
        int port = 39170;
        auto submit = [](const Picture &pic) { return pic.idr && pic.data.back() != 7; };
        while (port < 39270 && !rx.start(port, submit))
            ++port;
        assert(port < 39270);
        dst.sin_port = htons(port);
        auto sendPacket = [&](const Bytes &p) {
            assert(sendto(sock, p.data(), p.size(), 0, reinterpret_cast<sockaddr *>(&dst), sizeof dst) ==
                   ssize_t(p.size()));
        };
        auto wait = [](std::atomic<unsigned> &counter) {
            for (int i = 0; !counter && i < 300; ++i)
                std::this_thread::sleep_for(std::chrono::milliseconds(2));
            assert(counter == 1);
        };
        sendPacket(packet(1, 1, true, key));
        wait(rx.stalls);
        sendPacket(packet(2, 2, true, {0x61, 4}));
        sendPacket(packet(3, 3, true, {0x65, 8}));
        wait(rx.accepted);
    }
    close(sock);
    puts("PASS: packet assembly, loss, IDR recovery, bounded queue, malformed packets, UDP restart");
}

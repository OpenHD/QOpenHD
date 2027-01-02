#include "rx_timeline.hpp"
#include <cassert>

int main() {
    nxp::RxTimeline rx;
    uint8_t rtp[12]{0x80, 0x80};
    auto send = [&](uint16_t seq, uint64_t us) {
        rtp[2] = uint8_t(seq >> 8);
        rtp[3] = uint8_t(seq);
        rx.packet(rtp, sizeof rtp, us);
    };
    send(65535, 0);
    rx.picture(0);
    send(0, 100);
    send(3, 50000);
    send(1, 51000);
    send(3, 52000);
    send(4, 80000);
    rx.picture(80000);
    const auto& s = rx.stalls[0];
    assert(rx.stallCount == 1 && s.interval == 80000 && s.maxReadGap == 49900);
    assert(s.sequenceGaps == 1 && s.missing == 2 && s.packets == 5 && s.markers == 5);
    rtp[11] = 1;
    send(77, 82000);
    rx.packet(rtp, 11, 90000);
    send(120, 600000);
    rx.picture(600001);
    assert(rx.stalls[1].missing == 0 && rx.stalls[1].packets == 2);
    for (unsigned i = 1; i <= 130; ++i) rx.picture(600001 + i * 80000);
    assert(rx.stallCount == 132 && rx.stalls.back().interval == 80000);
}

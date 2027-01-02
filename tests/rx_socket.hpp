#pragma once
#include <sys/socket.h>
#include <time.h>
#include <cstdint>
#include <cstring>

namespace nxp {
// Linux probe only. SO_TIMESTAMPNS uses CLOCK_REALTIME, not steady_clock.
struct RxSocket {
    static bool enable(int fd) {
        const int yes = 1;
        return setsockopt(fd, SOL_SOCKET, SO_TIMESTAMPNS, &yes, sizeof yes) == 0 &&
               setsockopt(fd, SOL_SOCKET, SO_RXQ_OVFL, &yes, sizeof yes) == 0;
    }
    static uint64_t micros(timespec t) {
        return uint64_t(t.tv_sec) * 1000000 + t.tv_nsec / 1000;
    }
    uint64_t arrival = 0, read = 0;
    uint32_t drops = 0;
    ssize_t receive(int fd, uint8_t* data, size_t capacity) {
        alignas(cmsghdr) unsigned char control[CMSG_SPACE(sizeof(timespec)) +
                                                CMSG_SPACE(sizeof(uint32_t))];
        iovec buf{data, capacity};
        msghdr msg{};
        msg.msg_iov = &buf;
        msg.msg_iovlen = 1;
        msg.msg_control = control;
        msg.msg_controllen = sizeof control;
        const auto n = recvmsg(fd, &msg, 0);
        timespec now{};
        arrival = 0;
        if (n <= 0 || (msg.msg_flags & MSG_CTRUNC) || clock_gettime(CLOCK_REALTIME, &now))
            return n;
        read = micros(now);
        for (auto* c = CMSG_FIRSTHDR(&msg); c; c = CMSG_NXTHDR(&msg, c)) {
            if (c->cmsg_level != SOL_SOCKET) continue;
            if (c->cmsg_type == SO_TIMESTAMPNS && c->cmsg_len >= CMSG_LEN(sizeof(timespec))) {
                timespec stamp{};
                std::memcpy(&stamp, CMSG_DATA(c), sizeof stamp);
                arrival = micros(stamp);
            }
            if (c->cmsg_type == SO_RXQ_OVFL && c->cmsg_len >= CMSG_LEN(sizeof drops))
                std::memcpy(&drops, CMSG_DATA(c), sizeof drops);
        }
        return n;
    }
};
}

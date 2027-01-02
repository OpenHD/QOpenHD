#include "rx_socket.hpp"
#include <arpa/inet.h>
#include <cassert>
#include <unistd.h>

int main() {
    const int fd = socket(AF_INET, SOCK_DGRAM, 0);
    assert(fd >= 0 && nxp::RxSocket::enable(fd));
    timeval timeout{1, 0};
    assert(!setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout));
    sockaddr_in local{};
    local.sin_family = AF_INET;
    local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    auto* addr = reinterpret_cast<sockaddr*>(&local);
    socklen_t len = sizeof local;
    assert(!bind(fd, addr, len) && !getsockname(fd, addr, &len));
    assert(sendto(fd, "a", 1, 0, addr, len) == 1);
    nxp::RxSocket sample;
    uint8_t byte{};
    assert(sample.receive(fd, &byte, 1) == 1 && byte == 'a');
    assert(sample.arrival > 0 && sample.read >= sample.arrival && !sample.drops);
    close(fd);
}

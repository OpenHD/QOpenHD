// Feed a locally running QOpenHD through its normal OpenHD MAVLink UDP input.
#include <openhd/mavlink.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cstring>
#include <cstdlib>

int main() {
    const int fd = socket(AF_INET, SOCK_DGRAM, 0);
    sockaddr_in dest{};
    dest.sin_family = AF_INET;
    dest.sin_port = htons(14550);
    dest.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    auto send = [&](int sys, const mavlink_data96_t& data, int comp = 191) {
        mavlink_message_t msg{};
        mavlink_msg_data96_encode(sys, comp, &msg, &data);
        uint8_t bytes[MAVLINK_MAX_PACKET_LEN];
        const int n = mavlink_msg_to_send_buffer(bytes, &msg);
        if (sendto(fd, bytes, n, 0, reinterpret_cast<sockaddr*>(&dest), sizeof(dest)) != n)
            std::exit(1);
    };
    mavlink_data96_t rx{}, tx{};
    rx.type = tx.type = 0x57;
    rx.len = 56;
    tx.len = 12;
    std::memcpy(rx.data, "WVR1", 4);
    std::memcpy(tx.data, "WVT1", 4);
    rx.data[4] = 100;
    rx.data[8] = 1;
    rx.data[12] = 39;
    rx.data[29] = 51;
    rx.data[45] = 65;
    rx.data[48] = tx.data[4] = 12;
    tx.data[5] = 2;
    tx.data[6] = 1;
    mavlink_data96_t usage{};
    usage.type = 0x4f;
    usage.len = 26;
    std::memcpy(usage.data, "OHLU", 4);
    usage.data[4] = usage.data[5] = 1;
    usage.data[6] = 2;
    usage.data[16] = 1;
    usage.data[21] = 2;
    auto rate = [&](int pos, uint32_t bps) {
        for (int i=0; i<4; ++i) usage.data[pos+i] = bps >> (8*i);
    };
    rate(8, 30000000);
    rate(17, 20000000);
    rate(22, 10000000);
    for (int i = 0; i < 30; ++i) {
        rx.data[16] = rx.data[32] = i+1;
        send(100, rx);
        send(101, tx);
        send(101, usage);
        if (i % 5 == 0) {
            mavlink_data96_t radio{};
            radio.type = 0x57;
            radio.len = 44;
            std::memcpy(radio.data, "WVD1", 4);
            radio.data[4] = 149;
            radio.data[8] = 63;
            radio.data[32] = 7;
            send(100, radio);
            radio.data[32] = 0;
            radio.len = 56;
            radio.data[3] = '2';
            radio.data[52] = 9;
            radio.data[16] = 3;
            send(101, radio);
            radio.data[16] = 99;
            send(101, radio, 100);
        }
        auto wrong = rx;
        wrong.data[45] = 100;
        send(100, wrong, 100);
        send(101, wrong);
        usleep(200000);
    }
    close(fd);
}

#ifndef TCPCONNECTION2_H
#define TCPCONNECTION2_H

#include "receivediagnostics.h"

#include <QByteArray>

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

class QTcpSocket;

// TCP MAVLink client. Reconnects when the peer disconnects or stops sending.
class TCPConnection {
public:
    using MAV_MSG_CB = std::function<void(mavlink_message_t)>;

    TCPConnection(MAV_MSG_CB cb, std::string remote_ip, int remote_port, int mavlink_channel);
    ~TCPConnection();

    // Call while stopped.
    void set_remote(std::string remote_ip, int remote_port);
    bool is_looping();
    void start_looping();
    void stop_looping();
    void stop_looping_if();
    void send_message(const mavlink_message_t& msg);
    bool threadsafe_is_alive();

    std::string m_remote_ip;
    int m_remote_port;

private:
    void loop_connect_receive();
    void receive_until_stopped(QTcpSocket& socket);

    MAV_MSG_CB m_cb;
    std::unique_ptr<std::thread> m_receive_thread;
    std::atomic_bool m_keep_receiving{false};
    std::atomic_bool m_connected{false};
    std::atomic<int64_t> m_last_data_ms{0};
    std::mutex m_send_mutex;
    QByteArray m_pending;
    std::mutex m_retry_mutex;
    std::condition_variable m_retry;
    mavlink_status_t m_recv_status{};
    ReceiveDiagnostics m_diagnostics;
};

#endif

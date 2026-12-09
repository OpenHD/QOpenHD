#include "tcp_connection.h"

#include <QDebug>
#ifdef Q_OS_WIN
#include <QNetworkInterface>
#endif
#include <QNetworkProxy>
#include <QTcpSocket>

#include <cassert>
#include <chrono>
#include <utility>

namespace {
constexpr int kConnectTimeoutMs = 3000;
constexpr int kReceiveTimeoutMs = 3000;
constexpr int kPollIntervalMs = 20;
constexpr int kMaxPendingBytes = 64 * 1024;

int64_t monotonicMilliseconds()
{
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

#ifdef Q_OS_WIN
QHostAddress directlyConnectedSource(const QString& host)
{
    const QHostAddress target(host);
    if (target.protocol() != QAbstractSocket::IPv4Protocol || target.isLoopback())
        return {};

    QHostAddress source;
    int bestPrefix = 0;
    for (const auto& interface : QNetworkInterface::allInterfaces()) {
        const auto flags = interface.flags();
        if (!flags.testFlag(QNetworkInterface::IsUp) ||
            !flags.testFlag(QNetworkInterface::IsRunning) ||
            flags.testFlag(QNetworkInterface::IsLoopBack))
            continue;
        for (const auto& entry : interface.addressEntries()) {
            const auto prefix = entry.prefixLength();
            if (entry.ip().protocol() != target.protocol() || prefix <= 0 ||
                prefix < bestPrefix || !target.isInSubnet(entry.ip(), prefix))
                continue;
            if (prefix == bestPrefix && entry.ip() != source) {
                // Let Windows select the route when interfaces share the subnet.
                source.clear();
                continue;
            }
            bestPrefix = prefix;
            source = entry.ip();
        }
    }
    return source;
}
#endif
}

TCPConnection::TCPConnection(MAV_MSG_CB cb, std::string remote_ip, int remote_port, int)
    : m_remote_ip(std::move(remote_ip)), m_remote_port(remote_port), m_cb(std::move(cb))
{
}

TCPConnection::~TCPConnection()
{
    stop_looping_if();
}

void TCPConnection::set_remote(std::string remote_ip, int remote_port)
{
    assert(!is_looping());
    m_remote_ip = std::move(remote_ip);
    m_remote_port = remote_port;
}

bool TCPConnection::is_looping()
{
    return m_receive_thread != nullptr;
}

void TCPConnection::start_looping()
{
    assert(!is_looping());
    m_keep_receiving = true;
    m_receive_thread = std::make_unique<std::thread>(&TCPConnection::loop_connect_receive, this);
}

void TCPConnection::stop_looping_if()
{
    if (is_looping())
        stop_looping();
}

void TCPConnection::stop_looping()
{
    assert(is_looping());
    {
        std::lock_guard lock(m_retry_mutex);
        m_keep_receiving = false;
    }
    m_retry.notify_all();
    m_receive_thread->join();
    m_receive_thread.reset();
}

void TCPConnection::send_message(const mavlink_message_t& msg)
{
    uint8_t bytes[MAVLINK_MAX_PACKET_LEN];
    const auto size = mavlink_msg_to_send_buffer(bytes, &msg);
    std::lock_guard lock(m_send_mutex);
    if (!m_keep_receiving || !m_connected)
        return;
    if (m_pending.size() + size > kMaxPendingBytes) {
        qWarning() << "TCP send buffer is full, dropping a MAVLink message";
        return;
    }
    m_pending.append(reinterpret_cast<const char*>(bytes), size);
}

bool TCPConnection::threadsafe_is_alive()
{
    return m_connected && monotonicMilliseconds() - m_last_data_ms <= kReceiveTimeoutMs;
}

void TCPConnection::receive_until_stopped(QTcpSocket& socket)
{
    char bytes[4096];
    while (m_keep_receiving && socket.state() == QAbstractSocket::ConnectedState &&
           threadsafe_is_alive()) {
        {
            std::lock_guard lock(m_send_mutex);
            const auto capacity = kMaxPendingBytes - socket.bytesToWrite();
            if (!m_pending.isEmpty() && capacity > 0) {
                const auto written = socket.write(m_pending.constData(),
                                                  qMin<qint64>(m_pending.size(), capacity));
                if (written < 0)
                    return;
                m_pending.remove(0, written);
            }
        }

        // The socket lives on this thread. Waiting here drives both reads and
        // pending writes without touching the descriptor from the caller.
        if (socket.bytesAvailable() == 0)
            socket.waitForReadyRead(kPollIntervalMs);
        while (m_keep_receiving && socket.bytesAvailable() > 0) {
            const auto received = socket.read(bytes, sizeof(bytes));
            if (received <= 0)
                break;
            m_last_data_ms = monotonicMilliseconds();
            for (qint64 i = 0; i < received; ++i) {
                mavlink_message_t message;
                if (m_diagnostics.parse(static_cast<uint8_t>(bytes[i]), &message, &m_recv_status))
                    m_cb(message);
            }
            m_diagnostics.log(QString::fromStdString(m_remote_ip));
        }
    }
}

void TCPConnection::loop_connect_receive()
{
    const auto host = QString::fromStdString(m_remote_ip);
    QTcpSocket socket;
    socket.setProxy(QNetworkProxy::NoProxy);
    socket.setReadBufferSize(kMaxPendingBytes);
    while (m_keep_receiving) {
        qDebug() << "Connecting TCP to" << host << m_remote_port;
#ifdef Q_OS_WIN
        // A Windows PC can have a wired default route and the Air unit on a
        // separate local network. Bind only when the matching local subnet is
        // unambiguous. Hostnames and routed destinations use the system route.
        const auto source = directlyConnectedSource(host);
        if (!source.isNull() && !socket.bind(source))
            socket.abort();
#endif
        socket.connectToHost(host, static_cast<quint16>(m_remote_port));
        if (socket.waitForConnected(kConnectTimeoutMs) && m_keep_receiving) {
            socket.setSocketOption(QAbstractSocket::LowDelayOption, 1);
            m_recv_status = {};
            m_diagnostics = {};
            m_last_data_ms = monotonicMilliseconds();
            m_connected = true;
            qDebug() << "TCP connected to" << host << m_remote_port;
            receive_until_stopped(socket);
            {
                std::lock_guard lock(m_send_mutex);
                m_connected = false;
                m_pending.clear();
            }
            socket.abort();
            continue;
        }

        if (m_keep_receiving)
            qDebug() << "TCP connection to" << host << m_remote_port << socket.errorString();
        socket.abort();
        std::unique_lock lock(m_retry_mutex);
        m_retry.wait_for(lock, std::chrono::milliseconds(kConnectTimeoutMs),
                         [this] { return !m_keep_receiving; });
    }
}

#include "lan_platform_discovery.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkDatagram>
#include <QNetworkInterface>
#include <utility>

namespace {
// Keep in sync with OpenHD's LanPlatformAnnouncer.
constexpr quint16 discoveryPort = 42042;
constexpr qint64 expiryMs = 12000;
constexpr qint64 timingFreshMs = 3500;
constexpr qint64 retainTimingMs = 60000;
constexpr int maxDatagramBytes = 256;
const QByteArray latencyPrefix("QOHDLAT1 ");

// Wire layout shared with VideoLatencyMetrics.qml: camera, flags, stages 1–9.
// Stage values are milliseconds. -1 denotes a measurement that is unavailable.
bool validSample(const QJsonArray& sample)
{
    if (sample.size() != 11 ||
        (sample[0].toDouble() != 1 && sample[0].toDouble() != 2)) {
        return false;
    }
    const double flags = sample[1].toDouble(-1);
    if (flags < 0 || flags > 7 || flags != static_cast<int>(flags)) return false;
    for (int i = 2; i < sample.size(); ++i) {
        const double value = sample[i].toDouble(-2);
        if (value != -1 && (value < 0 || value > 60000)) return false;
    }
    return true;
}
}

LanPlatformDiscovery::LanPlatformDiscovery(std::function<void(const QVariantList&)> onChanged,
                                           std::function<void(const QVariantList&)> onLatencyChanged)
    : m_onChanged(std::move(onChanged)), m_onLatencyChanged(std::move(onLatencyChanged))
{
    if (!m_socket.bind(QHostAddress::AnyIPv4, discoveryPort,
                       QUdpSocket::ShareAddress | QUdpSocket::ReuseAddressHint)) {
        qWarning("Cannot listen for OpenHD LAN announcements: %s", qPrintable(m_socket.errorString()));
        return;
    }

    m_clock.start();
    QObject::connect(&m_socket, &QUdpSocket::readyRead, &m_socket,
                     [this] { receiveAnnouncements(); });
    QObject::connect(&m_expiryTimer, &QTimer::timeout, &m_expiryTimer,
                     [this] { expireAnnouncements(); });
    m_expiryTimer.start(1000);
}

void LanPlatformDiscovery::sendGroundLatency(const QVariantList& sample)
{
    if (!m_clock.isValid()) return;
    const auto values = QJsonArray::fromVariantList(sample);
    if (!validSample(values)) return;
    const auto payload = latencyPrefix + QJsonDocument(values).toJson(QJsonDocument::Compact);
    for (const auto& interface : QNetworkInterface::allInterfaces()) {
        const auto flags = interface.flags();
        if (!flags.testFlag(QNetworkInterface::IsUp) ||
            !flags.testFlag(QNetworkInterface::CanBroadcast) ||
            flags.testFlag(QNetworkInterface::IsLoopBack)) {
            continue;
        }
        for (const auto& address : interface.addressEntries()) {
            if (address.ip().protocol() != QAbstractSocket::IPv4Protocol || address.broadcast().isNull()) {
                continue;
            }
            QNetworkDatagram datagram(payload, address.broadcast(), discoveryPort);
            datagram.setSender(address.ip(), discoveryPort);
            datagram.setInterfaceIndex(interface.index());
            m_socket.writeDatagram(datagram);
        }
    }
}

void LanPlatformDiscovery::receiveAnnouncements()
{
    bool platformsChanged = false;
    bool latencyChanged = false;
    while (m_socket.hasPendingDatagrams()) {
        // Read one extra byte so truncated datagrams cannot pass validation.
        const auto datagram = m_socket.receiveDatagram(maxDatagramBytes + 1);
        const auto payload = datagram.data();
        const auto sender = datagram.senderAddress();
        if (sender.protocol() != QAbstractSocket::IPv4Protocol ||
            sender.isNull() || payload.size() > maxDatagramBytes) {
            continue;
        }
        const auto ip = sender.toString();
        if (payload.startsWith(latencyPrefix)) {
            latencyChanged |= receiveLatency(ip, payload.mid(latencyPrefix.size()));
            continue;
        }
        const auto fields = payload.split(':');
        if (fields.size() != 3 || fields[0] != "PLATFORM" ||
            (fields[1] != "AIR" && fields[1] != "GROUND") || fields[2] != ip.toLatin1()) {
            continue;
        }
        const auto role = QString::fromLatin1(fields[1]);
        const auto now = m_clock.elapsed();
        auto platform = m_platforms.find(ip);
        if (platform == m_platforms.end()) {
            m_platforms.insert(ip, {role, now, -1, {}});
            platformsChanged = true;
        } else {
            platformsChanged |= platform->role != role || now - platform->lastSeen >= expiryMs;
            if (platform->role != role) {
                *platform = {role, now, -1, {}};
            } else {
                platform->lastSeen = now;
            }
        }
    }
    if (platformsChanged) publish();
    if (platformsChanged || latencyChanged) publishLatency();
}

bool LanPlatformDiscovery::receiveLatency(const QString& ip, const QByteArray& payload)
{
    auto platform = m_platforms.find(ip);
    const auto now = m_clock.elapsed();
    if (platform == m_platforms.end() || platform->role != QStringLiteral("GROUND") ||
        now - platform->lastSeen >= expiryMs) {
        return false;
    }
    const auto sample = QJsonDocument::fromJson(payload).array();
    if (!validSample(sample)) return false;
    platform->latency = sample.toVariantList();
    platform->lastLatency = now;
    return true;
}

void LanPlatformDiscovery::expireAnnouncements()
{
    const auto now = m_clock.elapsed();
    for (auto platform = m_platforms.begin(); platform != m_platforms.end();) {
        const auto timeout = platform->lastLatency >= 0 ? retainTimingMs : expiryMs;
        if (now - platform->lastSeen >= timeout) {
            platform = m_platforms.erase(platform);
        } else {
            ++platform;
        }
    }
    publish();
    publishLatency();
}

void LanPlatformDiscovery::publish()
{
    const auto now = m_clock.elapsed();
    QVariantList platforms;
    for (auto platform = m_platforms.cbegin(); platform != m_platforms.cend(); ++platform) {
        if (now - platform->lastSeen >= expiryMs) continue;
        platforms.append(QVariantMap{{QStringLiteral("ip"), platform.key()},
                                     {QStringLiteral("role"), platform->role}});
    }
    m_onChanged(platforms);
}

void LanPlatformDiscovery::publishLatency()
{
    const auto now = m_clock.elapsed();
    const auto localAddresses = QNetworkInterface::allAddresses();
    QVariantList stations;
    for (auto platform = m_platforms.cbegin(); platform != m_platforms.cend(); ++platform) {
        if (platform->role != QStringLiteral("GROUND") ||
            localAddresses.contains(QHostAddress(platform.key()))) {
            continue;
        }
        stations.append(QVariantMap{{QStringLiteral("ip"), platform.key()},
                                    {QStringLiteral("connected"), now - platform->lastSeen < expiryMs},
                                    {QStringLiteral("fresh"), platform->lastLatency >= 0 &&
                                         now - platform->lastLatency < timingFreshMs},
                                    {QStringLiteral("sample"), platform->latency}});
    }
    m_onLatencyChanged(stations);
}

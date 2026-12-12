#pragma once

#include <QElapsedTimer>
#include <QMap>
#include <QTimer>
#include <QUdpSocket>
#include <QVariant>
#include <functional>

class LanPlatformDiscovery {
public:
    explicit LanPlatformDiscovery(std::function<void(const QVariantList&)> onChanged,
                                  std::function<void(const QVariantList&)> onLatencyChanged);
    void sendGroundLatency(const QVariantList& sample);

private:
    struct Platform {
        QString role;
        qint64 lastSeen;
        qint64 lastLatency = -1;
        QVariantList latency;
        int latencyVersion = 0;
    };

    void receiveAnnouncements();
    void expireAnnouncements();
    void publish();
    void publishLatency();
    bool receiveLatency(const QString& ip, const QByteArray& payload, int version);

    std::function<void(const QVariantList&)> m_onChanged;
    std::function<void(const QVariantList&)> m_onLatencyChanged;
    QElapsedTimer m_clock;
    QMap<QString, Platform> m_platforms;
    QUdpSocket m_socket;
    QTimer m_expiryTimer;
};

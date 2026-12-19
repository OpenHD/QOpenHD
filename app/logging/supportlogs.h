#pragma once

#include <array>

#include <QElapsedTimer>
#include <QJsonObject>
#include <QObject>
#include <QTimer>

#include "telemetry/settings/metadata_ftp.h"
#include "telemetry/tutil/mavlink_include.h"

class FleetControlLte;

class SupportLogs : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString usbAir READ usbAir NOTIFY changed)
    Q_PROPERTY(QString usbGround READ usbGround NOTIFY changed)
    Q_PROPERTY(bool collectingUsb READ collectingUsb NOTIFY changed)
    Q_PROPERTY(bool collecting READ collecting NOTIFY changed)
    Q_PROPERTY(bool uploading READ uploading NOTIFY changed)
    Q_PROPERTY(bool canUpload READ canUpload NOTIFY changed)
    Q_PROPERTY(bool canDownload READ canDownload NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString preview READ preview NOTIFY changed)
    Q_PROPERTY(QString url READ url NOTIFY changed)
    Q_PROPERTY(QString qr READ qr NOTIFY changed)
    Q_PROPERTY(QString expires READ expires NOTIFY changed)

public:
    explicit SupportLogs(FleetControlLte& fleetControl);
    static void recordAppMessage(QtMsgType type, const QString& text);
    // Keep sessions independent of component 190's settings metadata transfer.
    static constexpr int ClientComponent = MAV_COMP_ID_USER1;

    Q_INVOKABLE void collect();
    Q_INVOKABLE void collectUsb();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void upload();
    Q_INVOKABLE void copyLink() const;
    Q_INVOKABLE void download();

    bool collecting() const { return m_collecting && !m_usbMode; }
    bool collectingUsb() const { return m_collecting && m_usbMode; }
    QString usbAir() const { return m_usbAir; }
    QString usbGround() const { return m_usbGround; }
    bool uploading() const { return m_uploading; }
    bool canUpload() const;
    bool canDownload() const { return !m_collecting && !m_exportText.isEmpty(); }
    QString status() const { return m_status; }
    QString preview() const { return m_preview; }
    QString url() const { return m_url; }
    QString qr() const { return m_qr; }
    QString expires() const { return m_expires; }

signals:
    void changed();

private:
    struct Unit {
        int system;
        openhd::settings::MetadataFtpClient client;
        bool detailed = false;
    };
    void handlePacket(int system, int targetSystem, const QByteArray& payload);
    void poll();
    void finishCollection();
    void startCollection(const char* path);

    FleetControlLte& m_fleetControl;
    std::array<Unit, 2> m_units;
    QTimer m_timer;
    QElapsedTimer m_elapsed;
    bool m_collecting = false;
    bool m_uploading = false;
    bool m_directAir = false;
    bool m_usbMode = false;
    QString m_usbAir;
    QString m_usbGround;
    int m_clientSystem = 255;
    QString m_status;
    QString m_preview;
    QString m_exportText;
    QString m_requestId;
    QString m_url;
    QString m_qr;
    QString m_expires;
    QJsonObject m_document;
};

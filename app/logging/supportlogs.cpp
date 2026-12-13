#include "supportlogs.h"

#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QGuiApplication>
#include <QLocale>
#include <QMutex>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <QtEndian>
#include <deque>

#ifdef Q_OS_ANDROID
#if QT_VERSION < QT_VERSION_CHECK(6, 0, 0)
#include <QAndroidJniObject>
#include <QtAndroid>
using LogJniObject = QAndroidJniObject;
#else
#include <QCoreApplication>
#include <QJniObject>
using LogJniObject = QJniObject;
#endif
#endif

#include "fleetcontrol/fleetcontrollte.h"
#include "logging/logmessagesmodel.h"
#include "telemetry/MavlinkTelemetry.h"
#include "telemetry/tutil/openhd_defines.hpp"
#include "telemetry/tutil/qopenhdmavlinkhelper.hpp"

namespace {
constexpr char logPath[] = "/openhd/support-log.txt";
constexpr char detailedPath[] = "/openhd/support-log-v2";
constexpr char usbPath[] = "/openhd/usb-diagnostics";
constexpr quint32 usbWireLimit = 16 * 1024;
constexpr int snapshotLimit = 24 * 1024;
constexpr int detailedWireLimit = 96 * 1024;
constexpr int detailedTextLimit = 1'500'000;
constexpr int appLogLimit = 64 * 1024;
constexpr int unitTimeLimitMs = 90'000;

struct AppLog {
    QMutex mutex;
    std::deque<QByteArray> lines;
    int bytes = 0;
};

AppLog& appLog()
{
    static auto* log = new AppLog;
    return *log;
}

QByteArray readAppLog()
{
    auto& log = appLog();
    QMutexLocker lock(&log.mutex);
    QByteArray result;
    result.reserve(log.bytes);
    for (const auto& entry : log.lines) result.append(entry);
    return result;
}

QString redact(QString text)
{
    // The preview shows the same text that will be uploaded.
    static const QRegularExpression sensitiveLine(QStringLiteral(
        R"((?im)^.*\b(?:password|passwd|passphrase|authorization|cookie|(?:access|refresh)[ _-]?token|(?:api|private|encryption)[ _-]?key)\b.*$)"));
    text.replace(sensitiveLine, QStringLiteral("[credential-related line removed]"));
    text.replace(QChar::Null, QChar::ReplacementCharacter);
    for (QChar& character : text) {
        if (character.unicode() < 32 && character != QLatin1Char('\n') &&
            character != QLatin1Char('\t') && character != QLatin1Char('\r')) {
            character = QChar::ReplacementCharacter;
        }
    }
    constexpr int maxUploadBytes = detailedTextLimit;
    auto encoded = text.toUtf8();
    if (encoded.size() <= maxUploadBytes) return text;
    // Older entries are at the front. Trim at a line boundary when possible.
    int start = encoded.size() - maxUploadBytes + 4;
    const int nextLine = encoded.indexOf('\n', start);
    if (nextLine >= start && nextLine < start + 1024) start = nextLine + 1;
    return QString::fromUtf8(encoded.mid(start));
}

enum class GroundMessages { All, FromUnit, FromApp };

QString displayedMessages(const LogMessagesModel& model, GroundMessages selection = GroundMessages::All)
{
    QByteArray text;
    // Take the newest lines if the view holds more than the bundle can fit.
    for (int row = model.rowCount() - 1; row >= 0; --row) {
        const auto index = model.index(row, 0);
        const auto tag = model.data(index, LogMessagesModel::TagRole).toString();
        const bool fromGroundUnit = tag == QStringLiteral("OHD[G]");
        if ((selection == GroundMessages::FromUnit && !fromGroundUnit) ||
            (selection == GroundMessages::FromApp && fromGroundUnit)) continue;
        const auto entry = QStringLiteral("[%1] %2\n")
            .arg(tag.left(80),
                 model.data(index, LogMessagesModel::MessageRole).toString().left(600)).toUtf8();
        if (text.size() + entry.size() > snapshotLimit) break;
        text.prepend(entry);
    }
    return redact(QString::fromUtf8(text));
}
}

void SupportLogs::recordAppMessage(QtMsgType type, const QString& text)
{
    const auto entry = QStringLiteral("%1 [%2] %3\n")
        .arg(QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs))
        .arg(static_cast<int>(type)).arg(text.left(1024)).toUtf8();
    auto& log = appLog();
    QMutexLocker lock(&log.mutex);
    while (log.bytes + entry.size() > appLogLimit) {
        log.bytes -= log.lines.front().size();
        log.lines.pop_front();
    }
    log.bytes += entry.size();
    log.lines.push_back(entry);
}

SupportLogs::SupportLogs(FleetControlLte& fleetControl)
    : m_fleetControl(fleetControl),
      m_units{{{OHD_SYS_ID_AIR, {}}, {OHD_SYS_ID_GROUND, {}}}}
{
    m_timer.setInterval(45);
    connect(&m_timer, &QTimer::timeout, this, &SupportLogs::poll);
    connect(&MavlinkTelemetry::instance(), &MavlinkTelemetry::supportLogPacket,
            this, &SupportLogs::handlePacket);
    connect(&m_fleetControl, &FleetControlLte::supportLogsUploaded, this,
            [this](const QJsonObject& response, const QString& error) {
        m_uploading = false;
        const auto url = response.value(QStringLiteral("url")).toString();
        const auto qr = response.value(QStringLiteral("qr")).toString();
        const auto expires = QDateTime::fromString(response.value(QStringLiteral("expiresAt")).toString(), Qt::ISODate);
        static const QRegularExpression shareUrl(QStringLiteral(R"(^https://openhd\.tech/l/[A-Za-z0-9_-]{32}$)"));
        if (error.isEmpty() && shareUrl.match(url).hasMatch() &&
            qr.startsWith(QStringLiteral("data:image/png;base64,")) && qr.size() <= 16'384 &&
            expires.isValid() && expires > QDateTime::currentDateTimeUtc()) {
            m_url = url;
            m_qr = qr;
            m_expires = QLocale().toString(expires.toLocalTime(), QLocale::ShortFormat);
            m_status = tr("Uploaded. Share the link or scan the QR code.");
            m_preview.clear();
            m_document = {};
        } else {
            m_status = error.isEmpty() ? tr("OpenHD.tech returned an invalid share link.") : error;
        }
        emit changed();
    });
}

bool SupportLogs::canUpload() const
{
    return !m_collecting && !m_uploading && !m_document.isEmpty();
}

void SupportLogs::collect()
{
    if (m_collecting || m_uploading) return;
    m_preview.clear();
    m_exportText.clear();
    m_url.clear();
    m_qr.clear();
    m_expires.clear();
    m_document = {};
    m_requestId = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_usbMode = false;
    startCollection(detailedPath);
}

void SupportLogs::collectUsb()
{
    if (m_collecting || m_uploading) return;
    m_usbMode = true;
    startCollection(usbPath);
}

void SupportLogs::startCollection(const char* path)
{
    m_clientSystem = QOpenHDMavlinkHelper::get_own_sys_id();
    m_directAir = MavlinkTelemetry::instance().is_direct_air_connection();
    if (m_usbMode) {
        m_usbAir = tr("Requesting USB diagnostics…");
        m_usbGround = m_directAir ? tr("Direct Air connection. No Ground unit on this connection.")
                                 : m_usbAir;
    } else {
        m_status = m_directAir ? tr("Collecting logs directly from Air…")
                               : tr("Collecting logs from Air and Ground…");
    }
    m_collecting = true;
    for (auto& unit : m_units) {
        unit.client.success = false;
        unit.detailed = true;
        if (unit.system == OHD_SYS_ID_AIR || !m_directAir) unit.client.start(path);
    }
    m_elapsed.start();
    m_timer.start();
    poll();
    emit changed();
}

void SupportLogs::cancel()
{
    if (!m_collecting) return;
    m_timer.stop();
    for (auto& unit : m_units) {
        unit.client.active = false;
        unit.client.content.clear();
    }
    m_collecting = false;
    m_status = tr("Collection canceled.");
    emit changed();
}

void SupportLogs::poll()
{
    if (m_elapsed.elapsed() >= (m_usbMode ? 30'000 : unitTimeLimitMs)) {
        finishCollection();
        return;
    }
    for (auto& unit : m_units) {
        if (const auto payload = unit.client.poll(unit.detailed ? 24 : 5)) {
            mavlink_message_t message{};
            mavlink_msg_file_transfer_protocol_pack(m_clientSystem, ClientComponent, &message,
                0, unit.system, MAV_COMP_ID_ONBOARD_COMPUTER, payload->data());
            MavlinkTelemetry::instance().sendMessage(message);
        } else if (!m_usbMode && unit.detailed && !unit.client.active && !unit.client.success &&
                   (unit.system == OHD_SYS_ID_AIR || !m_directAir)) {
            unit.detailed = false;
            unit.client.start(logPath);
        }
    }
    if (!m_units[0].client.active && !m_units[1].client.active) finishCollection();
}

void SupportLogs::handlePacket(int system, int targetSystem, const QByteArray& bytes)
{
    if (!m_collecting || targetSystem != m_clientSystem) return;
    openhd::settings::FtpPayload payload{};
    if (bytes.size() != static_cast<int>(payload.size())) return;
    std::copy_n(reinterpret_cast<const uint8_t*>(bytes.constData()), payload.size(), payload.begin());
    for (auto& unit : m_units) {
        if (unit.system != system) continue;
        // The metadata client also checks sequence, opcode, offset and size.
        // Keep support snapshots small even when talking to a different firmware.
        const auto limit = m_usbMode ? usbWireLimit : unit.detailed ? detailedWireLimit : snapshotLimit;
        if (payload[3] == 128 && payload[5] == 4 && payload[4] == 4 &&
            openhd::settings::u32(payload.data() + 12) > limit) {
            payload[3] = 129;
        }
        if (unit.client.handle(payload) && !m_usbMode && unit.detailed && !unit.client.active &&
            !unit.client.success && payload[5] == 4) {
            unit.detailed = false;
            unit.client.start(logPath);
        }
        return;
    }
}

void SupportLogs::finishCollection()
{
    m_timer.stop();
    m_collecting = false;
    if (m_usbMode) {
        for (auto& unit : m_units) {
            if (unit.system == OHD_SYS_ID_AIR || !m_directAir) {
                auto& report = unit.system == OHD_SYS_ID_AIR ? m_usbAir : m_usbGround;
                const auto bytes = QByteArray::fromStdString(unit.client.content);
                report = unit.client.success && bytes.startsWith("OpenHD USB diagnostics\n")
                    ? QString::fromUtf8(bytes.mid(sizeof("OpenHD USB diagnostics\n") - 1)).trimmed()
                    : tr("USB diagnostics unavailable. Check the link and update the unit firmware.");
            }
            unit.client.active = false;
            unit.client.content.clear();
        }
        emit changed();
        return;
    }
    const auto reportUnit = [](const Unit& unit, const LogMessagesModel& fallback, GroundMessages selection) {
        if (unit.client.success && !unit.client.content.empty()) {
            const auto bytes = QByteArray::fromStdString(unit.client.content);
            QByteArray text = bytes;
            if (unit.detailed && !bytes.startsWith("OpenHD support diagnostics\n")) {
                text.clear();
                if (bytes.size() > 4 && qFromBigEndian<quint32>(bytes.constData()) <= detailedTextLimit) {
                    text = qUncompress(bytes);
                    if (text.size() > detailedTextLimit || !text.startsWith("OpenHD support diagnostics\n"))
                        text.clear();
                }
            }
            if (!text.isEmpty()) return QJsonObject{
                {QStringLiteral("source"), unit.detailed ? QStringLiteral("OpenHD diagnostics") : QStringLiteral("OpenHD")},
                {QStringLiteral("text"), redact(QString::fromUtf8(text))}};
        }
        const auto text = displayedMessages(fallback, selection);
        return QJsonObject{{QStringLiteral("source"), text.isEmpty() ? QStringLiteral("Unavailable")
                                                                    : QStringLiteral("QOpenHD messages")},
                           {QStringLiteral("text"), text}};
    };
    const auto air = reportUnit(m_units[0], LogMessagesModel::instanceOHDAir(), GroundMessages::All);
    const auto ground = m_directAir
        ? QJsonObject{{QStringLiteral("source"), QStringLiteral("Direct Air")},
                      {QStringLiteral("text"), QString()}}
        : reportUnit(m_units[1], LogMessagesModel::instanceGround(), GroundMessages::FromUnit);
    const auto describe = [this](const QJsonObject& unit) {
        const auto source = unit.value(QStringLiteral("source")).toString();
        if (source == QStringLiteral("OpenHD diagnostics")) return tr("System and OpenHD logs");
        if (source == QStringLiteral("OpenHD")) return tr("OpenHD process log only");
        if (source == QStringLiteral("QOpenHD messages")) return tr("Messages received by QOpenHD");
        if (source == QStringLiteral("Direct Air")) return tr("No Ground unit on this connection");
        return tr("Unavailable");
    };
    const auto airText = air.value(QStringLiteral("text")).toString();
    const auto groundText = ground.value(QStringLiteral("text")).toString();
    const auto appText = redact(QString::fromUtf8(readAppLog()) +
        displayedMessages(LogMessagesModel::instanceGround(), GroundMessages::FromApp));
    for (auto& unit : m_units) {
        unit.client.active = false;
        unit.client.content.clear();
    }
    if (airText.isEmpty() && groundText.isEmpty() && appText.isEmpty()) {
        m_status = tr("No logs available. Connect to Air directly or through Ground and collect again.");
    } else {
        m_document = {{QStringLiteral("requestId"), m_requestId},
                      {QStringLiteral("air"), air}, {QStringLiteral("ground"), ground},
                      {QStringLiteral("qopenhd"), appText}};
        const auto format = tr("Air · %1\n%2\nGround · %3\n%4\nQOpenHD\n%5");
        m_exportText = format.arg(describe(air), airText, describe(ground), groundText, appText);
        const auto excerpt = [this](const QString& text) {
            constexpr int previewLimit = 8192;
            if (text.size() <= previewLimit) return text;
            return text.left(previewLimit) + tr("\n[Preview shortened. Download logs to review the full bundle.]\n");
        };
        m_preview = format.arg(describe(air), excerpt(airText), describe(ground), excerpt(groundText), excerpt(appText));
        m_status = tr("Review the logs before uploading.");
        if (air.value(QStringLiteral("source")).toString() != QStringLiteral("OpenHD diagnostics") ||
            (!m_directAir && ground.value(QStringLiteral("source")).toString() != QStringLiteral("OpenHD diagnostics"))) {
            m_status = tr("System logs are unavailable for one or more units. Review the partial bundle before sending.");
        } else if (m_directAir) {
            m_status = tr("Air logs collected directly. Review them before uploading.");
        }
    }
    emit changed();
}

void SupportLogs::upload()
{
    if (!canUpload()) return;
    m_uploading = true;
    m_status = tr("Uploading to OpenHD.tech…");
    emit changed();
    m_fleetControl.uploadSupportLogs(m_document);
}

void SupportLogs::copyLink() const
{
    if (!m_url.isEmpty()) QGuiApplication::clipboard()->setText(m_url);
}

void SupportLogs::download()
{
    if (!canDownload()) return;
    const auto name = QStringLiteral("OpenHD-support-%1.txt")
        .arg(m_requestId);
#ifdef Q_OS_ANDROID
#if QT_VERSION < QT_VERSION_CHECK(6, 0, 0)
    const auto context = QtAndroid::androidContext();
#else
    const auto context = QNativeInterface::QAndroidApplication::context();
#endif
    const auto filename = LogJniObject::fromString(name);
    const auto log = LogJniObject::fromString(m_exportText);
    if (LogJniObject::callStaticMethod<jboolean>(
            "org/openhd/SupportLogDownload", "save",
            "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;)Z",
            context.object(), filename.object<jstring>(), log.object<jstring>())) {
        m_status = tr("Saved %1 to Downloads.").arg(name);
        emit changed();
        return;
    }
#endif
    auto directory = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (directory.isEmpty()) directory = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
    const auto path = QDir(directory).filePath(name);
    const auto data = m_exportText.toUtf8();
    QSaveFile file(path);
    const bool saved = !directory.isEmpty() && QDir().mkpath(directory) &&
        file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
    m_status = saved ? tr("Saved logs to %1").arg(QDir::toNativeSeparators(path))
                     : tr("Could not save logs to Downloads.");
    emit changed();
}

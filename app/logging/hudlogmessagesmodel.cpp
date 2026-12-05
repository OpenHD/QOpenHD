#include "hudlogmessagesmodel.h"

#include <QRegularExpression>
#include <QStringList>

#include <algorithm>

using Clock = std::chrono::steady_clock;
using namespace std::chrono_literals;

HUDLogMessagesModel::HUDLogMessagesModel(QObject *parent)
    : QObject(parent)
{
    // Producers on telemetry threads deliver updates to the GUI thread.
    connect(this, &HUDLogMessagesModel::signalAddLogMessage,
            this, &HUDLogMessagesModel::receiveMessage);
    connect(&m_cleanupTimer, &QTimer::timeout, this, &HUDLogMessagesModel::expireMessages);
    m_cleanupTimer.setInterval(250);
}

HUDLogMessagesModel& HUDLogMessagesModel::instance()
{
    static HUDLogMessagesModel model;
    return model;
}

void HUDLogMessagesModel::add_message(int severity, QString message)
{
    emit signalAddLogMessage(severity, message);
}

void HUDLogMessagesModel::add_message_info(QString message)
{
    add_message(6, message);
}

void HUDLogMessagesModel::add_message_warning(QString message)
{
    add_message(4, message);
}

HUDLogMessagesModel::Message HUDLogMessagesModel::classify(int severity, QString text)
{
    text = text.simplified();
    // Flight-controller STATUSTEXT is wrapped in brackets by its HUD producer.
    const bool fromFlightController = text.startsWith('[') && text.endsWith(']');
    if (fromFlightController)
        text = text.mid(1, text.size() - 2).trimmed();
    if (text.isEmpty())
        return {};

    static const QRegularExpression arming(
        QStringLiteral(R"(^(?:pre[ -]?arm(?:ing)?\s*:|arm(?:ing)?\s*:|arm\s+-\s+|arm not possible\b|(?:cannot|can['’]t|unable to) arm\b|arming (?:denied|failed|blocked)\b)[\s:!.\-]*(?:because(?: of)?\s+)?)"),
        QRegularExpression::CaseInsensitiveOption);
    bool armingFailure = false;
    for (auto match = arming.match(text); match.hasMatch(); match = arming.match(text)) {
        armingFailure = true;
        text = text.mid(match.capturedLength());
    }

    QString key = text.toCaseFolded();
    // INAV can send a standalone result followed by a separate calibration
    // reason. These exact FC reports are also useful if they arrive first.
    if (fromFlightController && (key == QStringLiteral("compass not calibrated")
                                 || key == QStringLiteral("accelerometer not calibrated")))
        armingFailure = true;
    if (armingFailure)
        severity = std::min(severity, 4);

    struct Topic {
        const char* group;
        const char* icon;
        QRegularExpression pattern;
    };
    static const Topic topics[] = {
        {"safety", "warning", QRegularExpression(QStringLiteral(R"(\b(?:fail[ -]?safe|geofence|safety switch)\b)"))},
        {"navigation", "compass", QRegularExpression(QStringLiteral(R"(\b(?:compass\w*|magnetometer\w*)\b)"))},
        {"navigation", "gps", QRegularExpression(QStringLiteral(R"(\b(?:gps|gnss|satellites?|rtk)\b)"))},
        {"navigation", "compass", QRegularExpression(QStringLiteral(R"(\b(?:ekf\d*|ahrs|navigation|position estimate)\b)"))},
        {"power", "battery", QRegularExpression(QStringLiteral(R"(\b(?:batter\w+|voltage|under[ -]?voltage|power supply)\b)"))},
        {"radio", "radio", QRegularExpression(QStringLiteral(R"(\b(?:rc|rssi|radio|receiver|mavlink|telemetry|bind phrase|air unit|ground unit|wi-?fi|wifibroadcast)\b)"))},
        {"video", "video", QRegularExpression(QStringLiteral(R"(\b(?:video|camera|cam\d+|encod\w+|decod\w+|bitrate|resolution|recording)\b)"))},
        {"storage", "storage", QRegularExpression(QStringLiteral(R"(\b(?:storage|sd card|disk|log file)\b)"))},
        {"vehicle", "vehicle", QRegularExpression(QStringLiteral(R"(\b(?:disarmed|armed|flight mode|mission|flight controller|fc|motor\w*|esc\d*|throttle)\b)"))},
        {"sensors", "sensors", QRegularExpression(QStringLiteral(R"(\b(?:calibrat\w+|sensor\w*|imu|accel\w*|gyro\w*|baro\w*|airspeed)\b)"))},
    };

    QString group = severity <= 3 ? QStringLiteral("errors")
                  : severity <= 4 ? QStringLiteral("warnings")
                                  : QStringLiteral("status");
    QString icon = severity <= 4 ? QStringLiteral("warning") : QStringLiteral("info");
    for (const auto& topic : topics) {
        if (topic.pattern.match(key).hasMatch()) {
            group = QString::fromLatin1(topic.group);
            icon = QString::fromLatin1(topic.icon);
            break;
        }
    }

    if (armingFailure) {
        group = QStringLiteral("arming");
        if (key == QStringLiteral("compass not calibrated")) {
            text = tr("Compass not calibrated");
        } else if (key == QStringLiteral("accelerometer not calibrated")) {
            text = tr("Accelerometer not calibrated");
        } else {
            static const QRegularExpression noFix(QStringLiteral(
                R"(^(?:no (?:gps|gnss) fix|(?:gps|gnss)\s*:?\s*(?:no fix|bad fix))$)"));
            if (noFix.match(key).hasMatch()) {
                key = QStringLiteral("no gps fix");
                text = tr("No GPS Fix");
            }
        }
    }

    // ArduPilot may report failing pre-arm checks about 30 seconds apart.
    const auto lifetime = armingFailure ? 40s : severity <= 4 ? 15s : 6s;
    return {group, text, key, icon, severity, Clock::now() + lifetime};
}

QString HUDLogMessagesModel::groupTitle(const QString& group) const
{
    if (group == QStringLiteral("arming")) return tr("Unable to Arm");
    if (group == QStringLiteral("safety")) return tr("Flight Safety");
    if (group == QStringLiteral("navigation")) return tr("Navigation");
    if (group == QStringLiteral("power")) return tr("Power");
    if (group == QStringLiteral("radio")) return tr("Radio & Telemetry");
    if (group == QStringLiteral("video")) return tr("Video");
    if (group == QStringLiteral("storage")) return tr("Storage");
    if (group == QStringLiteral("vehicle")) return tr("Vehicle");
    if (group == QStringLiteral("sensors")) return tr("Sensors & Calibration");
    if (group == QStringLiteral("errors")) return tr("Errors");
    if (group == QStringLiteral("warnings")) return tr("Warnings");
    return tr("Status");
}

void HUDLogMessagesModel::receiveMessage(int severity, QString text)
{
    auto message = classify(severity, text);
    if (message.group.isEmpty())
        return;

    for (auto& active : m_messages) {
        // The fallback group can change when a producer updates the severity.
        const bool sameContext = (active.group == QStringLiteral("arming"))
                              == (message.group == QStringLiteral("arming"));
        if (sameContext && active.key == message.key) {
            active.expires = message.expires;
            if (active.severity != message.severity) {
                active = message;
                updateGroups();
            }
            return;
        }
    }

    m_messages.push_back(message);
    if (!m_cleanupTimer.isActive())
        m_cleanupTimer.start();
    updateGroups();
}

void HUDLogMessagesModel::clearArmingWarnings()
{
    m_messages.erase(std::remove_if(m_messages.begin(), m_messages.end(), [](const Message& message) {
        return message.group == QStringLiteral("arming");
    }), m_messages.end());
    if (m_messages.isEmpty())
        m_cleanupTimer.stop();
    updateGroups();
}

void HUDLogMessagesModel::expireMessages()
{
    const auto now = Clock::now();
    const auto expired = std::remove_if(m_messages.begin(), m_messages.end(), [now](const Message& message) {
        return message.expires <= now;
    });
    if (expired == m_messages.end())
        return;

    m_messages.erase(expired, m_messages.end());
    if (m_messages.isEmpty())
        m_cleanupTimer.stop();
    updateGroups();
}

void HUDLogMessagesModel::updateGroups()
{
    // Keep insertion order among equally urgent reasons. A repeated report
    // refreshes its deadline without moving the row or interrupting a tap.
    auto ordered = m_messages;
    std::stable_sort(ordered.begin(), ordered.end(), [](const Message& a, const Message& b) {
        if (a.severity != b.severity) return a.severity < b.severity;
        return a.group == QStringLiteral("arming") && b.group != QStringLiteral("arming");
    });

    QStringList groupOrder;
    QHash<QString, QVariantList> rows;
    QHash<QString, int> levels;
    QHash<QString, QString> icons;
    for (const auto& message : ordered) {
        if (!rows.contains(message.group)) {
            groupOrder.append(message.group);
            rows.insert(message.group, {});
            levels.insert(message.group, message.severity);
            icons.insert(message.group, message.group == QStringLiteral("arming")
                                            ? QStringLiteral("lock") : message.icon);
        }
        // A bare arming denial contributes the heading and stays active
        // independently of the reasons, but has no child row of its own.
        if (!message.text.isEmpty()) {
            rows[message.group].append(QVariantMap{
                {QStringLiteral("text"), message.text},
                {QStringLiteral("icon"), message.icon},
                {QStringLiteral("level"), message.severity}
            });
        }
    }

    QVariantList groups;
    for (const auto& group : groupOrder) {
        groups.append(QVariantMap{
            {QStringLiteral("id"), group},
            {QStringLiteral("title"), groupTitle(group)},
            {QStringLiteral("icon"), icons.value(group)},
            {QStringLiteral("level"), levels.value(group)},
            {QStringLiteral("messages"), rows.value(group)}
        });
    }
    if (m_groups != groups) {
        m_groups = groups;
        emit groupsChanged();
    }
}

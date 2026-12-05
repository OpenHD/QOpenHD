#ifndef HUDLOGMESSAGESMODEL_H
#define HUDLOGMESSAGESMODEL_H

#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVector>

#include <chrono>

class HUDLogMessagesModel : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList groups READ groups NOTIFY groupsChanged)

public:
    explicit HUDLogMessagesModel(QObject *parent = nullptr);
    static HUDLogMessagesModel& instance();

    Q_INVOKABLE void add_message(int severity, QString message);
    Q_INVOKABLE void add_message_info(QString message);
    Q_INVOKABLE void add_message_warning(QString message);

    QVariantList groups() const { return m_groups; }
    void clearArmingWarnings();

signals:
    void signalAddLogMessage(int severity, QString message);
    void groupsChanged();

private:
    struct Message {
        QString group;
        QString text;
        QString key;
        QString icon;
        int severity;
        std::chrono::steady_clock::time_point expires;
    };

    static Message classify(int severity, QString text);
    QString groupTitle(const QString& group) const;
    void receiveMessage(int severity, QString text);
    void expireMessages();
    void updateGroups();

    QVector<Message> m_messages;
    QVariantList m_groups;
    QTimer m_cleanupTimer;
};

#endif

#pragma once

#include <QObject>
#include <QVideoSink>
#include <memory>

class MacVideoStream final : public QObject
{
    Q_OBJECT

public:
    explicit MacVideoStream(bool primary, QObject* parent = nullptr);
    ~MacVideoStream() override;

    Q_INVOKABLE void setSink(QVideoSink* sink);

private:
    class Private;
    std::unique_ptr<Private> d;
};

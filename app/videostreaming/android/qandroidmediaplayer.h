#ifndef QANDROIDMEDIAPLAYER_H
#define QANDROIDMEDIAPLAYER_H

#include <QAndroidJniObject>
#include <QObject>
#include <QPointer>

#include "lowlagdecoder.h"
#include "../gstreamer/gstrtpreceiver.h"
#include "../vscommon/QOpenHDVideoHelper.hpp"

namespace phoneavc { class Video; }
class QSurfaceTexture;
class QAndroidMediaPlayer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QSurfaceTexture *videoOut READ videoOut WRITE setVideoOut NOTIFY videoOutChanged)

public:
    QAndroidMediaPlayer(QObject *parent = nullptr);
    ~QAndroidMediaPlayer();

    QSurfaceTexture *videoOut() const;
    void setVideoOut(QSurfaceTexture *videoOut);

    //Q_INVOKABLE void playFile(const QString &file);
    void switch_primary_secondary();
    void refreshStreamCodec();
private:
    void setup_start_video_decoder_display(const QOpenHDVideoHelper::VideoStreamConfig &config);
    void stop_cleanup_decoder_display();
signals:
    void videoOutChanged();

private:
    QPointer<QSurfaceTexture> m_videoOut;
private:
    std::unique_ptr<phoneavc::Video> m_phone;
    int m_port=5600;
    bool m_useNative=false;
    void startNative();
    void sampleNative();
    bool m_primaryVideoEnabled = true;
    std::unique_ptr<LowLagDecoder> m_low_lag_decoder=nullptr;
    std::unique_ptr<GstRtpReceiver> m_receiver=nullptr;
};

#endif // QANDROIDMEDIAPLAYER_H

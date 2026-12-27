#include "qandroidmediaplayer.h"
#include "qsurfacetexture.h"

#include <QAndroidJniEnvironment>
#include <QDebug>
#include <QGuiApplication>
#include <QTimer>
#include <QDateTime>
#include <QSettings>
#include "phonevideo.h"

#include <decodingstatistcs.h>

QAndroidMediaPlayer::QAndroidMediaPlayer(QObject *parent)
    : QObject(parent)
{
    const auto settings = QOpenHDVideoHelper::read_config_from_settings();
    m_primaryVideoEnabled = !settings.generic.dev_disable_primary_video;
    if (!m_primaryVideoEnabled) {
        qInfo() << "Primary Android video disabled in settings; skipping decoder initialization";
        return;
    }
    setup_start_video_decoder_display(settings);
    auto* timer=new QTimer(this);
    connect(timer,&QTimer::timeout,this,&QAndroidMediaPlayer::sampleNative);
    timer->start(1000);
    connect(qGuiApp,&QGuiApplication::applicationStateChanged,this,[this](Qt::ApplicationState s){
        if(!m_useNative) return;
        if(s==Qt::ApplicationActive) startNative();
        else if(s==Qt::ApplicationHidden || s==Qt::ApplicationSuspended) m_phone.reset();
    });
}

void QAndroidMediaPlayer::setup_start_video_decoder_display(const QOpenHDVideoHelper::VideoStreamConfig &config)
{
    // Everything should be cleaned up
    assert(m_low_lag_decoder==nullptr);
    assert(m_receiver==nullptr);
    const auto codec = config.generic.qopenhd_switch_primary_secondary
                           ? config.secondary_stream_config.video_codec
                           : config.primary_stream_config.video_codec;
    m_port=(config.generic.qopenhd_switch_primary_secondary ?
            config.secondary_stream_config : config.primary_stream_config).udp_rtp_input_port;
    m_useNative=codec==QOpenHDVideoHelper::VideoCodecH264 &&
                QSettings().value("android_native_avc",true).toBool();
    if(m_useNative) return;
    m_low_lag_decoder=std::make_unique<LowLagDecoder>(nullptr, false, "primary");
    auto stats_cb=[](const DecodingInfo di){
        std::stringstream ss;
        ss<<di.avgDecodingTime_ms<<"ms";
        DecodingStatistcs::instance().set_decode_time(ss.str().c_str());
    };
    m_low_lag_decoder->registerOnDecodingInfoChangedCallback(stats_cb);
    auto ratio_changed_cb=[this](const VideoRatio ratio){
        DecodingStatistcs::instance().util_set_primary_stream_frame_format("android",ratio.width,ratio.height);
        if(m_videoOut){
            m_videoOut->set_video_texture_size(ratio.width,ratio.height);
        }
    };
    m_low_lag_decoder->registerOnDecoderRatioChangedCallback(ratio_changed_cb);
    m_receiver=std::make_unique<GstRtpReceiver>(m_port,codec);
}

void QAndroidMediaPlayer::startNative()
{
    if(!m_useNative || m_phone || !m_videoOut || !m_videoOut->surfaceTexture().isValid()) return;
    if(qGuiApp->applicationState()==Qt::ApplicationHidden ||
       qGuiApp->applicationState()==Qt::ApplicationSuspended) return;
    QAndroidJniObject surface("android/view/Surface","(Landroid/graphics/SurfaceTexture;)V",
                              m_videoOut->surfaceTexture().object());
    if(!surface.isValid()) return;
    QAndroidJniEnvironment env;
    const bool priority=QSettings().value("android_video_first",true).toBool();
    m_phone=std::make_unique<phoneavc::Video>(env.operator->(),surface.object(),priority,
                    QAndroidJniObject::getStaticField<jint>("android/os/Build$VERSION","SDK_INT")>=30);
    if(!m_phone->start(m_port)) {
        qWarning()<<"Native AVC could not start on port"<<m_port;
        m_phone.reset();
    } else qInfo()<<"Native AVC listening on"<<m_port;
}

void QAndroidMediaPlayer::sampleNative()
{
    if(!m_phone || !m_videoOut) return;
    auto& r=*m_phone->rx;
    auto& stats=DecodingStatistcs::instance();
    const int w=m_phone->width.load(), h=m_phone->height.load();
    if(w>0 && h>0) {
        m_videoOut->set_video_texture_size(w,h);
        stats.util_set_primary_stream_frame_format("Native AVC",w,h);
    }
    const auto now=phoneavc::Clock::now();
    const double seconds=std::chrono::duration<double>(now-m_phone->sampled).count();
    if(seconds<=0) return;
    const auto pictures=r.pictures.load();
    const auto released=m_phone->rendered.load();
    const auto fps=(pictures-m_phone->previousPictures)/seconds;
    const auto outputFps=(released-m_phone->previousReleased)/seconds;
    const auto stamp=QDateTime::currentMSecsSinceEpoch();
    stats.set_rtp_picture_fps(fps);
    stats.set_rtp_picture_sample_ms(pictures ? stamp : 0);
    stats.set_estimate_rtp_fps(QString::number(fps,'f',1)+" fps");
    stats.set_decode_time(outputFps>0 ? QString::number(m_phone->latencyMs.load())+" ms" : "?");
    stats.set_parse_and_enqueue_time(outputFps>0 ? QString::number(r.ageMs.load())+" ms" : "?");
    stats.set_video_timing_sample_ms(outputFps>0 ? stamp : 0);
    m_phone->sampled=now;
    m_phone->previousPictures=pictures;
    m_phone->previousReleased=released;
    stats.set_n_missing_rtp_video_packets(int(r.gaps.load()));
    stats.set_n_decoder_dropped_frames(int(r.drops()));
    stats.set_decoding_type(QStringLiteral("Native AVC"));
    if(QSettings().value("android_avc_stats",false).toBool())
        qInfo()<<"NativeAVC rx_fps"<<fps<<"output_fps"<<outputFps<<"queue"<<r.depth()<<"age_ms"<<r.ageMs.load()<<"gap_packets"<<qulonglong(r.gaps.load())
               <<"bad_pictures"<<qulonglong(r.rejected.load())<<"waiting_idr"<<qulonglong(r.waiting.load())
               <<"drops"<<r.drops()<<"stalls"<<r.stalls.load()<<"resets"<<m_phone->resets.load()
               <<"submitted"<<r.accepted.load()<<"released"<<m_phone->rendered.load()
               <<"decode_ms"<<m_phone->latencyMs.load();
}

void QAndroidMediaPlayer::stop_cleanup_decoder_display()
{
    m_phone.reset();
    // first, we stop the rtp receiver
    if (m_receiver) {
        m_receiver->stop_receiving();
        m_receiver=nullptr;
    }
    // Then we can safely clean up the decoder (and its surface)
    if (m_low_lag_decoder) {
        m_low_lag_decoder->setOutputSurface(nullptr,nullptr);
        m_low_lag_decoder=nullptr;
    }
}

QAndroidMediaPlayer::~QAndroidMediaPlayer()
{
    /*QAndroidJniEnvironment env;
    m_mediaPlayer.callMethod<void>("stop");
    m_mediaPlayer.callMethod<void>("reset");
    m_mediaPlayer.callMethod<void>("release");*/
    //m_mediaPlayer.callMethod<void>("releaseAll");

    stop_cleanup_decoder_display();
}

QSurfaceTexture *QAndroidMediaPlayer::videoOut() const
{
    return m_videoOut;
}

void QAndroidMediaPlayer::setVideoOut(QSurfaceTexture *videoOut)
{
    if (m_videoOut == videoOut)
        return;
    if (m_videoOut)
        m_videoOut->disconnect(this);
    m_phone.reset();
    m_videoOut = videoOut;
    if(!videoOut) { emit videoOutChanged(); return; }
    if (!m_primaryVideoEnabled) {
        qInfo() << "Primary Android video is disabled; not attaching video surface";
        emit videoOutChanged();
        return;
    }

    if(m_useNative) {
        connect(videoOut,&QSurfaceTexture::surfaceTextureChanged,this,[this]{
            m_phone.reset();
            startNative();
        });
        connect(videoOut,&QObject::destroyed,this,[this]{m_phone.reset();});
        startNative();
        emit videoOutChanged();
        return;
    }
    auto setSurfaceTexture = [=]{
        // Create a new Surface object from our SurfaceTexture
        /*QAndroidJniObject surface("android/view/Surface",
                                  "(Landroid/graphics/SurfaceTexture;)V",
                                   m_videoOut->surfaceTexture().object());

        // Set the new surface to m_mediaPlayer object
        m_mediaPlayer.callMethod<void>("setSurface",
                                       "(Landroid/view/Surface;)V",
                                       surface.object());*/
        /*m_mediaPlayer.callMethod<void>("setSurfaceTexture",
                                       "(Landroid/graphics/SurfaceTexture;)V",
                                       m_videoOut->surfaceTexture().object());*/
        {
            QAndroidJniObject surface("android/view/Surface",
                                              "(Landroid/graphics/SurfaceTexture;)V",
                                               m_videoOut->surfaceTexture().object());
            QAndroidJniEnvironment env;
            m_low_lag_decoder->setOutputSurface(env,surface.object());
        }
        if (!m_receiver || !m_low_lag_decoder) {
            qWarning() << "Primary Android video pipeline not initialized; cannot start playback";
            return;
        }
        auto cb=[this](std::shared_ptr<std::vector<uint8_t>> sample){
            bool is_h265=m_receiver->get_codec()==QOpenHDVideoHelper::VideoCodecH265;
            NALU nalu(sample->data(),sample->size(),is_h265);
            //qDebug()<<"XGot frame:"<<nalu.get_nal_unit_type_as_string().c_str();
            m_low_lag_decoder->interpretNALU(nalu);
        };
        m_receiver->start_receiving(cb);
    };
    if (videoOut->surfaceTexture().isValid()){
        setSurfaceTexture();
    }else{
        connect(m_videoOut.data(), &QSurfaceTexture::surfaceTextureChanged, this, setSurfaceTexture);
    }
    emit videoOutChanged();
}

void QAndroidMediaPlayer::switch_primary_secondary()
{
    // first, we stop the rtp receiver
    m_phone.reset();
    if(!m_receiver) return;
    m_receiver->stop_receiving();
    // Then we can safely clean up the decoder (and its surface)
    m_low_lag_decoder->setOutputSurface(nullptr,nullptr);
    // and re-create it with the right video port as input
}

void QAndroidMediaPlayer::refreshStreamCodec()
{
    if (!m_primaryVideoEnabled)
        return;

    const auto config = QOpenHDVideoHelper::read_config_from_settings();
    const auto codec = config.generic.qopenhd_switch_primary_secondary
                           ? config.secondary_stream_config.video_codec
                           : config.primary_stream_config.video_codec;
    const int port=(config.generic.qopenhd_switch_primary_secondary ?
                    config.secondary_stream_config : config.primary_stream_config).udp_rtp_input_port;
    if (port==m_port && ((m_useNative && codec==QOpenHDVideoHelper::VideoCodecH264) ||
                         (m_receiver && m_receiver->get_codec()==codec)))
        return;

    const auto surface = m_videoOut;
    if (m_videoOut)
        m_videoOut->disconnect(this);
    m_videoOut.clear();
    stop_cleanup_decoder_display();
    setup_start_video_decoder_display(config);
    if (surface)
        setVideoOut(surface.data());
}

/*void QAndroidMediaPlayer::playFile(const QString &file)
{
    qDebug()<<"QAndroidMediaPlayer::playFile"<<file;
    QAndroidJniEnvironment env;
    m_mediaPlayer.callMethod<void>("playUrl", "(Ljava/lang/String;)V", QAndroidJniObject::fromString(file).object());
    m_mediaPlayer.callMethod<void>("stop"); // try to stop the media player.
    m_mediaPlayer.callMethod<void>("reset"); // try to reset the media player.

    // http://developer.android.com/reference/android/media/MediaPlayer.html#setDataSource(java.lang.String) - the path of the file, or the http/rtsp URL of the stream you want to play.
    m_mediaPlayer.callMethod<void>("setDataSource", "(Ljava/lang/String;)V", QAndroidJniObject::fromString(file).object());

    // prepare media player
    m_mediaPlayer.callMethod<void>("prepare");

    // start playing
    m_mediaPlayer.callMethod<void>("start");
}*/

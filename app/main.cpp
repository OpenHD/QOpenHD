#include <QFile>
#include <QSysInfo>
#include "util/settingsbackup.h"
#include "util/uisimulator.h"
#include "qqmlcontext.h"
#include "qscreen.h"
#include <QApplication>
#include <QQuickWindow>
#include <QEventLoop>
#include <QTimer>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QDebug>
#include <QFontDatabase>
#include <QFont>
#include <QElapsedTimer>
#include <QHash>
#include <QMutex>
#include <QMutexLocker>
#include <atomic>
#include <cstdio>
#include <exception>
#include <new>
#if defined(__android__)
#include <QtAndroid>
#endif

#include "telemetry/models/fcmavlinksystem.h"
#include "telemetry/action/fcaction.h"
#include "telemetry/action/ohdaction.h"
#include "telemetry/models/fcmavlinkmissionitemsmodel.h"
#include "telemetry/action/fcmissionhandler.h"
#include "telemetry/models/camerastreammodel.h"
#include "telemetry/models/aohdsystem.h"
#include "telemetry/models/wificard.h"
#include "telemetry/MavlinkTelemetry.h"
#include "telemetry/models/rcchannelsmodel.h"
#include "telemetry/models/markermodel.h"
#include "telemetry/settings/mavlinksettingsmodel.h"
#include "telemetry/settings/wblinksettingshelper.h"
#include "telemetry/settings/frequencyhelper.h"
#include "telemetry/settings/pollutionhelper.h"
#include "telemetry/settings/mlrscontroller.h"
#include "osd/speedladder.h"
#include "osd/altitudeladder.h"
#include "osd/headingladder.h"
#include "osd/horizonladder.h"
#include "osd/flightpathvector.h"
#include "osd/aoagauge.h"
#include "adsb/adsbvehicle.h"
#include "adsb/adsbvehiclemanager.h"
#include "adsb/qmlobjectlistmodel.h"


// Video - annyoing ifdef crap is needed for all the different platforms / configurations
#include "decodingstatistcs.h"
#ifdef QOPENHD_ENABLE_NXP_VIDEO
#include "videostreaming/nxp/NxpVideoController.hpp"
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
#include "videostreaming/rockchip/GroundOsdRecorder.hpp"
#endif
#endif
#ifdef QOPENHD_ENABLE_MAC_VIDEO
#include "videostreaming/macos/macvideostream.h"
#endif
#ifdef QOPENHD_ENABLE_VIDEO_VIA_AVCODEC
#include "QSGVideoTextureItem.h"
#include "videostreaming/avcodec/drm_kms/x86_kms.h"
#endif
#ifdef QOPENHD_ENABLE_GSTREAMER_QMLGLSINK
#include "videostreaming/gstreamer/gst_helper.hpp"
#include "videostreaming/gstreamer/gstqmlglsinkstream.h"
#include "videostreaming/gstreamer/gstrtpaudioplayer.h"
#endif //QOPENHD_ENABLE_GSTREAMER_QMLGLSINK
#ifdef QOPENHD_ENABLE_VIDEO_VIA_ANDROID
#include <videostreaming/android/qandroidmediaplayer.h>
#include <videostreaming/android/qandroidsecondarymediaplayer.h>
#include <videostreaming/android/qsurfacetexture.h>
#endif
#include "videostreaming/vscommon/QOpenHDVideoHelper.hpp"
#include "videostreaming/vscommon/audio_playback.h"
#include "util/audioannouncements.h"
#ifdef QOPENHD_ENABLE_QT_AUDIO
#include "videostreaming/vscommon/qt_audio_player.h"
#endif
// Video end

#include "util/qrenderstats.h"
#include "map/offlinemaptileprovider.h"
#include "map/offlinemapbuilder.h"
#include "fleetcontrol/fleetcontrollte.h"

#if defined(__ios__)
#include "platform/appleplatform.h"
#endif

#if defined(__windows__)
#include <windows.h>
#include <stdio.h>
#include <fcntl.h>

void attachConsole() {
    if (AttachConsole(ATTACH_PARENT_PROCESS) || AllocConsole()) {
        freopen("CONOUT$", "w", stdout);
        freopen("CONOUT$", "w", stderr);
        setvbuf(stdout, nullptr, _IONBF, 0);
        setvbuf(stderr, nullptr, _IONBF, 0);
        printf("Console attached!\n");
    } else {
        MessageBoxA(NULL, "Failed to attach console!", "Error", MB_OK | MB_ICONERROR);
    }
}
#endif

#include "logging/logmessagesmodel.h"
#include "logging/supportlogs.h"
#include "logging/hudlogmessagesmodel.h"
#include "util/qopenhd.h"
#include "util/mousehelper.h"
#include "util/WorkaroundMessageBox.h"
#include "util/restartqopenhdmessagebox.h"

#if defined(OPENSSL_VERSION_MAJOR) && OPENSSL_VERSION_MAJOR >= 3
RESOLVEFUNC(SSL_get1_peer_certificate);
RESOLVEFUNC(EVP_PKEY_get_base_id);
#endif // OPENSSL_VERSION_MAJOR >= 3

//#include <qpa/qplatformnativeinterface.h>
//#include <xf86drm.h>
//#include <xf86drmMode.h>

// Load all the fonts we use ?!
static void load_fonts(){
    try {
    QFontDatabase::addApplicationFont(":/resources/Font Awesome 5 Free-Solid-900.otf");
    QFontDatabase::addApplicationFont(":/resources/osdicons.ttf");
    QFontDatabase::addApplicationFont(":/resources/materialdesignicons-webfont.ttf");
    //
    QFontDatabase::addApplicationFont(":/osdfonts/Acme-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Aldrich-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/AnonymousPro-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/AnonymousPro-BoldItalic.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Archivo-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Archivo-Medium.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Archivo-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/ArchivoBlack-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Armata-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Bangers-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/BlackOpsOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Bungee-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Carbon-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Chicle-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Digital7SegmentDisplay.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/DigitalDotDisplay.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/DigitalSubwayTicker.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/ExpletusSans-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/FjallaOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/FredokaOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/GeostarFill-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Iceberg-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Iceland-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Jura-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/KeaniaOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Larabie.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/LuckiestGuy-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Merysha-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/NixieOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Orbitron-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Orbitron-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Oxygen-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Oxygen-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/PassionOne-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Quantico-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Quantico-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Quicksand-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Quicksand-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/RammettoOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Rationale-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Righteous-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/RobotoMono-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/RobotoMono-Medium.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/RussoOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/ShareTech-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/ShareTechMono-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/SigmarOne-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Slackey-Regular.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/UbuntuMono-Bold.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/UbuntuMono-BoldItalic.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/Visitor.ttf");
    QFontDatabase::addApplicationFont(":/osdfonts/ZolanMonoOblique.ttf");
    } catch (const std::bad_alloc&) {
        // A malformed or partially packaged font must not prevent QOpenHD from
        // starting. Qt's Windows font backend can throw while parsing it.
        qCritical() << "A bundled font exhausted the Qt font parser; continuing with system fallbacks";
    } catch (const std::exception& error) {
        qCritical() << "Unable to load bundled fonts; continuing with system fallbacks:"
                    << error.what();
    }
}

static void setup_font_substitutions(){
#if defined(__windows__)
    const QString mono_fallback = "Roboto Mono";
    QFont::insertSubstitution("Fixedsys", mono_fallback);
    QFont::insertSubstitution("8514oem", mono_fallback);
    QFont::insertSubstitution("Terminal", mono_fallback);
    QFont::insertSubstitution("monospace", mono_fallback);
#endif
}

#if defined(__linux__) && !defined(__android__)
namespace {
std::atomic<bool> g_log_warnings_only{true};

struct LogRateLimiter {
    QElapsedTimer timer;
    QMutex mutex;
    QHash<QString, qint64> last_ms;
    const qint64 interval_ms = 1000;

    LogRateLimiter() { timer.start(); }

    bool should_log(const QString& msg) {
        QMutexLocker locker(&mutex);
        const qint64 now = timer.elapsed();
        auto it = last_ms.find(msg);
        if (it != last_ms.end() && (now - it.value()) < interval_ms) {
            return false;
        }
        last_ms[msg] = now;
        return true;
    }
};

LogRateLimiter& log_limiter() {
    static LogRateLimiter limiter{};
    return limiter;
}

void rate_limited_message_handler(QtMsgType type, const QMessageLogContext&,
                                  const QString& msg) {
    // Bounded telemetry diagnostics must survive the normal warnings-only
    // setting in the debug image; they contain counters, never raw payloads.
    const bool telemetry_diagnostic = type == QtInfoMsg &&
        (msg.startsWith("telemetry-receive-v1") || msg.startsWith("telemetry-model-v1"));
    if (!telemetry_diagnostic && g_log_warnings_only.load(std::memory_order_relaxed)) {
        if (type == QtDebugMsg || type == QtInfoMsg) {
            return;
        }
    }
    if (!log_limiter().should_log(msg)) {
        return;
    }
    SupportLogs::recordAppMessage(type, msg);
    const QByteArray local = msg.toLocal8Bit();
    switch (type) {
    case QtDebugMsg:
        std::fprintf(stderr, "DEBUG: %s\n", local.constData());
        break;
    case QtInfoMsg:
        std::fprintf(stderr, "INFO: %s\n", local.constData());
        break;
    case QtWarningMsg:
        std::fprintf(stderr, "WARN: %s\n", local.constData());
        break;
    case QtCriticalMsg:
        std::fprintf(stderr, "CRIT: %s\n", local.constData());
        break;
    case QtFatalMsg:
        std::fprintf(stderr, "FATAL: %s\n", local.constData());
        std::abort();
    }
}
} // namespace
#else
static QtMessageHandler previous_message_handler = nullptr;
static void support_message_handler(QtMsgType type, const QMessageLogContext& context,
                                    const QString& message)
{
    SupportLogs::recordAppMessage(type, message);
    if (previous_message_handler) {
        previous_message_handler(type, context, message);
    } else {
        const auto formatted = qFormatLogMessage(type, context, message).toLocal8Bit();
        std::fprintf(stderr, "%s\n", formatted.constData());
    }
}
#endif

// Write context properties for all platforms, e.g. such that we have boolean variable(s) accessible from .qml
static void write_platform_context_properties(QQmlApplicationEngine& engine){
#if defined(__android__)
    engine.rootContext()->setContextProperty("IsAndroid", QVariant(true));
#else
    engine.rootContext()->setContextProperty("IsAndroid", QVariant(false));
#endif

#if defined(__ios__)
    engine.rootContext()->setContextProperty("IsiOS", QVariant(true));
#else
    engine.rootContext()->setContextProperty("IsiOS", QVariant(false));
#endif

#if defined(__windows__)
    engine.rootContext()->setContextProperty("IsWindows", QVariant(true));
#else
    engine.rootContext()->setContextProperty("IsWindows", QVariant(false));
#endif

#if defined(__desktoplinux__)
    engine.rootContext()->setContextProperty("IsDesktopLinux", QVariant(true));
#else
    engine.rootContext()->setContextProperty("IsDesktopLinux", QVariant(false));
#endif

#if defined(__macos__)
    engine.rootContext()->setContextProperty("IsMac", QVariant(true));
#else
    engine.rootContext()->setContextProperty("IsMac", QVariant(false));
#endif

#if defined(__rasp_pi__)
    engine.rootContext()->setContextProperty("IsRaspPi", QVariant(true));
#else
    engine.rootContext()->setContextProperty("IsRaspPi", QVariant(false));
#endif

#if defined(__ios__) || defined(__android__)
    engine.rootContext()->setContextProperty("QOPENHD_IS_MOBILE", QVariant(true));
#else
    engine.rootContext()->setContextProperty("QOPENHD_IS_MOBILE", QVariant(false));
#endif
}

static void android_check_permissions(){
#if defined(__android__)
    const QVector<QString> permissions({"android.permission.INTERNET",
                                        "android.permission.WRITE_EXTERNAL_STORAGE",
                                        "android.permission.READ_EXTERNAL_STORAGE",
                                        "android.permission.ACCESS_NETWORK_STATE",
                                        "android.permission.ACCESS_FINE_LOCATION"});
    qDebug()<<"Android request permissions";
    for(const QString &permission : permissions) {
        auto result = QtAndroid::checkPermission(permission);
        if (result == QtAndroid::PermissionResult::Denied) {
            auto resultHash = QtAndroid::requestPermissionsSync(QStringList({permission}));
            if (resultHash[permission] == QtAndroid::PermissionResult::Denied) {
                LogMessagesModel::instanceGround().add_message_warn("QOpenHD","Android - missing permissions");
                return;
            }
        }
    }
#endif
}

/*static void debug_kms(){
    qDebug()<<"platform name:"<<QGuiApplication::platformName();
    if(QGuiApplication::platformName().contains("eglfs", Qt::CaseInsensitive)){
        int fd = 0;
        uint32_t crtc = 0;
        uint32_t connector = 0;
        bool useatomic = false;
        auto * pni = QGuiApplication::platformNativeInterface();
        QScreen *qScreen=QGuiApplication::primaryScreen();
        auto * drifd = pni->nativeResourceForIntegration("dri_fd");
        if (drifd)
            fd = static_cast<int>(reinterpret_cast<qintptr>(drifd));
        auto * crtcid = pni->nativeResourceForScreen("dri_crtcid", qScreen);
        if (crtcid)
            crtc = static_cast<uint32_t>(reinterpret_cast<qintptr>(crtcid));
        auto * connid = pni->nativeResourceForScreen("dri_connectorid", qScreen);
        if (connid)
            connector = static_cast<uint32_t>(reinterpret_cast<qintptr>(connid));
        auto * atomic = pni->nativeResourceForIntegration("dri_atomic_request");
        if (atomic){
            //auto * request = reinterpret_cast<drmModeAtomicReq*>(atomic);
            auto * request = atomic;
            if (request != nullptr)
                useatomic = true;
        }
        qDebug()<<QString("%1 Qt EGLFS/KMS Fd:%2 Crtc id:%3 Connector id:%4 Atomic: %5")
                        .arg("xx").arg(fd).arg(crtc).arg(connector).arg(useatomic);
    }else{
        qDebug()<<"No eglfs";
    }
}*/


int main(int argc, char *argv[]) {

#if defined(__linux__) && !defined(__android__)
    qInstallMessageHandler(rate_limited_message_handler);
#else
    previous_message_handler = qInstallMessageHandler(support_message_handler);
#endif

#if defined(__windows__) && !defined(QT_NO_DEBUG)
    QCoreApplication::setAttribute(Qt::AA_UseOpenGLES);
    attachConsole();
#elif defined(__windows__)
    QCoreApplication::setAttribute(Qt::AA_UseOpenGLES);
#endif

    QCoreApplication::setOrganizationName("OpenHD");
    QCoreApplication::setOrganizationDomain("openhd");
    QCoreApplication::setApplicationName("QOpenHD");
    const auto restoreError=SettingsBackup::applyPendingLocalSettings();
    if(!restoreError.isEmpty())qCritical()<<restoreError;
    {// Original screen resoluton before setting anything
        //QApplication a(argc, argv);
        const auto screen=QGuiApplication::primaryScreen();
        if(screen){
            const auto actual_size=screen->size();
            QRenderStats::instance().set_screen_width_height(actual_size.width(),actual_size.height());
        }
        // a is deleted again
    }
    
    QSettings settings;
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    const bool isAscentVrxPro = QFile::exists(QStringLiteral("/etc/openhd/ascent-vrx-pro"));
    if (isAscentVrxPro && !settings.contains(QStringLiteral("show_ground_battery"))) {
        settings.setValue(QStringLiteral("show_ground_battery"), true);
    }
#endif
#if defined(__linux__) && !defined(__android__)
    g_log_warnings_only.store(settings.value("log_warnings_only", true).toBool(),
                              std::memory_order_relaxed);
#endif
    qDebug()<<"Storing settings at ["<<settings.fileName()<<"]";
    // RPI and ROCK - disable font dpi. The user has to scale manually when using displays
    // (Big screens) according to its preferences. Auto scale is just bugged,
    // nothing more to say.
    if(QOpenHD::instance().is_platform_rpi() || QOpenHD::instance().is_platform_rock()){
        static constexpr auto TAG_QOPENHD_INITIAL_FONT_DPI_HAS_BEEN_SET="qopenhd_initial_font_dpi_has_been_set";
        if(!settings.value(TAG_QOPENHD_INITIAL_FONT_DPI_HAS_BEEN_SET,false).toBool()){
            qDebug()<<"RPI/ROCK: Disable font dpi by default with setting it to 100%";
            settings.setValue(TAG_QOPENHD_INITIAL_FONT_DPI_HAS_BEEN_SET,true);
            settings.setValue("screen_custom_font_dpi",100);
        }
    }
    if(QOpenHD::instance().is_platform_rock()){
        if(!settings.value("dev_rpi_use_external_omx_decode_service",true).toBool()){
            qDebug()<<"Disabling RPI decode!";
            settings.setValue("dev_rpi_use_external_omx_decode_service",false);
        }
        if(!settings.value("dev_always_use_generic_external_decode_service",false).toBool()){
            qDebug()<<"Enable rockchip HW decoding!";
            settings.setValue("dev_always_use_generic_external_decode_service",true);
        }
    }
    const int screen_custom_font_dpi = settings.value("screen_custom_font_dpi").toInt();
    if(screen_custom_font_dpi<0){
        // Disabled
        QCoreApplication::setAttribute(Qt::AA_DisableHighDpiScaling);
    }else if(screen_custom_font_dpi==0){
        // Enabled (whatever qt thinks it wanna do on auto). Works on android, on other devices, meh
         QCoreApplication::setAttribute(Qt::AA_EnableHighDpiScaling);
    }else{
        // Custom font dpi set by the user
        QCoreApplication::setAttribute(Qt::AA_DisableHighDpiScaling);
        const std::string font_dpi_s = std::to_string(screen_custom_font_dpi);
        qputenv("QT_FONT_DPI", QByteArray(font_dpi_s.c_str(), font_dpi_s.length()));
    }
    //QCoreApplication::setAttribute(Qt::AA_UseOpenGLES);
    //QCoreApplication::setAttribute(Qt::AA_DisableHighDpiScaling);
    const double global_scale = settings.value("global_scale", 1.0).toDouble();
    const std::string global_scale_s = std::to_string(global_scale);
    qputenv("QT_SCALE_FACTOR", QByteArray(global_scale_s.c_str(), global_scale_s.length()));

    // https://doc.qt.io/qt-6/qtquick-visualcanvas-scenegraph-renderer.html
    //qputenv("QSG_VISUALIZE", "overdraw");
    //qputenv("QSG_VISUALIZE", "batches");
    //qputenv("QSG_VISUALIZE", "changes");
    //QCoreApplication::setAttribute(Qt::AA_UseOpenGLES);
    //QLoggingCategory::setFilterRules("qt.scenegraph.*=true");
    //QLoggingCategory::setFilterRules("qt.scenegraph.time.*=true");
    //QLoggingCategory::setFilterRules("qt.scenegraph.general=true");
    //QLoggingCategory::setFilterRules("qt.scenegraph.time.texture=true");
    //QLoggingCategory::setFilterRules("qt.scenegraph.time.renderloop=true");
    //QLoggingCategory::setFilterRules("qt.scenegraph.time.*=true");
    //QLoggingCategory::setFilterRules("qt.qpa.eglfs.*=true");
    //QLoggingCategory::setFilterRules("qt.qpa.egl*=true");

#ifdef QOPENHD_ENABLE_NXP_VIDEO
    const bool earlyBootSplash = true;
#else
    const bool earlyBootSplash = QOpenHD::instance().is_platform_rpi() ||
                                 qEnvironmentVariableIntValue("QOPENHD_BOOT_ANIMATION") == 1;
#endif
#ifdef QOPENHD_ENABLE_NXP_VIDEO
    QQuickWindow::setDefaultAlphaBuffer(true);
    QSurfaceFormat nxpFormat;
    nxpFormat.setRenderableType(QSurfaceFormat::OpenGLES);
    nxpFormat.setVersion(2, 0);
    nxpFormat.setAlphaBufferSize(8);
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    if (isAscentVrxPro) {
        // The vendor EGL implementation must not select a reduced-color
        // config for the persistent boot movie / transparent HUD window.
        nxpFormat.setRedBufferSize(8);
        nxpFormat.setGreenBufferSize(8);
        nxpFormat.setBlueBufferSize(8);
    }
#endif
    QSurfaceFormat::setDefaultFormat(nxpFormat);
#endif
#ifdef QOPENHD_X86_KMS_AVAILABLE
    const bool x86Kms = X86Kms::prepare();
#else
    const bool x86Kms = false;
#endif
    if (earlyBootSplash || x86Kms) {
        // The startup window also hosts the HUD above the external video plane.
        // EGL's alpha format must be selected before this window is created.
        QQuickWindow::setDefaultAlphaBuffer(true);
    }
#if defined(__linux__) && !defined(__android__)
    if (earlyBootSplash && (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM") ||
                          qEnvironmentVariable("QT_QPA_PLATFORM").startsWith("eglfs"))) {
        // Keep Plymouth running throughout initialization before Qt claims DRM.
        QProcess plymouth;
        plymouth.start("/usr/bin/plymouth", {"quit", "--retain-splash"});
        if (!plymouth.waitForFinished(2000)) plymouth.kill();
    }
#endif
    QApplication app(argc, argv);
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("QOPENHD_X86_KMS", x86Kms);
#ifdef QOPENHD_ENABLE_NXP_VIDEO
    // The permanent startup window selects native Hantro movie playback before
    // the other models and platform context properties have been initialized.
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_NXP_VIDEO", true);
#endif
    if (earlyBootSplash) {
        // Create the permanent startup window before fonts and telemetry models.
        // Replacing this window later would clear the display a second time.
        engine.load(QUrl(QStringLiteral("qrc:/PiStartupWindow.qml")));
        if (engine.rootObjects().isEmpty()) return 1;
        auto window = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
        if (!window) return 1;
        QEventLoop firstFrame;
        QTimer timeout;
        timeout.setSingleShot(true);
        QObject::connect(window, &QQuickWindow::frameSwapped, &firstFrame, &QEventLoop::quit);
        QObject::connect(&timeout, &QTimer::timeout, &firstFrame, &QEventLoop::quit);
        timeout.start(5000);
        firstFrame.exec();
        qWarning() << "QOpenHD startup splash: early first frame";
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
        if (isAscentVrxPro) {
            qWarning() << "QOpenHD VRX Pro startup surface:" << window->format();
        }
#endif
    }


    // Load translation based on saved locale (requires an active Q(Core)Application on Qt5)
    QString localeStr = settings.value("locale", "en").toString();
    QOpenHD::instance().installTranslatorForLanguage(localeStr, &settings);
    {  // This includes dpi adjustment
        QScreen* screen=app.primaryScreen();
        if(screen){
            QRenderStats::instance().set_display_width_height(screen->size().width(),screen->size().height());
        }
    }
    QOpenHDVideoHelper::reset_qopenhd_switch_primary_secondary();

#if defined(__ios__)
    auto applePlatform = ApplePlatform::instance();
    applePlatform->disableScreenLock();
    applePlatform->registerNotifications();
#endif

    QOpenHD::instance().keep_screen_on(true);
    android_check_permissions();
    load_fonts();
    setup_font_substitutions();

    qmlRegisterType<SpeedLadder>("OpenHD", 1, 0, "SpeedLadder");
    qmlRegisterType<AltitudeLadder>("OpenHD", 1, 0, "AltitudeLadder");
    qmlRegisterType<HeadingLadder>("OpenHD", 1, 0, "HeadingLadder");
    qmlRegisterType<HorizonLadder>("OpenHD", 1, 0, "HorizonLadder");
    qmlRegisterType<FlightPathVector>("OpenHD", 1, 0, "FlightPathVector");
    qmlRegisterType<AoaGauge>("OpenHD", 1, 0, "AoaGauge");


    qmlRegisterUncreatableType<QmlObjectListModel>("OpenHD", 1, 0, "QmlObjectListModel", "Reference only");

    OfflineMapTileProvider offlineMapTiles;
    OfflineMapBuilder offlineMapBuilder;
    FleetControlLte fleetControlLte;
    SupportLogs supportLogs(fleetControlLte);
    engine.rootContext()->setContextProperty("_qopenhd", &QOpenHD::instance());
    engine.rootContext()->setContextProperty("_offlineMapTiles", &offlineMapTiles);
    engine.rootContext()->setContextProperty("_offlineMapBuilder", &offlineMapBuilder);
    engine.rootContext()->setContextProperty("_fleetControlLte", &fleetControlLte);
    engine.rootContext()->setContextProperty("_supportLogs", &supportLogs);
    QOpenHD::instance().setEngine(&engine);
    write_platform_context_properties(engine);

    // Regster all the QT Mavlink system model(s)
    // it is a common practice for QT to prefix models from c++ with an underscore
    // Needs to be registered first, otherwise we can have threading issue(s)
    engine.rootContext()->setContextProperty("_messageBoxInstance", &WorkaroundMessageBox::instance());
    engine.rootContext()->setContextProperty("_restartqopenhdmessagebox", &RestartQOpenHDMessageBox::instance());
    engine.rootContext()->setContextProperty("_mouseHelper", &MouseHelper::instance());

    engine.rootContext()->setContextProperty("_qrenderstats", &QRenderStats::instance());

    //engine.rootContext()->setContextProperty("_ohdlogMessagesModel", &LogMessagesModel::instanceOHD());
    //engine.rootContext()->setContextProperty("_fclogMessagesModel", &LogMessagesModel::instanceFC());
    engine.rootContext()->setContextProperty("_logGround", &LogMessagesModel::instanceGround());
    engine.rootContext()->setContextProperty("_logOpenhdAir", &LogMessagesModel::instanceOHDAir());
    engine.rootContext()->setContextProperty("_logFC", &LogMessagesModel::instanceFC());
    engine.rootContext()->setContextProperty("_hudLogMessagesModel", &HUDLogMessagesModel::instance());

    // Telemetry - first all the models
    engine.rootContext()->setContextProperty("_airCameraSettingsModel", &MavlinkSettingsModel::instanceAirCamera());
    engine.rootContext()->setContextProperty("_airCameraSettingsModel2", &MavlinkSettingsModel::instanceAirCamera2());
    engine.rootContext()->setContextProperty("_ohdSystemAirSettingsModel", &MavlinkSettingsModel::instanceAir());
    engine.rootContext()->setContextProperty("_ohdSystemGroundSettings", &MavlinkSettingsModel::instanceGround());
    SettingsBackup settingsBackup({
        {"ground",QObject::tr("Ground"),&MavlinkSettingsModel::instanceGround()},
        {"air",QObject::tr("Air"),&MavlinkSettingsModel::instanceAir()},
        {"camera1",QObject::tr("Camera 1"),&MavlinkSettingsModel::instanceAirCamera()},
        {"camera2",QObject::tr("Camera 2"),&MavlinkSettingsModel::instanceAirCamera2()}});
    settingsBackup.setGuard([](bool restoring) -> QString {
        if(UiSimulator::isActive() || QOpenHD::instance().debugMenuPreview())return QObject::tr("Stop simulation or preview before using Backup & Restore.");
        if(restoring && FCMavlinkSystem::instance().armed())return QObject::tr("Disarm before restoring settings.");
        return {};
    });
    settingsBackup.setIdentityProvider([](QString id)->QVariantMap {
        if(id=="qopenhd") {
            QString family="desktop";
            if(QOpenHD::instance().is_platform_rpi())family="raspberry-pi";
            else if(QOpenHD::instance().is_platform_rock())family="rockchip";
            else if(QOpenHD::instance().is_platform_nxp())family="nxp";
            QVariantMap local{{"os",QSysInfo::kernelType()},{"architecture",QSysInfo::currentCpuArchitecture()},{"family",family}};
            QFile deviceTree(QStringLiteral("/proc/device-tree/model"));
            if(deviceTree.open(QIODevice::ReadOnly))local.insert("board",QString::fromUtf8(deviceTree.readAll()).remove(QChar(0)).trimmed());
            if(family!="desktop"&&!local.contains("board"))return {};
            return local;
        }
        auto& system=id=="ground"?AOHDSystem::instanceGround():AOHDSystem::instanceAir();
        if(!system.is_alive()||system.ohd_platform_type()<=0)return {};
        QVariantMap identity{{"platformId",system.ohd_platform_type()},{"name",system.ohd_platform_type_as_string()}};
        if(id.startsWith("camera"))identity.insert("cameraType",CameraStreamModel::instance(id=="camera2"?1:0).camera_type());
        else {
            auto& model=id=="ground"?MavlinkSettingsModel::instanceGround():MavlinkSettingsModel::instanceAir();
            QVariantList radios;
            for(int i=0;i<4;i++){
                const auto key="CARD_TYPE_"+QString::number(i),legacy="WIFI_CARD"+QString::number(i);
                if(model.param_int_exists(key))radios.append(model.get_cached_int(key));
                else if(model.param_int_exists(legacy))radios.append(model.get_cached_int(legacy));
            }
            if(!radios.isEmpty())identity.insert("radioTypes",radios);
        }
        return identity;
    });
    engine.rootContext()->setContextProperty("_settingsBackup", &settingsBackup);

    engine.rootContext()->setContextProperty("_wbLinkSettingsHelper", &WBLinkSettingsHelper::instance());
    engine.rootContext()->setContextProperty("_frequencyHelper", &FrequencyHelper::instance());
    engine.rootContext()->setContextProperty("_pollutionHelper", &PollutionHelper::instance());
    engine.rootContext()->setContextProperty("_mlrsController", &MLRSController::instance());
    engine.rootContext()->setContextProperty("_fcMavlinkSystem", &FCMavlinkSystem::instance());
    auto& hudMessages = HUDLogMessagesModel::instance();
    QObject::connect(&FCMavlinkSystem::instance(), &FCMavlinkSystem::armed_changed,
                     &hudMessages, [&hudMessages](bool armed) {
                         if (armed)
                             hudMessages.clearArmingWarnings();
                     });
    engine.rootContext()->setContextProperty("_fcMavlinkAction", &FCAction::instance());
    engine.rootContext()->setContextProperty("_fcMavlinkMissionItemsModel", &FCMavlinkMissionItemsModel::instance());
    engine.rootContext()->setContextProperty("_fcMavlinkMissionHandler", &FCMissionHandler::instance());
    engine.rootContext()->setContextProperty("_rcchannelsmodelground", &RCChannelsModel::instanceGround());
    engine.rootContext()->setContextProperty("_rcchannelsmodelfc", &RCChannelsModel::instanceFC());
    engine.rootContext()->setContextProperty("_joystickInputModel", &RCChannelsModel::instanceJoystick());
    engine.rootContext()->setContextProperty("_ohdSystemAir", &AOHDSystem::instanceAir());
    engine.rootContext()->setContextProperty("_ohdSystemGround", &AOHDSystem::instanceGround());
    engine.rootContext()->setContextProperty("_cameraStreamModelPrimary", &CameraStreamModel::instance(0));
    engine.rootContext()->setContextProperty("_cameraStreamModelSecondary", &CameraStreamModel::instance(1));
    engine.rootContext()->setContextProperty("_ohdAction", &OHDAction::instance());
    engine.rootContext()->setContextProperty("_wifi_card_gnd0", &WiFiCard::instance_gnd(0));
    engine.rootContext()->setContextProperty("_wifi_card_gnd1", &WiFiCard::instance_gnd(1));
    engine.rootContext()->setContextProperty("_wifi_card_gnd2", &WiFiCard::instance_gnd(2));
    engine.rootContext()->setContextProperty("_wifi_card_gnd3", &WiFiCard::instance_gnd(3));
    engine.rootContext()->setContextProperty("_wifi_card_air", &WiFiCard::instance_air());
    engine.rootContext()->setContextProperty("_mavlinkMessageStatsModel", &MavlinkMessageStatsModel::instance());
    auto adsbVehicleManager = ADSBVehicleManager::instance();
    engine.rootContext()->setContextProperty("AdsbVehicleManager", adsbVehicleManager);
    adsbVehicleManager->onStarted();
    // video - a bit special
    engine.rootContext()->setContextProperty("_decodingStatistics",&DecodingStatistcs::instance());

    // And then the main part
    engine.rootContext()->setContextProperty("_mavlinkTelemetry", &MavlinkTelemetry::instance());

// Platform - dependend video begin -----------------------------------------------------------------
#ifdef QOPENHD_ENABLE_GSTREAMER_QMLGLSINK
    init_gstreamer(argc,argv);
    // NEEDED !! For QMLqlsink to work !!
    init_qmlglsink_and_log();
#endif //QOPENHD_ENABLE_GSTREAMER_QMLGLSINK

#ifdef QOPENHD_ENABLE_GSTREAMER_QMLGLSINK
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_GSTREAMER_QMLGLSINK", QVariant(true));
#ifdef QOPENHD_ENABLE_QT_AUDIO
    if (QOpenHD::instance().is_android()) {
        engine.rootContext()->setContextProperty("_audioControl", &QtAudioPlayer::instance());
        QtAudioPlayer::instance().refreshDevices();
    } else
#endif
    {
        engine.rootContext()->setContextProperty("_audioControl", &GstRtpAudioPlayer::instance());
        GstRtpAudioPlayer::instance().refreshDevices();
    }
#ifdef QOPENHD_GSTREAMER_PRIMARY_VIDEO
    engine.rootContext()->setContextProperty("_primary_video_gstreamer_qml", &GstQmlGlSinkStream::instancePrimary());
#endif
#ifdef QOPENHD_GSTREAMER_SECONDARY_VIDEO
    engine.rootContext()->setContextProperty("_secondary_video_gstreamer_qml", &GstQmlGlSinkStream::instanceSecondary());
#endif
#else
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_GSTREAMER_QMLGLSINK", QVariant(false));
#ifdef QOPENHD_ENABLE_QT_AUDIO
    engine.rootContext()->setContextProperty("_audioControl", &QtAudioPlayer::instance());
    QtAudioPlayer::instance().refreshDevices();
#endif
#endif
    engine.rootContext()->setContextProperty("QOPENHD_AUDIO_PLAYBACK_AVAILABLE", QVariant(
#if defined(QOPENHD_ENABLE_GSTREAMER_QMLGLSINK) || defined(QOPENHD_ENABLE_QT_AUDIO)
        true
#else
        false
#endif
    ));
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_NXP_VIDEO", QVariant(
#ifdef QOPENHD_ENABLE_NXP_VIDEO
        true
#else
        false
#endif
    ));
#ifdef QOPENHD_ENABLE_MAC_VIDEO
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_MAC_VIDEO", true);
    engine.rootContext()->setContextProperty("_macVideoPrimary", new MacVideoStream(true, &engine));
    engine.rootContext()->setContextProperty("_macVideoSecondary", new MacVideoStream(false, &engine));
#else
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_MAC_VIDEO", false);
#endif
#ifdef QOPENHD_ENABLE_VIDEO_VIA_AVCODEC
    // QT doesn't have the define(s) from c++
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_VIDEO_VIA_AVCODEC", QVariant(true));
    qmlRegisterType<QSGVideoTextureItem>("OpenHD", 1, 0, "QSGVideoTextureItem");
#else
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_VIDEO_VIA_AVCODEC", QVariant(false));
#endif
#ifdef HAVE_MMAL
    engine.rootContext()->setContextProperty("QOPENHD_HAVE_MMAL", QVariant(true));
#else
    engine.rootContext()->setContextProperty("QOPENHD_HAVE_MMAL", QVariant(false));
#endif
#ifdef QOPENHD_ENABLE_VIDEO_VIA_ANDROID
    engine.rootContext()->setContextProperty("QOPENHD_ENABLE_VIDEO_VIA_ANDROID", QVariant(true));
    qmlRegisterType<QSurfaceTexture>("OpenHD", 1, 0, "SurfaceTexture");
    // Create a player
    QAndroidMediaPlayer player;
    QAndroidSecondaryMediaPlayer secondaryPlayer;
    for (int camera = 0; camera < 2; ++camera) {
        auto& stream = CameraStreamModel::instance(camera);
        QObject::connect(&stream, &CameraStreamModel::decoderCodecChanged,
                         &player, &QAndroidMediaPlayer::refreshStreamCodec, Qt::QueuedConnection);
        QObject::connect(&stream, &CameraStreamModel::decoderCodecChanged,
                         &secondaryPlayer, &QAndroidSecondaryMediaPlayer::refreshStreamCodec, Qt::QueuedConnection);
    }
    engine.rootContext()->setContextProperty("_mediaPlayer", &player);
    engine.rootContext()->setContextProperty("_secondaryMediaPlayer", &secondaryPlayer);
#else
     engine.rootContext()->setContextProperty("QOPENHD_ENABLE_VIDEO_VIA_ANDROID", QVariant(false));
#endif
    platform_start_audio_streaming_if_enabled();
    auto& announcements = AudioAnnouncements::instance();
    engine.rootContext()->setContextProperty("_audioAnnouncements", &announcements);
    QObject::connect(&HUDLogMessagesModel::instance(), &HUDLogMessagesModel::signalAddLogMessage,
                     &announcements, &AudioAnnouncements::openhdMessage);
    for (auto* log : {&LogMessagesModel::instanceGround(), &LogMessagesModel::instanceOHDAir(), &LogMessagesModel::instanceFC()})
        QObject::connect(log, &LogMessagesModel::signalAddLogMessage, &announcements,
                         [&announcements, log](QString, QString text, quint8 severity) {
                             if (log == &LogMessagesModel::instanceFC()) announcements.message(severity, text);
                             else announcements.openhdMessage(severity, text);
                         });
    announcements.start(QOpenHD::instance().is_windows() || QOpenHD::instance().is_android());
// Platform - dependend video end  -----------------------------------------------------------------

    // This allows to use the defines as strings in qml
    engine.rootContext()->setContextProperty("QOPENHD_GIT_VERSION",
#ifdef QOPENHD_GIT_VERSION
        QVariant(QOPENHD_GIT_VERSION)
#else
        QVariant("unknown")
#endif
    );
    engine.rootContext()->setContextProperty("QOPENHD_GIT_COMMIT_HASH",
#ifdef QOPENHD_GIT_COMMIT_HASH
        QVariant(QOPENHD_GIT_COMMIT_HASH)
#else
        QVariant("unknown")
#endif
     );

    engine.rootContext()->setContextProperty("QOPENHD_GPS_PREVIEW", app.arguments().contains("--gps-preview"));
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    engine.rootContext()->setContextProperty("_vrxRecordKey", isAscentVrxPro);
    GroundOsdRecorder groundOsdRecorder;
    engine.rootContext()->setContextProperty("_groundOsdRecorder", &groundOsdRecorder);
#else
    engine.rootContext()->setContextProperty("_groundOsdRecorder", static_cast<QObject*>(nullptr));
#endif
    UiSimulator::instance().install(engine.rootContext());
    //engine.load(QUrl(QLatin1String("qrc:/main.qml")));
    //const QUrl url("qrc:/qt/qml/hello/qml/main.qml");
    //const QUrl url(QStringLiteral("qrc:/qt/qml/main.qml"));
    //const QUrl url(QStringLiteral("qrc:/qml/main.qml"));
    const QUrl url(QStringLiteral("qrc:/main.qml"));
    if (earlyBootSplash) {
        if (!QMetaObject::invokeMethod(engine.rootObjects().first(), "loadFlightUi")) return 1;
    } else {
        engine.load(url);
    }
    if (!engine.rootObjects().isEmpty())
        MouseHelper::instance().attach_hud_cursor(qobject_cast<QQuickWindow*>(engine.rootObjects().first()));
#ifdef Q_OS_WIN
    // Qt's requestActivate alone can run before the native window is exposed.
    // Present it after exposure, and activate the native window once at startup.
    if (!engine.rootObjects().isEmpty()) {
        if (auto* window = qobject_cast<QQuickWindow*>(engine.rootObjects().first())) {
            if (window->visibility() != QWindow::FullScreen && window->visibility() != QWindow::Maximized)
                window->showNormal();
            else window->show();
            auto* activation = new QTimer(window);
            activation->setInterval(50);
            QObject::connect(activation, &QTimer::timeout, window, [window, activation, attempts = 0]() mutable {
                if (++attempts > 40) { activation->deleteLater(); return; }
                if (!window->isExposed()) return;
                activation->stop();
                window->raise();
                window->requestActivate();
                const HWND hwnd = reinterpret_cast<HWND>(window->winId());
                if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
                if (GetForegroundWindow() != hwnd && !SetForegroundWindow(hwnd)) {
                    const DWORD foregroundThread = GetWindowThreadProcessId(GetForegroundWindow(), nullptr);
                    const DWORD currentThread = GetCurrentThreadId();
                    const bool attached = foregroundThread && foregroundThread != currentThread
                        && AttachThreadInput(currentThread, foregroundThread, TRUE);
                    BringWindowToTop(hwnd);
                    SetForegroundWindow(hwnd);
                    SetActiveWindow(hwnd);
                    SetFocus(hwnd);
                    if (attached) AttachThreadInput(currentThread, foregroundThread, FALSE);
                }
                qInfo() << "Windows startup foreground:" << (GetForegroundWindow() == hwnd);
                activation->deleteLater();
            });
            activation->start();
        }
    }
#endif
    //engine.loadFromModule("QOpenHD", "qrc:/main.qml");
    //engine.loadFromModule("QOpenHDApp","qrc:/main.qml");
    //engine.load("qml/main.qml");
    //engine.loadFromModule("QOpenHD", "MainX");

#if defined(__android__)
    QtAndroid::hideSplashScreen();
#endif

    qDebug() << "QML loaded";
#ifdef QOPENHD_ENABLE_NXP_VIDEO
    if (engine.rootObjects().isEmpty()) return 1;
    auto nxpWindow = qobject_cast<QQuickWindow*>(engine.rootObjects().first());
    if (!nxpWindow) return 1;
#ifdef QOPENHD_ENABLE_ROCKCHIP_VIDEO
    groundOsdRecorder.setWindow(nxpWindow);
    NxpVideoController nxpVideo(nxpWindow, &groundOsdRecorder);
#else
    NxpVideoController nxpVideo(nxpWindow);
#endif
#endif
    // Now we start mavlink for the first time
    MavlinkTelemetry::instance().start();

    QRenderStats::instance().register_to_root_window(engine);
    //debug_kms();
    LogMessagesModel::instanceGround().addLogMessage("QOpenHD","running");
    const int retval = app.exec();
    // Terminating needs a bit of special care due to the singleton usage and threads
    qDebug()<<"Terminating";
    MavlinkTelemetry::instance().terminate();
    announcements.shutdown();
    platform_audio_terminate();
    return retval;
}

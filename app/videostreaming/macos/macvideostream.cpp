#include "macvideostream.h"

#include "QOpenHDVideoHelper.hpp"
#include "decodingstatistcs.h"
#include "nalu/NALU.hpp"
#include "rtp/ParseRTP.h"

#include <QAbstractVideoBuffer>
#include <QPointer>
#include <QTimer>
#include <QUdpSocket>
#include <QVideoSink>
#include <QtEndian>

#include <VideoToolbox/VideoToolbox.h>

#include <array>
#include <atomic>
#include <chrono>
#include <cstring>
#include <mutex>
#include <optional>
#include <thread>
#include <utility>

namespace {
using VideoClock = std::chrono::steady_clock;

struct DecodedFrame {
    QVideoFrame frame;
    VideoClock::time_point firstPacket;
    VideoClock::time_point decodeStarted;
    VideoClock::time_point decodeFinished;
    bool hardware = false;
};

class PixelBuffer final : public QAbstractVideoBuffer
{
public:
    explicit PixelBuffer(CVPixelBufferRef buffer) : m_buffer(CVPixelBufferRetain(buffer)) {}
    ~PixelBuffer() override { CVPixelBufferRelease(m_buffer); }

    QVideoFrameFormat format() const override
    {
        QVideoFrameFormat result(QSize(CVPixelBufferGetWidth(m_buffer),
                                       CVPixelBufferGetHeight(m_buffer)),
                                 QVideoFrameFormat::Format_NV12);
        result.setColorRange(QVideoFrameFormat::ColorRange_Video);
        const auto matrix = CVBufferCopyAttachment(m_buffer, kCVImageBufferYCbCrMatrixKey, nullptr);
        if (matrix) {
            if (CFEqual(matrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2))
                result.setColorSpace(QVideoFrameFormat::ColorSpace_BT709);
            else if (CFEqual(matrix, kCVImageBufferYCbCrMatrix_ITU_R_601_4))
                result.setColorSpace(QVideoFrameFormat::ColorSpace_BT601);
            else if (CFEqual(matrix, kCVImageBufferYCbCrMatrix_ITU_R_2020))
                result.setColorSpace(QVideoFrameFormat::ColorSpace_BT2020);
            CFRelease(matrix);
        }
        return result;
    }

    MapData map(QVideoFrame::MapMode mode) override
    {
        if (mode != QVideoFrame::ReadOnly ||
            CVPixelBufferLockBaseAddress(m_buffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess)
            return {};

        MapData mapped;
        mapped.planeCount = 2;
        for (size_t plane = 0; plane < 2; ++plane) {
            mapped.data[plane] = static_cast<uchar*>(CVPixelBufferGetBaseAddressOfPlane(m_buffer, plane));
            mapped.bytesPerLine[plane] = CVPixelBufferGetBytesPerRowOfPlane(m_buffer, plane);
            mapped.dataSize[plane] = mapped.bytesPerLine[plane] *
                                     CVPixelBufferGetHeightOfPlane(m_buffer, plane);
        }
        return mapped;
    }

    void unmap() override { CVPixelBufferUnlockBaseAddress(m_buffer, kCVPixelBufferLock_ReadOnly); }

private:
    CVPixelBufferRef m_buffer;
};

class RtpVideoDecoder
{
public:
    RtpVideoDecoder(bool hevc, bool forceSoftware, std::function<void(DecodedFrame)> frameReady)
        : m_hevc(hevc), m_forceSoftware(forceSoftware), m_frameReady(std::move(frameReady))
    {
        resetParser();
    }
    ~RtpVideoDecoder() { closeSession(); }

    void receive(const uint8_t* bytes, size_t size)
    {
        if (size <= sizeof(rtp_header_t) + (m_hevc ? 2 : 1))
            return;
        rtp_header_t header;
        std::memcpy(&header, bytes, sizeof(header));
        // OpenHD uses the fixed RTP header and dynamic payload type 96.
        if (header.version != 2 || header.padding || header.extension || header.cc ||
            header.payload != RTP_PAYLOAD_TYPE_GENERIC)
            return;

        const auto now = VideoClock::now();
        if (m_source != header.getSources() || now - m_lastPacket > std::chrono::seconds(2)) {
            if (m_source) {
                closeSession();
                m_parameterSets = {};
                resetParser();
            }
            m_source = header.getSources();
            m_lastSequence.reset();
            m_timestamp.reset();
        }
        m_lastPacket = now;

        const auto sequence = header.getSequence();
        const auto timestamp = header.getTimestamp();
        if (m_lastSequence && static_cast<int16_t>(sequence - *m_lastSequence) <= 0)
            return;
        const bool gap = m_lastSequence && sequence != static_cast<uint16_t>(*m_lastSequence + 1);
        m_lastSequence = sequence;

        if (m_timestamp != timestamp) {
            // Some senders roll over the timestamp without setting the marker.
            m_damaged |= gap;
            finishAccessUnit();
            m_timestamp = timestamp;
            m_firstPacket = now;
        }
        if (gap) {
            m_damaged = true;
            m_waitForKeyframe = true;
        }

        if (m_hevc)
            m_parser->parseRTPH265toNALU(bytes, size);
        else
            m_parser->parseRTPH264toNALU(bytes, size);
        if (header.marker)
            finishAccessUnit();
    }

private:
    void resetParser()
    {
        m_parser = std::make_unique<RTPDecoder>(
            [this](auto, const uint8_t* bytes, int size) { appendNal(bytes, size); }, false);
        m_accessUnit.clear();
        m_hasPicture = m_keyframe = m_damaged = false;
    }

    void appendNal(const uint8_t* bytes, int size)
    {
        if (size < (m_hevc ? 6 : 5))
            return;
        const NALU nal(bytes, size, m_hevc);
        const auto* payload = reinterpret_cast<const char*>(nal.getDataWithoutPrefix());
        const auto length = nal.getDataSizeWithoutPrefix();
        int parameter = -1;
        if (m_hevc && nal.isVPS())
            parameter = 0;
        else if (nal.isSPS())
            parameter = m_hevc ? 1 : 0;
        else if (nal.isPPS())
            parameter = m_hevc ? 2 : 1;

        if (parameter >= 0) {
            const QByteArray value(payload, length);
            if (value != m_parameterSets[parameter]) {
                closeSession();
                m_parameterSets[parameter] = value;
            }
            return;
        }

        const int type = nal.get_nal_unit_type();
        const bool picture = m_hevc ? type < 32 : type >= 1 && type <= 5;
        if (!picture || m_damaged)
            return;
        constexpr qsizetype maxAccessUnitSize = 4 * 1024 * 1024;
        if (m_accessUnit.size() + 4 + length > maxAccessUnitSize) {
            m_damaged = true;
            m_waitForKeyframe = true;
            return;
        }

        const auto lengthInNetworkOrder = qToBigEndian(static_cast<quint32>(length));
        m_accessUnit.append(reinterpret_cast<const char*>(&lengthInNetworkOrder), 4);
        m_accessUnit.append(payload, length);
        m_hasPicture = true;
        // HEVC IRAP includes CRA as well as IDR.
        m_keyframe |= m_hevc ? (type >= 16 && type <= 23) : type == 5;
    }

    void finishAccessUnit()
    {
        if (m_hasPicture && !m_damaged && (!m_waitForKeyframe || m_keyframe) && ensureSession()) {
            if (decode())
                m_waitForKeyframe = false;
            else
                closeSession();
        }
        m_accessUnit.resize(0);
        m_hasPicture = m_keyframe = m_damaged = false;
    }

    bool ensureSession()
    {
        if (m_session)
            return true;
        const size_t count = m_hevc ? 3 : 2;
        std::array<const uint8_t*, 3> parameters{};
        std::array<size_t, 3> lengths{};
        for (size_t i = 0; i < count; ++i) {
            if (m_parameterSets[i].isEmpty())
                return false;
            parameters[i] = reinterpret_cast<const uint8_t*>(m_parameterSets[i].constData());
            lengths[i] = m_parameterSets[i].size();
        }

        OSStatus status = m_hevc
            ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(kCFAllocatorDefault, count,
                  parameters.data(), lengths.data(), 4, nullptr, &m_format)
            : CMVideoFormatDescriptionCreateFromH264ParameterSets(kCFAllocatorDefault, count,
                  parameters.data(), lengths.data(), 4, &m_format);
        if (status != noErr)
            return false;

        const int32_t pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange;
        const auto pixelNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &pixelFormat);
        const void* key = kCVPixelBufferPixelFormatTypeKey;
        const void* value = pixelNumber;
        const auto attributes = CFDictionaryCreate(kCFAllocatorDefault, &key, &value, 1,
                                  &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        const VTDecompressionOutputCallbackRecord callback{outputFrame, this};
        const void* decoderKey = kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder;
        const void* decoderValue = m_forceSoftware ? kCFBooleanFalse : kCFBooleanTrue;
        const auto decoderSpec = CFDictionaryCreate(kCFAllocatorDefault, &decoderKey, &decoderValue,
            1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        status = VTDecompressionSessionCreate(kCFAllocatorDefault, m_format, decoderSpec, attributes,
                                              &callback, &m_session);
        CFRelease(decoderSpec);
        CFRelease(attributes);
        CFRelease(pixelNumber);
        if (status != noErr) {
            qWarning() << "VideoToolbox could not start the decoder:" << status;
            closeSession();
            return false;
        }
        VTSessionSetProperty(m_session, kVTDecompressionPropertyKey_RealTime, kCFBooleanTrue);
        CFTypeRef hardware = nullptr;
        VTSessionCopyProperty(m_session, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder,
                              kCFAllocatorDefault, &hardware);
        m_hardware = hardware && CFEqual(hardware, kCFBooleanTrue);
        if (hardware)
            CFRelease(hardware);
        return true;
    }

    void closeSession()
    {
        if (m_session) {
            VTDecompressionSessionInvalidate(m_session);
            CFRelease(std::exchange(m_session, nullptr));
        }
        if (m_format)
            CFRelease(std::exchange(m_format, nullptr));
        m_waitForKeyframe = true;
    }

    bool decode()
    {
        const size_t length = m_accessUnit.size();
        // Share the compressed bytes with CoreMedia. QByteArray detaches if
        // the decoder still retains the previous sample when a packet arrives.
        auto* data = new QByteArray(m_accessUnit);
        CMBlockBufferCustomBlockSource source{};
        source.version = kCMBlockBufferCustomBlockSourceVersion;
        source.refCon = data;
        source.FreeBlock = [](void* context, void*, size_t) {
            delete static_cast<QByteArray*>(context);
        };
        CMBlockBufferRef block = nullptr;
        OSStatus status = CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault,
            const_cast<char*>(data->constData()), length, nullptr, &source, 0, length, 0, &block);
        if (status != noErr) {
            delete data;
            return false;
        }

        CMSampleBufferRef sample = nullptr;
        status = CMSampleBufferCreateReady(kCFAllocatorDefault, block, m_format, 1,
                                           0, nullptr, 1, &length, &sample);
        CFRelease(block);
        if (status != noErr)
            return false;

        // Omit asynchronous and temporal-processing flags. Finish this
        // access unit before pulling further packets, with no decoder queue.
        m_decodeStarted = VideoClock::now();
        status = VTDecompressionSessionDecodeFrame(m_session, sample, 0, nullptr, nullptr);
        CFRelease(sample);
        return status == noErr;
    }

    static void outputFrame(void* context, void*, OSStatus status, VTDecodeInfoFlags,
                            CVImageBufferRef image, CMTime, CMTime)
    {
        if (status != noErr || !image ||
            CVPixelBufferGetPixelFormatType(image) != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
            return;
        auto& self = *static_cast<RtpVideoDecoder*>(context);
        self.m_frameReady({QVideoFrame(std::make_unique<PixelBuffer>(image)),
                           self.m_firstPacket, self.m_decodeStarted, VideoClock::now(), self.m_hardware});
    }

    bool m_hevc;
    bool m_forceSoftware;
    std::function<void(DecodedFrame)> m_frameReady;
    std::unique_ptr<RTPDecoder> m_parser;
    std::optional<uint32_t> m_source;
    std::optional<uint16_t> m_lastSequence;
    std::optional<uint32_t> m_timestamp;
    VideoClock::time_point m_lastPacket;
    VideoClock::time_point m_firstPacket;
    VideoClock::time_point m_decodeStarted;
    bool m_hardware = false;
    std::array<QByteArray, 3> m_parameterSets;
    QByteArray m_accessUnit;
    VTDecompressionSessionRef m_session = nullptr;
    CMVideoFormatDescriptionRef m_format = nullptr;
    bool m_hasPicture = false;
    bool m_keyframe = false;
    bool m_damaged = false;
    bool m_waitForKeyframe = true;
};
} // namespace

class MacVideoStream::Private
{
public:
    Private(MacVideoStream& owner, bool primary) : m_owner(owner), m_primary(primary)
    {
        m_refresh.setInterval(500);
        QObject::connect(&m_refresh, &QTimer::timeout, &m_owner, [this] { refresh(); });
        m_signalTimeout.setSingleShot(true);
        m_signalTimeout.setInterval(2000);
        QObject::connect(&m_signalTimeout, &QTimer::timeout, &m_owner, [this] { clearVideo(); });
    }

    ~Private() { stop(); }

    void setSink(QVideoSink* sink)
    {
        if (m_sink == sink)
            return;
        QObject::disconnect(m_sinkDestroyed);
        stop();
        m_sink = sink;
        if (sink) {
            m_sinkDestroyed = QObject::connect(sink, &QObject::destroyed, &m_owner, [this] { stop(); });
            m_refresh.start();
            refresh();
        }
    }

private:
    void refresh()
    {
        const auto options = QOpenHDVideoHelper::read_generic_from_settings();
        if (m_primary && options.dev_disable_primary_video) {
            stopWorker();
            return;
        }
        auto config = QOpenHDVideoHelper::read_from_settingsXX(
            m_primary != options.qopenhd_switch_primary_secondary);
        if (m_running && m_config == config)
            return;
        stopWorker();
        if (config.udp_rtp_input_port <= 0 || config.udp_rtp_input_port > 65535 ||
            config.video_codec == QOpenHDVideoHelper::VideoCodecMJPEG)
            return;
        m_config = config;
        m_running = true;
        m_worker = std::thread([this, config] { receive(config); });
    }

    void stop()
    {
        m_refresh.stop();
        stopWorker();
    }

    void stopWorker()
    {
        m_running = false;
        if (m_worker.joinable())
            m_worker.join();
        {
            std::lock_guard lock(m_frameMutex);
            m_latest = {};
        }
        clearVideo();
    }

    void clearVideo()
    {
        m_signalTimeout.stop();
        if (m_sink)
            m_sink->setVideoFrame({});
        if (!m_primary)
            DecodingStatistcs::instance().set_secondary_video_active(false);
    }

    void receive(const QOpenHDVideoHelper::VideoStreamConfigXX& config)
    {
        QUdpSocket socket;
        // The default stream can arrive from a ground station on any interface.
        const QHostAddress address = config.udp_rtp_input_ip_address ==
                QOpenHDVideoHelper::kDefault_udp_rtp_input_ip_address
            ? QHostAddress::AnyIPv4
            : QHostAddress(QString::fromStdString(config.udp_rtp_input_ip_address));
        if (address.protocol() != QAbstractSocket::IPv4Protocol ||
            !socket.bind(address, static_cast<quint16>(config.udp_rtp_input_port))) {
            qWarning() << "Could not bind OpenHD video UDP port" << config.udp_rtp_input_port
                       << socket.errorString();
            m_running = false;
            return;
        }
        socket.setSocketOption(QAbstractSocket::ReceiveBufferSizeSocketOption, 256 * 1024);
        qInfo() << "macOS video listening on UDP port" << config.udp_rtp_input_port;
        RtpVideoDecoder decoder(config.video_codec == QOpenHDVideoHelper::VideoCodecH265,
                                config.enable_software_video_decoder,
                                [this](DecodedFrame frame) { queueFrame(std::move(frame)); });
        std::array<uint8_t, 65536> packet;
        while (m_running) {
            if (!socket.hasPendingDatagrams())
                socket.waitForReadyRead(75);
            while (m_running && socket.hasPendingDatagrams()) {
                const auto length = socket.readDatagram(reinterpret_cast<char*>(packet.data()), packet.size());
                if (length > 0)
                    decoder.receive(packet.data(), length);
            }
        }
    }

    void queueFrame(DecodedFrame frame)
    {
        {
            std::lock_guard lock(m_frameMutex);
            m_latest = std::move(frame);
            if (m_deliveryPending)
                return;
            m_deliveryPending = true;
        }
        QMetaObject::invokeMethod(&m_owner, [this] {
            DecodedFrame output;
            {
                std::lock_guard lock(m_frameMutex);
                std::swap(output, m_latest);
                m_deliveryPending = false;
            }
            const auto& frame = output.frame;
            if (!m_sink || !frame.isValid())
                return;
            m_sink->setVideoFrame(frame);
            auto& stats = DecodingStatistcs::instance();
            const auto now = VideoClock::now();
            if (m_primary) {
                const auto milliseconds = [](auto duration) {
                    return std::chrono::duration<double, std::milli>(duration).count();
                };
                const auto mode = output.hardware ? QStringLiteral("VideoToolbox (hardware)")
                                                  : QStringLiteral("VideoToolbox");
                if (!m_signalTimeout.isActive() || frame.size() != m_lastSize) {
                    qInfo() << "macOS video received primary frame" << frame.size() << mode
                            << "RTP to sink (ms):" << milliseconds(now - output.firstPacket);
                    m_lastSize = frame.size();
                    stats.set_decoding_type(mode);
                    stats.util_set_primary_stream_frame_format(
                        QOpenHDVideoHelper::video_codec_to_string(m_config.video_codec),
                        frame.width(), frame.height());
                }
                if (now - m_lastStatistics >= std::chrono::seconds(1)) {
                    stats.set_parse_and_enqueue_time(
                        QString::number(milliseconds(output.decodeStarted - output.firstPacket), 'f', 1) + " ms");
                    stats.set_decode_time(
                        QString::number(milliseconds(output.decodeFinished - output.decodeStarted), 'f', 1) + " ms");
                    m_lastStatistics = now;
                }
            } else if (!m_signalTimeout.isActive()) {
                qInfo() << "macOS video received secondary frame" << frame.size();
                stats.set_secondary_video_active(true);
            }
            m_signalTimeout.start();
        }, Qt::QueuedConnection);
    }

    MacVideoStream& m_owner;
    const bool m_primary;
    QPointer<QVideoSink> m_sink;
    QMetaObject::Connection m_sinkDestroyed;
    QTimer m_refresh;
    QTimer m_signalTimeout;
    QOpenHDVideoHelper::VideoStreamConfigXX m_config;
    std::thread m_worker;
    std::atomic_bool m_running{false};
    std::mutex m_frameMutex;
    DecodedFrame m_latest;
    QSize m_lastSize;
    VideoClock::time_point m_lastStatistics;
    bool m_deliveryPending = false;
};

MacVideoStream::MacVideoStream(bool primary, QObject* parent)
    : QObject(parent), d(std::make_unique<Private>(*this, primary))
{
}

MacVideoStream::~MacVideoStream() = default;

void MacVideoStream::setSink(QVideoSink* sink)
{
    d->setSink(sink);
}

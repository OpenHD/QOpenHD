import QtQuick 2.12
import "../../widgets" as Widgets

Flickable {
    id: panel
    objectName: "videoLatencyPanel"
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: body.implicitHeight

    readonly property var stations: _mavlinkTelemetry.ground_latency_stations

    Widgets.VideoLatencyMetrics {
        id: latencyMetrics
        secondary: settings.qopenhd_switch_primary_secondary
        sampleTime: _mavlinkTelemetry.video_latency_clock_ms
    }

    Column {
        id: body
        width: panel.width
        spacing: 10

        VideoLatencyCard {
            objectName: "localVideoLatency"
            width: body.width
            title: qsTr("This display")
            sample: latencyMetrics.snapshot(_mavlinkTelemetry.video_latency_display_hz)
            metrics: latencyMetrics
            detailColumns: panel.width >= 504 ? 2 : 1
        }

        Repeater {
            model: panel.stations.length
            delegate: VideoLatencyCard {
                readonly property var station: panel.stations[index] ||
                    {ip: "", connected: false, fresh: false, sample: []}
                objectName: "groundVideoLatency_" + station.ip
                width: body.width
                title: qsTr("Ground station %1").arg(station.ip)
                connectionText: !station.connected ? qsTr("Disconnected")
                                : station.sample.length === 0 ? qsTr("No timing reports")
                                : !station.fresh ? qsTr("Last known") : ""
                held: !station.fresh
                sample: station.sample
                metrics: latencyMetrics
                detailColumns: panel.width >= 504 ? 2 : 1
            }
        }
    }
}

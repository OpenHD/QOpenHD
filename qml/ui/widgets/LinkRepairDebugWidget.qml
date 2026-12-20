import QtQuick 2.12

BaseWidget {
    id: repair
    z: 1
    width: 276
    height: 148
    visible: settings.show_link_repair_debug_widget && settings.show_widgets
    widgetPreviewContent: widgetInner
    widgetIdentifier: "link_repair_debug_widget"
    bw_verbose_name: qsTr("LINK REPAIR DEBUG")
    defaultAlignment: 1
    defaultXOffset: 8
    defaultYOffset: 256
    defaultHCenter: false
    defaultVCenter: false
    readonly property var camera: _cameraStreamModelPrimary
    readonly property color good: "#60e38a"
    readonly property color bad: "#ff7777"
    readonly property color muted: "#c0c8ce"
    readonly property bool live: widgetGalleryPreview ||
                                 (_ohdSystemGround.is_alive && history.length > 0)
    property var previous: null
    property var history: []
    // Only block counts share the graph's vertical scale. All four totals
    // use the same history and accumulate packet deltas, never rounded rates.
    readonly property bool packetCounts: widgetGalleryPreview ||
        (camera.repair_requested_count >= 0 && camera.repair_received_count >= 0)
    readonly property var samples: widgetGalleryPreview ?
        [[0,0],[1,0],[0,0],[0,0],[1,0],[2,0],[4,0],[2,0],[0,0],[0,0],
         [1,0],[2,0],[0,0],[0,0],[1,0],[3,0],[5,1],[3,0],[1,0],[0,0]] : history
    readonly property var totals: {
        var fixed = 0, lost = 0, peak = 4, requested = 0, received = 0
        for (var i = 0; i < samples.length; ++i) {
            var s = samples[i]
            fixed += s[0]
            lost += s[1]
            requested += s[2] || 0
            received += s[3] || 0
            peak = Math.max(peak, s[0] + s[1])
        }
        return {fixed: fixed, lost: lost, peak: peak, requested: requested, received: received}
    }
    readonly property string status: !live ? qsTr("Waiting for video")
        : totals.lost ? qsTr("Video blocks lost")
        : qsTr("No blocks lost")
    readonly property color statusColor: !live ? muted : totals.lost ? bad : good

    function packetDelta(value, oldValue) {
        if (value < 0 || oldValue < 0) return 0
        var delta = (value - oldValue + 32768) % 32768
        // At most two packets per 10 ms. Discard resets, allowing for UI jitter.
        return delta <= 1000 ? delta : 0
    }
    function sample(total, fixed, lost, requested, received) {
        if (previous && total > previous.total && fixed >= previous.fixed && lost >= previous.lost) {
            history = history.slice(-19).concat([[fixed - previous.fixed, lost - previous.lost,
                packetDelta(requested, previous.requested), packetDelta(received, previous.received)]])
        } else {
            // Do not carry pre-reconnect losses into a new video session.
            history = []
        }
        previous = total >= 0 && fixed >= 0 && lost >= 0 ?
            {total: total, fixed: fixed, lost: lost, requested: requested, received: received} : null
    }
    function displayCount(value) {
        return live && value >= 0 ? value : "\u2013"
    }
    Timer {
        interval: 1000
        repeat: true
        running: repair.visible && !widgetGalleryPreview && _ohdSystemGround.is_alive
        onRunningChanged: {
            repair.previous = null
            repair.history = []
        }
        onTriggered: repair.sample(camera.count_blocks_total, camera.count_blocks_recovered,
                                   camera.count_blocks_lost, camera.repair_requested_count,
                                   camera.repair_received_count)
    }

    Item {
        id: widgetInner
        anchors.fill: parent
        opacity: widgetGalleryPreview ? 1 : bw_current_opacity
        scale: bw_current_scale
        Rectangle {
            anchors.fill: parent
            color: "#f5050505"
            border.color: Qt.rgba(statusColor.r, statusColor.g, statusColor.b, 0.65)
            radius: 4
        }
        Column {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 3
            Item {
                width: parent.width; height: 16
                Text {
                    text: qsTr("CAM 1  REPAIR")
                    font.family: "Arial"; font.pixelSize: 12; font.bold: true
                    color: "#05ff00"
                }
                Text {
                    anchors.right: parent.right
                    font.family: "Arial"; font.pixelSize: 11
                    color: muted
                    text: widgetGalleryPreview ? "MCS 3   20 MHz   FEC 20%" :
                          !live || !_ohdSystemAir.is_alive || _ohdSystemAir.curr_mcs_index < 0 ||
                          camera.curr_fec_percentage < 0 || _ohdSystemAir.curr_channel_width_mhz <= 0
                          ? "" : "MCS " + _ohdSystemAir.curr_mcs_index + "   " +
                            _ohdSystemAir.curr_channel_width_mhz + " MHz   FEC " + camera.curr_fec_percentage + "%"
                }
            }
            Item {
                width: parent.width; height: 18
                Text {
                    text: repair.status
                    color: statusColor
                    font.family: "Arial"; font.pixelSize: 14; font.bold: true
                }
                Text {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: live ? qsTr("Last %1 s").arg(samples.length) : ""
                    color: muted
                    font.family: "Arial"; font.pixelSize: 11
                }
            }
            Row {
                height: 17; width: parent.width
                Repeater {
                    model: 2
                    Row {
                        width: 130; spacing: 5
                        Rectangle {
                            width: 8; height: 8; radius: 1; y: 3
                            color: index ? bad : good
                        }
                        Text {
                            text: index ? qsTr("Lost  %1").arg(live ? totals.lost : "\u2013")
                                        : qsTr("Recovered  %1").arg(live ? totals.fixed : "\u2013")
                            color: "white"
                            font.family: "Arial"; font.pixelSize: 12
                        }
                    }
                }
            }
            Row {
                height: 30
                Repeater {
                    model: 20
                    Item {
                        width: 13; height: 30
                        readonly property int pos: samples.length - 20 + index
                        readonly property var counts: live && pos >= 0 ? samples[pos] : [0,0]
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: 11; height: 2
                            color: live && parent.pos >= 0 ? "#454b51" : "#23282d"
                        }
                        Rectangle {
                            id: recoveredBar
                            anchors.bottom: parent.bottom
                            width: 11; height: Math.round(28 * parent.counts[0] / totals.peak)
                            color: good
                        }
                        Rectangle {
                            anchors.bottom: recoveredBar.top
                            width: 11
                            height: parent.counts[1] ? Math.max(2, Math.round(28 * parent.counts[1] / totals.peak)) : 0
                            color: bad
                        }
                    }
                }
            }
            Text {
                height: 14
                text: packetCounts ? qsTr("Packet retries") : qsTr("Packet retries per second")
                font.family: "Arial"; font.pixelSize: 11; font.bold: true
                color: muted
            }
            Row {
                height: 18
                Repeater {
                    model: 2
                    Text {
                        width: 130
                        text: index ? qsTr("Received  %1").arg(widgetGalleryPreview ? 3 : displayCount(packetCounts ? totals.received : camera.curr_retransmission_packets_per_second))
                                    : qsTr("Requested  %1").arg(widgetGalleryPreview ? 4 : displayCount(packetCounts ? totals.requested : camera.curr_missing_packets_per_second))
                        color: "white"
                        font.family: "Arial"; font.pixelSize: 13; font.bold: true
                    }
                }
            }
        }
    }
}

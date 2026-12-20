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
    readonly property bool live: widgetGalleryPreview ||
                                 (_ohdSystemGround.is_alive && recent)
    property bool recent: false
    property var previous: null
    property var history: []
    readonly property var colors: ["#ffc34a", "#57cfff", "#60e38a", "#ff6868"]
    readonly property var labels: [qsTr("Asked/s"), qsTr("Retry RX/s"), qsTr("FEC blk/s"), qsTr("Lost blk/s")]
    readonly property var demo: [0,1,2,0,1,5,8,4,0,0,2,3,1,0,2,8,12,6,3,4]
    readonly property var latest: widgetGalleryPreview ? [4,3,2,0] :
                                  history.length ? history[history.length - 1] : null
    readonly property int peak: {
        if (widgetGalleryPreview) return 12
        var top = 1
        for (var i = 0; i < history.length; ++i)
            if (history[i]) top = Math.max(top, Math.max.apply(null, history[i]))
        return top
    }

    function sample(total, fixed, lost, asked, received) {
        var row = null
        if (previous && total > previous.total && fixed >= previous.fixed &&
                lost >= previous.lost && previous.fixed >= 0 && previous.lost >= 0) {
            row = [asked, received, fixed - previous.fixed, lost - previous.lost]
        }
        previous = total >= 0 ? {total: total, fixed: fixed, lost: lost} : null
        recent = row !== null
        history = history.slice(-19).concat([row])
    }

    Timer {
        interval: 1000
        repeat: true
        running: repair.visible && !widgetGalleryPreview && _ohdSystemGround.is_alive
        onRunningChanged: {
            repair.previous = null
            repair.recent = false
            repair.history = []
        }
        onTriggered: repair.sample(camera.count_blocks_total, camera.count_blocks_recovered,
                                   camera.count_blocks_lost, camera.curr_missing_packets_per_second,
                                   camera.curr_retransmission_packets_per_second)
    }

    Item {
        id: widgetInner
        anchors.fill: parent
        opacity: widgetGalleryPreview ? 1 : bw_current_opacity
        scale: bw_current_scale
        Rectangle {
            anchors.fill: parent
            color: "#f5050505"
            border.color: !live || !latest ? "#aa999999" : latest[3] > 0 ? "#ddff6868" : "#aa33cc66"
            radius: 4
        }
        Column {
            anchors.fill: parent
            anchors.margins: 7
            spacing: 3
            Row {
                height: 17
                Text {
                    width: 115
                    text: qsTr("CAM1  REPAIR")
                    font.family: "Arial"; font.pixelSize: 12
                    font.bold: true
                    color: "#05ff00"
                }
                Text {
                    width: 147
                    horizontalAlignment: Text.AlignRight
                    font.family: "Arial"; font.pixelSize: 12
                    color: "white"
                    text: widgetGalleryPreview ? "MCS 3   20 MHz   FEC 20%" :
                          !live || !_ohdSystemAir.is_alive || _ohdSystemAir.curr_mcs_index < 0 ||
                          camera.curr_fec_percentage < 0 || _ohdSystemAir.curr_channel_width_mhz <= 0
                          ? qsTr("N/A") : "MCS " + _ohdSystemAir.curr_mcs_index + "   " +
                            _ohdSystemAir.curr_channel_width_mhz + " MHz   FEC " + camera.curr_fec_percentage + "%"
                }
            }
            Row {
                height: 34
                Repeater {
                    model: 4
                    Column {
                        width: 65
                        Text { text: labels[index]; font.family: "Arial"; font.pixelSize: 11; color: colors[index] }
                        Text {
                            text: live && latest && latest[index] >= 0 ? latest[index] : "\u2013"
                            font.family: "Arial"; font.pixelSize: 15
                            font.bold: true
                            color: "white"
                        }
                    }
                }
            }
            Rectangle {
                width: parent.width
                height: 56
                color: "#66000000"
                Rectangle { y: 27; width: parent.width; height: 1; color: "#33ffffff" }
                Row {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    Repeater {
                        model: 20
                        Row {
                            height: 55
                            width: 13
                            readonly property int slot: index
                            readonly property int pos: history.length - 20 + slot
                            readonly property int n: demo[slot]
                            readonly property var values: widgetGalleryPreview ?
                                [n, Math.floor(n*0.8), Math.ceil(n/2), Math.max(0,n-7)] :
                                pos >= 0 ? history[pos] : null
                            Repeater {
                                model: 4
                                Rectangle {
                                    width: 3
                                    anchors.bottom: parent.bottom
                                    color: colors[index]
                                    height: parent.values && parent.values[index] > 0 ?
                                            Math.max(1, Math.round(53*parent.values[index]/peak)) : 0
                                }
                            }
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: !live
                    text: qsTr("Waiting for video stats")
                    font.family: "Arial"; font.pixelSize: 12
                    color: "#dddddd"
                    style: Text.Outline
                    styleColor: "black"
                }
            }
            Text {
                font.family: "Arial"; font.pixelSize: 11
                color: "#dddddd"
                text: qsTr("20 s    |    NACK/s  ") +
                      (widgetGalleryPreview ? 3 : live && camera.curr_retransmission_requests_per_second >= 0 ?
                       camera.curr_retransmission_requests_per_second : "\u2013") +
                      qsTr("    |    Scale 0-") + peak
            }
        }
    }
}

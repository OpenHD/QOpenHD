import QtQuick 2.12
import QtQuick.Layouts 1.12
import ".."
import "../MenuTypography.js" as Typography

AdvancedCard {
    id: card

    property string title
    property string connectionText: ""
    property var sample: []
    property var metrics
    property bool held: false
    property int detailColumns: 1

    readonly property var stages: metrics.stagesFromSnapshot(sample)
    readonly property var measuredStages: stages.air.concat([stages.radio], stages.ground)
    readonly property real frameWaitMs: stages.cameraFps > 0 ? 500 / stages.cameraFps : -1
    readonly property real scanoutMs: stages.displayHz > 0 ? 500 / stages.displayHz : -1
    readonly property real totalMs: metrics.totalMs(measuredStages)
    readonly property bool lastKnown: totalMs >= 0 &&
        (held || stages.airHeld || stages.radioHeld || stages.groundHeld)
    readonly property bool partial: totalMs >= 0 &&
        (stages.air[0].key !== 10 || measuredStages.some(function(stage) {
            return stage.ms < 0 && stage.key !== 5
        }))

    height: body.implicitHeight + 2 * contentMargin
    contentMargin: 14

    ColumnLayout {
        id: body
        width: Math.max(0, card.width - 2 * card.contentMargin)
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text {
                    Layout.fillWidth: true
                    color: settings_form.primaryText
                    font.family: Typography.family
                    font.pixelSize: Typography.body
                    font.bold: true
                    wrapMode: Text.Wrap
                    text: card.sample.length ? qsTr("%1 · Camera %2").arg(card.title).arg(card.sample[0]) : card.title
                }
                Text {
                    Layout.fillWidth: true
                    color: settings_form.secondaryText
                    font.family: Typography.family
                    font.pixelSize: Typography.body
                    wrapMode: Text.Wrap
                    text: card.partial ? qsTr("Measured subtotal")
                          : qsTr("Measured from camera frame start")
                }
                Text {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    color: settings_form.secondaryText
                    font.family: Typography.family
                    font.pixelSize: Typography.body
                    wrapMode: Text.Wrap
                    text: card.connectionText || (card.lastKnown ? qsTr("Last known") : "")
                }
            }
            Text {
                objectName: "latencyTrackedTotal"
                text: card.totalMs < 0 ? card.metrics.unavailable
                      : card.metrics.formatMs(card.totalMs)
                color: settings_form.primaryText
                font.family: Typography.family
                font.pixelSize: Math.max(26, Typography.body + 9)
                font.bold: true
            }
        }

        VideoLatencyBar {
            objectName: "latencyCombinedBar"
            visible: card.totalMs > 0
            Layout.fillWidth: true
            stages: card.measuredStages
            scaleMs: card.totalMs
        }

        GridLayout {
            visible: card.totalMs >= 0
            Layout.fillWidth: true
            columns: card.detailColumns
            columnSpacing: 22
            rowSpacing: 5
            Repeater {
                model: card.measuredStages
                delegate: RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 200
                    spacing: 6
                    Rectangle {
                        Layout.preferredWidth: 8
                        Layout.preferredHeight: 8
                        radius: 2
                        color: modelData.ms >= 0 ? modelData.color : settings_form.lineColor
                    }
                    Text {
                        Layout.fillWidth: true
                        color: settings_form.secondaryText
                        font.family: Typography.family
                        font.pixelSize: Typography.body
                        text: modelData.label
                        elide: Text.ElideRight
                    }
                    Text {
                        color: settings_form.primaryText
                        font.family: Typography.family
                        font.pixelSize: Typography.body
                        text: modelData.key === 0 && card.stages.clockUncertainty >= 0
                            ? qsTr("%1 ± %2 ms").arg(card.metrics.formatMs(modelData.ms))
                                 .arg(card.stages.clockUncertainty.toFixed(1))
                            : modelData.estimated ? qsTr("≈%1").arg(card.metrics.formatMs(modelData.ms))
                              : card.metrics.formatMs(modelData.ms)
                    }
                }
            }
        }
        Text {
            objectName: "latencyModeledAdditions"
            visible: card.totalMs >= 0 && (card.frameWaitMs >= 0 || card.scanoutMs >= 0)
            Layout.fillWidth: true
            color: settings_form.secondaryText
            font.family: Typography.family
            font.pixelSize: Typography.body
            wrapMode: Text.Wrap
            text: {
                var additions = []
                if (card.frameWaitMs >= 0)
                    additions.push(qsTr("%1 average wait for a camera frame").arg(card.metrics.formatMs(card.frameWaitMs)))
                if (card.scanoutMs >= 0)
                    additions.push(qsTr("%1 to screen center at the current refresh rate").arg(card.metrics.formatMs(card.scanoutMs)))
                return qsTr("Estimated additions outside the measured total · %1").arg(additions.join(" · "))
            }
        }
    }
}

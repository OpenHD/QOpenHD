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
    readonly property var combinedStages: stages.air.concat([stages.radio], stages.ground)
    readonly property real totalMs: metrics.totalMs(combinedStages)
    readonly property real airMs: metrics.totalMs(stages.air)
    readonly property real groundMs: metrics.totalMs(stages.ground)
    readonly property real splitScaleMs: Math.max(airMs, groundMs)
    readonly property var sections: [
        {title: qsTr("Air"), total: airMs, stages: stages.air, held: held || stages.airHeld},
        {title: qsTr("Ground"), total: groundMs, stages: stages.ground, held: held || stages.groundHeld}
    ]

    height: body.implicitHeight + 2 * contentMargin
    contentMargin: 12

    ColumnLayout {
        id: body
        width: Math.max(0, card.width - 2 * card.contentMargin)
        spacing: 8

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
            visible: card.connectionText.length > 0
            text: card.connectionText
            color: settings_form.secondaryText
            font.family: Typography.family
            font.pixelSize: Typography.body
        }

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: qsTr("Tracked total")
                color: settings_form.secondaryText
                font.family: Typography.family
                font.pixelSize: Typography.body
            }
            Text {
                objectName: "latencyTrackedTotal"
                text: card.metrics.formatMs(card.totalMs)
                color: settings_form.primaryText
                font.family: Typography.family
                font.pixelSize: Typography.body
                font.bold: true
            }
        }
        VideoLatencyBar {
            objectName: "latencyCombinedBar"
            Layout.fillWidth: true
            stages: card.combinedStages
            scaleMs: card.totalMs
        }

        Repeater {
            model: card.sections.length
            delegate: ColumnLayout {
                readonly property var section: card.sections[index]
                Layout.fillWidth: true
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: section.held && section.total >= 0
                            ? qsTr("%1 · Last known").arg(section.title) : section.title
                        color: settings_form.primaryText
                        font.family: Typography.family
                        font.pixelSize: Typography.body
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Text {
                        text: card.metrics.formatMs(section.total)
                        color: settings_form.primaryText
                        font.family: Typography.family
                        font.pixelSize: Typography.body
                    }
                }
                VideoLatencyBar {
                    Layout.fillWidth: true
                    objectName: "latencySplitBar" + index
                    stages: section.stages
                    scaleMs: card.splitScaleMs
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: card.detailColumns
                    columnSpacing: 18
                    rowSpacing: 3
                    Repeater {
                        model: section.stages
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
                                text: modelData.estimated
                                    ? qsTr("≈%1").arg(card.metrics.formatMs(modelData.ms))
                                    : card.metrics.formatMs(modelData.ms)
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: card.stages.radio.label
                color: settings_form.secondaryText
                font.family: Typography.family
                font.pixelSize: Typography.body
                wrapMode: Text.Wrap
            }
            Text {
                text: card.metrics.formatMs(card.stages.radio.ms)
                color: settings_form.primaryText
                font.family: Typography.family
                font.pixelSize: Typography.body
            }
        }
    }
}

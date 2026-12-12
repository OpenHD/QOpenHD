import QtQuick 2.12

Rectangle {
    id: track
    property var stages: []
    property real scaleMs: 0

    implicitHeight: 12
    radius: 4
    color: settings_form.panelBackgroundRaised
    clip: true

    Row {
        height: parent.height
        Repeater {
            model: track.stages
            delegate: Rectangle {
                height: track.height
                width: track.scaleMs > 0 ? track.width * Math.max(0, modelData.ms) / track.scaleMs : 0
                color: modelData.color
            }
        }
    }
}

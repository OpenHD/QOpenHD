import QtQuick 2.12

Item {
    id: track
    property var stages: []
    property real scaleMs: 0

    implicitHeight: 16

    readonly property var segments: {
        var elapsed = 0
        return stages.filter(function(stage) { return stage.ms > 0 }).map(function(stage) {
            var start = elapsed
            elapsed += stage.ms
            return {start: start, end: elapsed, color: stage.color}
        })
    }

    Repeater {
        model: track.segments
        delegate: Rectangle {
            x: Math.round(track.width * modelData.start / track.scaleMs)
            width: (index === track.segments.length - 1
                    ? track.width : Math.round(track.width * modelData.end / track.scaleMs)) - x
            height: track.height
            color: modelData.color
        }
    }
}

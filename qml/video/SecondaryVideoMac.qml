import QtQuick
import QtMultimedia

VideoOutput {
    fillMode: VideoOutput.PreserveAspectFit
    Component.onCompleted: _macVideoSecondary.setSink(videoSink)
}

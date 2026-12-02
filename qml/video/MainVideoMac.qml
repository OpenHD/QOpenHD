import QtQuick
import QtMultimedia

VideoOutput {
    fillMode: settings.primary_video_scale_to_fit ? VideoOutput.Stretch : VideoOutput.PreserveAspectFit
    Component.onCompleted: _macVideoPrimary.setSink(videoSink)
}

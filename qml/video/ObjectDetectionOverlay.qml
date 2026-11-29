import QtQuick 2.12

Item {
    id: overlay
    clip: true
    property var detections: ({})
    property bool stretchVideo: false
    readonly property real videoAspect: detections.width > 0 && detections.height > 0
                                        ? detections.width / detections.height : 1
    readonly property color boxColor: "#7efac6"

    Item {
        id: viewport
        anchors.centerIn: parent
        width: overlay.stretchVideo ? overlay.width
                                   : Math.min(overlay.width, overlay.height * overlay.videoAspect)
        height: overlay.stretchVideo ? overlay.height
                                    : Math.min(overlay.height, overlay.width / overlay.videoAspect)
        clip: true

        Repeater {
            model: overlay.detections.boxes || []
            delegate: Rectangle {
                x: modelData.x * viewport.width
                y: modelData.y * viewport.height
                width: modelData.w * viewport.width
                height: modelData.h * viewport.height
                color: "transparent"
                border.color: overlay.boxColor
                border.width: 2

                Rectangle {
                    y: parent.y >= height ? -height : 2
                    width: Math.min(viewport.width - parent.x, caption.implicitWidth + 8)
                    height: caption.implicitHeight + 4
                    color: "#dc131c19"
                    Text {
                        id: caption
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        color: overlay.boxColor
                        font.pixelSize: 13
                        font.bold: true
                        text: modelData.label + " " + modelData.confidence + "%"
                    }
                }
            }
        }
    }
}

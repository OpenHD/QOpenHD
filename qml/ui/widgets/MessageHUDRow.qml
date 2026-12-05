import QtQuick 2.12
import QtQuick.Shapes 1.12

Item {
    id: row

    property string label
    property string iconName
    property int severity: 6
    property string textFamily
    property bool heading: false
    property bool symbolOnly: false
    property bool arming: false
    property color backgroundColor: "#17181e"
    property color textColor: "#fffefe"
    property color warningColor: "#ffc64c"
    property color criticalColor: "#ff6268"
    readonly property color accent: arming || severity <= 3 ? criticalColor
                                     : severity <= 4 ? warningColor : textColor
    readonly property bool urgent: heading && (arming || severity <= 3)
    readonly property bool caution: heading && severity === 4 && !arming

    height: symbolOnly ? 30 : heading ? Math.max(36, caption.implicitHeight + 10)
                    : Math.max(28, caption.implicitHeight + 7)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        visible: row.urgent
        color: "transparent"
        border.color: Qt.rgba(row.criticalColor.r, row.criticalColor.g, row.criticalColor.b, 0.34)
        border.width: 3
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: row.urgent ? 1 : 0
        radius: height / 2
        border.color: row.urgent || row.caution ? row.accent : "#53ffffff"
        border.width: row.urgent ? 2 : 1
        gradient: Gradient {
            GradientStop {
                position: 0
                color: row.urgent
                    ? Qt.tint(row.backgroundColor, Qt.rgba(row.criticalColor.r, row.criticalColor.g, row.criticalColor.b, 0.24))
                    : Qt.lighter(row.backgroundColor, 1.45)
            }
            GradientStop { position: 1; color: row.urgent ? row.backgroundColor : Qt.lighter(row.backgroundColor, 1.18) }
        }
    }

    Item {
        id: iconBox
        anchors.left: row.symbolOnly ? undefined : parent.left
        anchors.leftMargin: row.heading ? 20 : 12
        anchors.horizontalCenter: row.symbolOnly ? parent.horizontalCenter : undefined
        anchors.verticalCenter: parent.verticalCenter
        width: row.heading ? 33 : 32
        height: width

        Text {
            anchors.centerIn: parent
            visible: row.iconName !== "compass"
            font.family: "Font Awesome 5 Free"
            font.bold: true
            font.pixelSize: row.symbolOnly ? 18 : row.heading ? 24 : 21
            color: !row.heading && row.iconName === "gps" ? row.textColor
                   : row.accent
            text: {
                switch (row.iconName) {
                case "lock": return "\uf023"
                case "gps": return "\uf7bf"
                case "battery": return "\uf242"
                case "radio": return "\uf519"
                case "video": return "\uf03d"
                case "storage": return "\uf0a0"
                case "vehicle": return "\uf072"
                case "sensors": return "\uf1de"
                case "warning": return "\uf071"
                default: return "\uf05a"
                }
            }
        }

        Rectangle {
            visible: row.iconName === "lock"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 4
            width: 4
            height: 4
            radius: 2
            color: "#2a1519"
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.verticalCenter
                width: 2
                height: 5
                radius: 1
                color: parent.color
            }
        }

        Rectangle {
            visible: row.iconName === "compass"
            anchors.centerIn: parent
            width: row.symbolOnly ? 22 : 24
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: row.heading ? row.accent : row.warningColor

            Shape {
                anchors.centerIn: parent
                width: 18
                height: 18
                ShapePath {
                    strokeColor: "transparent"
                    fillColor: row.heading ? row.accent : row.warningColor
                    startX: 16
                    startY: 2
                    PathLine { x: 12; y: 12 }
                    PathLine { x: 2; y: 16 }
                    PathLine { x: 6; y: 6 }
                    PathLine { x: 16; y: 2 }
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: 3
                height: 3
                radius: 1.5
                color: "#292a2f"
            }
        }

        Rectangle {
            visible: row.iconName === "gps" && row.arming
            anchors.centerIn: parent
            width: row.symbolOnly ? 23 : 27
            height: 3
            rotation: -48
            radius: 1
            color: row.criticalColor
        }
    }

    Text {
        id: caption
        visible: !row.symbolOnly
        anchors.left: row.symbolOnly ? undefined : iconBox.right
        anchors.leftMargin: row.heading ? 15 : 12
        anchors.right: row.symbolOnly ? undefined : parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: row.label
        textFormat: Text.PlainText
        color: row.textColor
        font.family: row.textFamily
        font.pixelSize: row.heading ? 21 : 18
        font.bold: row.heading
        wrapMode: Text.Wrap
    }

}

import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import ".."
import "../MenuTypography.js" as Typography

ColumnLayout {
    id: root
    spacing: 10

    RowLayout {
        Layout.fillWidth: true

        Text {
            Layout.fillWidth: true
            text: qsTr("Negotiated USB speeds and recent kernel events")
            color: settings_form.secondaryText
            font.family: Typography.family
            font.pixelSize: Typography.body
            wrapMode: Text.WordWrap
        }

        AdvancedActionButton {
            objectName: "refreshUsbDiagnostics"
            text: _supportLogs.collectingUsb ? qsTr("Reading USB…") : qsTr("Refresh")
            iconText: "\uf2f1"
            enabled: !_supportLogs.collectingUsb && !_supportLogs.collecting && !_supportLogs.uploading
            onClicked: _supportLogs.collectUsb()
        }
    }

    Flickable {
        id: reports
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: reportColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: reportColumn
            width: reports.width
            spacing: 10

            Repeater {
                model: [
                    { title: qsTr("Air USB"), report: _supportLogs.usbAir },
                    { title: qsTr("Ground USB"), report: _supportLogs.usbGround }
                ]

                AdvancedCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: contents.implicitHeight + 24
                    contentMargin: 12

                    ColumnLayout {
                        id: contents
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 4

                        Text {
                            text: modelData.title
                            color: settings_form.primaryText
                            font.family: Typography.family
                            font.pixelSize: Typography.body
                            font.bold: true
                        }

                        TextEdit {
                            Layout.fillWidth: true
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.PlainText
                            text: modelData.report || qsTr("Refresh to read USB diagnostics.")
                            color: settings_form.secondaryText
                            font.family: "monospace"
                            font.pixelSize: Typography.body
                            wrapMode: TextEdit.WrapAnywhere
                        }
                    }
                }
            }
        }
    }
}

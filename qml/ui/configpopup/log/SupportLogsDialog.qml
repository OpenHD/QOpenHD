import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import ".."

AdvancedDialog {
    id: root
    title: qsTr("Share support logs")
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(640, parent.width - 24)
    height: Math.min(520, parent.height - 24)
    onOpened: collectButton.forceActiveFocus()
    onClosed: _supportLogs.cancel()

    contentItem: ColumnLayout {
        spacing: 10

        Label {
            Layout.fillWidth: true
            text: _supportLogs.status || qsTr("Collect recent logs directly from Air or through Ground.")
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
        }

        BusyIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: running
            running: _supportLogs.collecting || _supportLogs.uploading
        }

        ScrollView {
            id: previewScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: _supportLogs.preview.length > 0
            clip: true
            contentWidth: availableWidth

            TextArea {
                text: _supportLogs.preview
                readOnly: true
                selectByMouse: true
                textFormat: Text.PlainText
                wrapMode: TextEdit.WrapAnywhere
            }
        }

        Image {
            Layout.fillHeight: true
            Layout.preferredHeight: 220
            Layout.maximumHeight: 220
            Layout.preferredWidth: height
            Layout.alignment: Qt.AlignHCenter
            visible: _supportLogs.qr.length > 0
            source: _supportLogs.qr
            fillMode: Image.PreserveAspectFit
            smooth: false
            cache: false
            Accessible.name: qsTr("QR code for the support download link")
        }

        TextField {
            Layout.fillWidth: true
            visible: _supportLogs.url.length > 0
            text: _supportLogs.url
            readOnly: true
            selectByMouse: true
            onActiveFocusChanged: if (activeFocus) selectAll()
        }

        Label {
            Layout.fillWidth: true
            visible: _supportLogs.url.length > 0
            text: qsTr("Expires %1").arg(_supportLogs.expires)
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
        }

        Item {
            Layout.fillHeight: true
            visible: !previewScroll.visible && _supportLogs.url.length === 0
        }

        Label {
            Layout.fillWidth: true
            visible: previewScroll.visible
            text: _fleetControlLte.authenticated
                  ? qsTr("Anyone with the link can download these logs for 24 hours. OpenHD support receives a notification.")
                  : qsTr("Sign in to FleetControl to upload this bundle.")
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8
            layoutDirection: Qt.RightToLeft

            AdvancedDialogButton {
                objectName: "uploadSupportLogs"
                text: qsTr("Upload logs")
                primary: true
                visible: previewScroll.visible
                enabled: _supportLogs.canUpload
                onClicked: _supportLogs.upload()
            }
            AdvancedDialogButton {
                objectName: "copySupportLink"
                text: qsTr("Copy link")
                visible: _supportLogs.url.length > 0
                onClicked: _supportLogs.copyLink()
            }
            AdvancedDialogButton {
                id: collectButton
                objectName: "collectSupportLogs"
                text: previewScroll.visible || _supportLogs.url.length > 0
                      ? qsTr("Collect again") : qsTr("Collect logs")
                enabled: !_supportLogs.collecting && !_supportLogs.uploading
                onClicked: _supportLogs.collect()
            }
            AdvancedDialogButton {
                text: qsTr("Cancel collection")
                visible: _supportLogs.collecting
                onClicked: _supportLogs.cancel()
            }
        }
    }
}

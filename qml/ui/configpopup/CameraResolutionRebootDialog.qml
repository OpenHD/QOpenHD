import QtQuick 2.12
import QtQuick.Controls 2.12

AdvancedDialog {
    id: rebootDialog

    property var cameraSettings: null

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: parent ? Math.min(440, parent.width - 24) : 440
    title: qsTr("Switch to 120 fps?")
    footer: Item {
        implicitHeight: confirmButton.implicitHeight + 20
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            AdvancedDialogButton {
                objectName: "cancelResolutionReboot"
                text: qsTr("Cancel")
                onClicked: rebootDialog.reject()
            }
            AdvancedDialogButton {
                id: confirmButton
                objectName: "confirmResolutionReboot"
                text: qsTr("OK")
                primary: true
                onClicked: rebootDialog.accept()
            }
        }
    }

    contentItem: Label {
        text: qsTr("The Air unit needs a reboot to start video at 120 fps. Click OK to save the setting, then reboot the Air unit.")
        wrapMode: Text.WordWrap
    }

    function prompt(model) {
        if (cameraSettings) {
            if (cameraSettings !== model)
                model.finish_camera_resolution_reboot_confirmation(false)
            return
        }
        cameraSettings = model
        open()
    }

    function finish(accepted) {
        var model = cameraSettings
        cameraSettings = null
        if (model)
            model.finish_camera_resolution_reboot_confirmation(accepted)
    }

    onAccepted: finish(true)
    onRejected: finish(false)
}

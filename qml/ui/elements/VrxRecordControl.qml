import QtQuick 2.12

// vrx-keys sends KEY_R for the physical REC button. Keep this shortcut
// local to the VRX window and leave keyboard input alone in editors.
Item {
    id: control
    property var recorder: null
    property var focusItem: null
    readonly property bool editing: !!focusItem &&
        (focusItem.inputMethodHints !== undefined ||
         (focusItem.cursorPosition !== undefined && focusItem.text !== undefined))
    readonly property bool ready: !!recorder && recorder.available
    readonly property bool busy: ready && (recorder.active || recorder.stopping)

    Shortcut {
        sequence: "R"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: control.ready && !control.editing
        onActivated: {
            if (recorder.stopping) return
            if (recorder.active) recorder.stop()
            else recorder.start()
        }
    }

    Connections {
        target: control.recorder
        function onStateChanged() {
            if (!control.busy && recorder.status) notice.restart()
            else notice.stop()
        }
    }
    Timer { id: notice; interval: 4500 }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.max(12, parent.height * 0.1)
        visible: control.busy || notice.running
        color: "#da111820"
        radius: 5
        width: Math.max(24, Math.min(control.width - 16, label.implicitWidth + 26))
        height: label.height + 12
        Text {
            id: label
            anchors.centerIn: parent
            width: parent.width - 24
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: "white"
            font.pixelSize: 16
            font.bold: true
            text: control.ready ? recorder.status : ""
        }
    }
}

import QtQuick 2.12
import QtTest 1.2
import "../../qml/ui/elements"

Item {
    width: 640
    height: 360
    QtObject {
        id: mock
        property bool available: true
        property bool active: false
        property bool stopping: false
        property string status: ""
        signal stateChanged()
        function start() { active = true; status = "Waiting for video"; stateChanged() }
        function stop() { stopping = true; status = "Saving"; stateChanged() }
    }
    TextInput { id: editor }
    VrxRecordControl { id: control; anchors.fill: parent; recorder: mock; focusItem: editor.activeFocus ? editor : null }
    TestCase {
        name: "VrxRecord"
        when: windowShown
        function test_rec() {
            keyClick(Qt.Key_R)
            verify(mock.active)
            keyClick(Qt.Key_R, Qt.ControlModifier)
            verify(!mock.stopping)
            keyClick(Qt.Key_R)
            verify(mock.stopping)
            mock.active = false
            keyClick(Qt.Key_R)
            verify(!mock.active)
            mock.stopping = false
            editor.forceActiveFocus()
            keyClick(Qt.Key_R)
            verify(!mock.active)
            compare(editor.text.toLowerCase(), "r")
            control.forceActiveFocus()
            control.recorder = null
            keyClick(Qt.Key_R)
            verify(!mock.active)
        }
    }
}

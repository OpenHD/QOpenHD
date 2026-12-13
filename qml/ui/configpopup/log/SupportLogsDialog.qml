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
    onOpened: panel.gainFocus()
    onClosed: _supportLogs.cancel()

    contentItem: SupportLogsPanel { id: panel }
}

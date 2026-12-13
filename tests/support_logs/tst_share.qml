import QtQuick 2.12
import QtTest 1.2
import "../../qml/ui/configpopup/log" as Logs

Item {
    id: scene
    width: 720
    height: 480

    QtObject {
        id: settings_form
        property bool darkMode: true
        property bool compactSidebar: true
        property color pageBackground: "#091827"
        property color panelBackground: "#102235"
        property color panelBackgroundRaised: "#15283b"
        property color primaryText: "#f2f6fb"
        property color secondaryText: "#aebdcb"
        property color lineColor: "#26394c"
        property color accentColor: "#278cff"
        property color errorColor: "#ff4e5d"
        function side_bar_regain_focus() {}
    }

    ListModel { id: _logGround }
    ListModel { id: _logOpenhdAir }
    ListModel { id: _logFC }
    QtObject { id: _fleetControlLte; property bool authenticated: false }
    QtObject {
        id: _supportLogs
        property bool collecting: false
        property bool uploading: false
        readonly property bool canUpload: preview.length > 0 && _fleetControlLte.authenticated
        readonly property bool canDownload: preview.length > 0 || url.length > 0
        property string status: ""
        property string preview: ""
        property string url: ""
        property string qr: ""
        property string expires: ""
        property int copied: 0
        property int downloaded: 0
        function collect() { preview = "Air fixture\nGround fixture" }
        function cancel() { collecting = false }
        function upload() {
            preview = ""
            url = "https://openhd.tech/l/abcdefghijklmnopabcdefghijklmnop"
            expires = "Tomorrow"
        }
        function copyLink() { copied++ }
        function download() { downloaded++ }
    }

    Logs.LogMessagesStatusView { id: page; anchors.fill: parent }

    TestCase {
        name: "ShareSupportLogs"
        when: windowShown

        function test_collect_review_and_share() {
            var loader = findChild(page, "supportLogsLoader")
            verify(loader.item === null)
            var share = findChild(page, "shareLogsButton")
            verify(share.visible && share.enabled)
            mouseClick(share)
            tryVerify(function() { return loader.item !== null && loader.item.opened })
            var dialog = loader.item
            mouseClick(findChild(dialog, "collectSupportLogs"))
            var upload = findChild(dialog, "uploadSupportLogs")
            tryCompare(upload, "visible", true)
            mouseClick(findChild(dialog, "downloadSupportLogs"))
            compare(_supportLogs.downloaded, 1)
            compare(upload.enabled, false)
            _fleetControlLte.authenticated = true
            tryCompare(upload, "enabled", true)
            mouseClick(upload)
            var copy = findChild(dialog, "copySupportLink")
            tryCompare(copy, "visible", true)
            mouseClick(copy)
            compare(_supportLogs.copied, 1)
        }
    }
}

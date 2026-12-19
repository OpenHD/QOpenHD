import ".."
import "../MenuTypography.js" as MenuTypography
import QtQuick 2.12
import QtQuick.Controls 2.12

Item {
    id: header
    objectName: "statusOverviewHeader"
    // Always reserve a single row, including the three framework action buttons.
    // At very small widths, scale the mandatory controls together to avoid overlap.
    readonly property real minimumRowWidth: 66 + 96 + 24 + telemetryRow.implicitWidth + 16 + 158 + 300
    readonly property real headerScale: Math.min(Math.max(0.45, Math.min(1, width / 1350)), width / minimumRowWidth)
    readonly property real contentHeight: 72 * headerScale
    readonly property bool showAudio: width / headerScale >= 66 + title.implicitWidth + 24 + telemetryRow.implicitWidth + 16 + 226 + 300
    onShowAudioChanged: if (!showAudio) volumePopup.close()
    property int lastAudibleVolume: 100
    readonly property var camera: typeof _cameraStreamModelPrimary !== "undefined" ? _cameraStreamModelPrimary : null
    readonly property var ground: typeof _ohdSystemGround !== "undefined" ? _ohdSystemGround : null
    readonly property var air: typeof _ohdSystemAir !== "undefined" ? _ohdSystemAir : null
    readonly property var audio: typeof _audioControl !== "undefined" ? _audioControl : null
    // Ground measures actual arrivals across both video streams, FEC and telemetry.
    readonly property real receivedLinkBps: ground && ground.is_alive
        && ground.received_link_bitrate_bps >= 0 ? ground.received_link_bitrate_bps : -1
    function videoFormat() {
        if (!air || !air.is_alive || !camera) return "--"
        var format = camera.curr_set_video_format || ""
        var match = format.match(/^\d+x(\d+)@(\d+)/)
        return match ? match[1] + "p" + match[2] : (format || "--")
    }
    property string clockText: Qt.formatTime(new Date(), "hh:mm")
    Timer { interval: 1000; running: header.visible; repeat: true; onTriggered: header.clockText = Qt.formatTime(new Date(), "hh:mm") }
    Item {
        width: header.width / header.headerScale; height: 72
        scale: header.headerScale; transformOrigin: Item.TopLeft
        Text {
            x: 0; y: 12; objectName: "menuHeaderIcon"; text: settings_form.menuPageIcon
            color: "#38a5ff"; font.family: "Font Awesome 5 Free"; font.pixelSize: MenuTypography.pageIcon
            MouseArea {
                objectName: "creditsStarUnlockArea"
                anchors.fill: parent; anchors.margins: -6
                enabled: settings_form.menuPageIcon === "\uf005"
                cursorShape: Qt.PointingHandCursor
                onClicked: settings_form.creditsStarClicked()
            }
        }
        Text { id: title; x: 66; y: 12; width: Math.max(0, telemetry.x - x - 24); elide: Text.ElideRight; wrapMode: Text.NoWrap; objectName: "menuHeaderTitle"; text: settings_form.menuPageTitle; color: settings_form.primaryText; font.family: MenuTypography.family; font.pixelSize: MenuTypography.pageTitle; font.bold: true }

        Rectangle {
            id: telemetry
            objectName: "statusHeaderTelemetry"
            x: statusIndicators.x - width - 16; y: 0; width: telemetryRow.implicitWidth; height: 56; radius: 28
            color: "transparent"; border.color: "transparent"
            Row {
                id: telemetryRow
                anchors.centerIn: parent; spacing: 16
                Repeater {
                    // Update the text in place. Replacing the model destroys
                    // every delegate (and its hover state) on each packet.
                    model: ["\uf0c1", "\uf1da", "\uf03d"]
                    Row {
                        id: telemetryValue
                        readonly property string reading: index === 0
                            ? (header.receivedLinkBps >= 0 ? (header.receivedLinkBps / 1000000).toFixed(1) + " Mbit/s" : "-- Mbit/s")
                            : index === 1 ? (header.air && header.air.is_alive && parseFloat(header.air.last_ping_result_openhd) > 0 ? header.air.last_ping_result_openhd.trim() : "-- ms") : header.videoFormat()
                        spacing: 12
                        Rectangle { visible: index > 0; anchors.verticalCenter: parent.verticalCenter; width: 1; height: 28; color: "#153c53" }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData; color: index < 2 ? "#12a8f3" : "#d5e7f5"; font.family: "Font Awesome 5 Free"; font.pixelSize: MenuTypography.sectionIcon }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: telemetryValue.reading; color: settings_form.primaryText; font.family: MenuTypography.family; font.pixelSize: MenuTypography.body; width: Math.min(implicitWidth, 126); elide: Text.ElideRight }
                    }
                }
            }
        }
        Rectangle {
            id: statusIndicators
            objectName: "statusHeaderIndicators"
            x: parent.width - 300 - width; y: 0; width: header.showAudio ? 226 : 158; height: 56; radius: 28
            color: "transparent"; border.color: "transparent"
            Row {
                anchors.centerIn: parent; spacing: 28
                ToolButton { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                    id: soundButton
                    objectName: "statusSoundButton"
                    visible: header.showAudio
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40; height: 40; padding: 0
                    enabled: header.audio !== null
                    hoverEnabled: true
                    Accessible.name: qsTr("Audio playback and volume")
                    onClicked: volumePopup.open()
                    background: Rectangle { radius: 8; color: soundButton.hovered || soundButton.activeFocus ? "#153c53" : "transparent" }
                    contentItem: Text {
                        text: header.audio && header.audio.playbackVolume > 0 ? "\uf028" : "\uf6a9"
                        color: soundButton.enabled ? "#d5e7f5" : settings_form.secondaryText
                        font.family: "Font Awesome 5 Free"; font.pixelSize: MenuTypography.sectionIcon
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    height: 28; spacing: 4
                    Repeater {
                        model: 4
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: 6; height: 9 + index * 6
                            color: header.ground && header.ground.is_alive && header.ground.current_rx_signal_quality > index * 25 ? "#38a5ff" : "#29475c"
                        }
                    }
                }
                Text { anchors.verticalCenter: parent.verticalCenter; text: header.clockText; color: settings_form.primaryText; font.family: MenuTypography.family; font.pixelSize: MenuTypography.body }
            }
        }
    }
    Popup {
        id: volumePopup
        objectName: "statusVolumePopup"
        parent: Overlay.overlay
        width: Math.min(280, parent ? parent.width - 24 : 280)
        height: volumeContent.implicitHeight + 32
        x: parent ? Math.max(12, Math.min(parent.width - width - 12, soundButton.mapToItem(parent, 0, 0).x)) : 0
        y: parent ? Math.max(12, Math.min(parent.height - height - 12, soundButton.mapToItem(parent, 0, soundButton.height).y + 8)) : 0
        padding: 16
        modal: false; focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { color: "#102235"; radius: 14; border.color: "#278cff" }
        contentItem: Column {
            id: volumeContent
            spacing: 12
            Text { text: qsTr("Audio"); color: settings_form.primaryText; font.family: MenuTypography.family; font.pixelSize: MenuTypography.sectionTitle; font.bold: true }
            Text { text: qsTr("Volume: %1 %").arg(header.audio ? header.audio.playbackVolume : 0); color: settings_form.primaryText; font.pixelSize: MenuTypography.body; font.family: MenuTypography.family }
            Slider {
                id: volumeSlider
                objectName: "statusVolumeSlider"
                width: parent.width
                from: 0; to: 100; stepSize: 1
                enabled: header.audio !== null
                value: header.audio ? header.audio.playbackVolume : 0
                onMoved: header.audio.playbackVolume = Math.round(value)
                Accessible.name: qsTr("Playback volume")
            }
            AdvancedActionButton { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                objectName: "statusMuteButton"
                width: parent.width
                enabled: header.audio !== null
                text: header.audio && header.audio.playbackVolume > 0 ? qsTr("Mute") : qsTr("Unmute")
                onClicked: {
                    if (header.audio.playbackVolume > 0) {
                        header.lastAudibleVolume = header.audio.playbackVolume
                        header.audio.playbackVolume = 0
                    } else header.audio.playbackVolume = header.lastAudibleVolume
                }
            }
        }
    }
    onVisibleChanged: if (!visible) volumePopup.close()

}

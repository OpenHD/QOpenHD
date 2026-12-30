import QtQuick 2.12
import QtQuick.Window 2.12

Window {
    id: startupWindow
    visible: true
    visibility: Window.FullScreen
    // BootSplash supplies the black background without making the EGL surface opaque.
    color: hudPresented && flightContent.item ? flightContent.item.windowColor : "transparent"
    title: "QOpenHD Albatros"
    readonly property bool nativeVideo: typeof QOPENHD_ENABLE_NXP_VIDEO !== "undefined" && QOPENHD_ENABLE_NXP_VIDEO
    contentItem.rotation: flightContent.item ? flightContent.item.screenRotation : 0
    contentOrientation: nativeVideo ? Qt.PrimaryOrientation : flightContent.item && flightContent.item.screenRotation !== 0
                        ? Qt.LandscapeOrientation : Qt.PortraitOrientation
    readonly property bool hudReady: flightContent.item !== null && flightContent.item.hudReady
    // Clear the parent before synchronous HUD creation so live Wayland
    // buffers remain visible even if the stream starts during UI loading.
    readonly property bool rockchipVideo: typeof QOPENHD_ENABLE_ROCKCHIP_VIDEO !== "undefined" && QOPENHD_ENABLE_ROCKCHIP_VIDEO
    property bool liveVideoReady: false
    readonly property bool videoFinished: liveVideoReady || (videoSplash.item !== null && videoSplash.item.finished)
    readonly property bool revealVideo: rockchipVideo && videoFinished
    property bool hudPresented: false
    property int heldFrameCount: 0
    property int preparedHudFrameCount: 0
    onVideoFinishedChanged: if (videoFinished) startupWindow.update()
    onFrameSwapped: {
        if (!videoFinished) return
        if (!flightContent.active) {
            heldFrameCount++
            if (heldFrameCount >= 2)
                flightContent.active = true
            else
                startupWindow.update()
        } else if (hudReady && !hudPresented) {
            // Prepare the HUD's graphics before the final handover.
            preparedHudFrameCount++
            if (preparedHudFrameCount >= 2)
                hudPresented = true
            else
                startupWindow.update()
        }
    }
    function loadFlightUi() {
        videoSplash.active = true
    }
    Loader {
        id: flightContent
        anchors.fill: parent
        focus: true
        active: false
        source: "PiFlightContent.qml"
    }
    Loader {
        id: videoSplash
        anchors.fill: parent
        z: 10001
        active: false
        visible: !startupWindow.revealVideo && !startupWindow.hudPresented
        source: startupWindow.nativeVideo ? "BootVideoNxp.qml" : "BootVideo.qml"
        onVisibleChanged: if (!visible && item) item.running = false
    }
    BootSplash {
        anchors.fill: parent
        z: 10000
        visible: failed || (!startupWindow.revealVideo && !startupWindow.hudReady)
        failed: flightContent.status === Loader.Error || (flightContent.item && flightContent.item.hudFailed)
    }
}

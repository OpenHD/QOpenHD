"""Run the permanent startup window with a controllable movie and HUD."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--qt-bin", type=Path, required=True)
args = parser.parse_args()
window = (root / "qml/PiStartupWindow.qml").read_text()
movie = """import QtQuick 2.12
Item {
    objectName: "movie"
    property bool running: true
    property bool finished: false
}
"""
splash = """import QtQuick 2.12
Item {
    objectName: "splash"
    property bool failed: false
}
"""
hud = """import QtQuick 2.12
Item {
    objectName: "hud"
    property bool hudReady: false
    property bool hudFailed: false
    property int screenRotation: 0
    property color windowColor: "transparent"
}
"""
test = """import QtQuick 2.12
import QtTest 1.2
TestCase {
    name: "NativeStartup"
    when: windowShown
    function test_first_buffer_data() {
        return [{tag:"early", live:true, rockchip:true},
                {tag:"late", live:false, rockchip:true},
                {tag:"nxp", live:false, rockchip:false}]
    }
    function test_first_buffer(data) {
        var component = Qt.createComponent(data.rockchip ? "Rockchip.qml" : "Nxp.qml")
        compare(component.status, Component.Ready, component.errorString())
        var win = createTemporaryObject(component, null)
        verify(win)
        win.loadFlightUi()
        var movie = findChild(win.contentItem, "movie")
        var splash = findChild(win.contentItem, "splash")
        verify(movie.running && movie.visible && splash.visible)
        verify(!win.hudReady)
        if (data.live) win.liveVideoReady = true
        else movie.finished = true
        compare(movie.visible, !data.rockchip)
        compare(movie.running, !data.rockchip)
        compare(splash.visible, !data.rockchip)
        // Drive the same two startup swaps under the offscreen backend.
        win.frameSwapped()
        win.frameSwapped()
        var hud = findChild(win.contentItem, "hud")
        verify(hud)
        hud.hudFailed = true
        verify(splash.visible)
        hud.hudFailed = false
        hud.hudReady = true
        win.frameSwapped()
        win.frameSwapped()
        verify(win.hudPresented && !movie.visible && !splash.visible)
        win.close()
    }
}
"""
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory)
    (path / "BootVideoNxp.qml").write_text(movie)
    (path / "BootSplash.qml").write_text(splash)
    (path / "PiFlightContent.qml").write_text(hud)
    # Replace only the C++ context values. The actual loader and handover
    # state machine are taken verbatim from the application.
    native = window.replace("QOPENHD_ENABLE_NXP_VIDEO", "true")
    (path / "Rockchip.qml").write_text(native.replace("QOPENHD_ENABLE_ROCKCHIP_VIDEO", "true"))
    (path / "Nxp.qml").write_text(native)
    (path / "tst_native.qml").write_text(test)
    subprocess.run([args.qt_bin / "qmltestrunner", "-input", path], check=True,
                   env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"))

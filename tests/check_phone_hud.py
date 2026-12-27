"""Exercise the actual HUD timer and widget selection using simulated telemetry."""
import pathlib, subprocess, sys, tempfile
root = pathlib.Path(__file__).resolve().parents[1]
main = (root / 'qml/main.qml').read_text()
start = main.index('    Timer {\n        id: phoneHud')
timer = main[start:main.index('    CameraAutoDetection', start)]
timer = timer.replace('Qt.platform.os === "android"', 'true')
widget = (root / 'qml/ui/widgets/BaseWidget.qml').read_text()
binding = widget[widget.index('    readonly property bool sampleInstruments'):widget.index('    property string widgetIdentifier')]
with tempfile.TemporaryDirectory() as tmp:
    path = pathlib.Path(tmp)
    (path/'Instrument.qml').write_text('import QtQuick 2.12\nItem {\n'+binding+'\n}')
    (path/'tst_instrument.qml').write_text("""
import QtQuick 2.12
import QtTest 1.2
TestCase {
    id: applicationWindow
    name: "VideoPriority"
    visible: true
    when: windowShown
    QtObject { id: settings; property bool android_video_first: true }
    QtObject {
        id: _fcMavlinkSystem
        property real roll: 1
        property real pitch: 2
        property real hdg: 3
        property real ground_speed_meter_per_second: 4
        property real air_speed_meter_per_second: 5
        property real altitude_msl_m: 6
        property real altitude_rel_m: 7
    }
    """+timer+"""
    Instrument { id: widget }
    function test_sampled_and_live() {
        tryCompare(widget,"sampleInstruments",true)
        tryCompare(widget.instrumentData,"altitude_rel_m",7)
        _fcMavlinkSystem.roll=10
        _fcMavlinkSystem.altitude_rel_m=20
        compare(widget.instrumentData.roll,1)
        compare(widget.instrumentData.altitude_rel_m,7)
        tryCompare(widget.instrumentData,"roll",10)
        tryCompare(widget.instrumentData,"altitude_rel_m",20)
        settings.android_video_first=false
        compare(widget.sampleInstruments,false)
        _fcMavlinkSystem.roll=90
        compare(widget.instrumentData.roll,90)
    }
}
""")
    subprocess.run([sys.argv[1],'-input',tmp],check=True)

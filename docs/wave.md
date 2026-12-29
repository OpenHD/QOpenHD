# OpenHD 4.0 link panel

Use the matching OpenHD and QOpenHD 4.0 branches. Open **Settings → Link**.
The Wave card shows the measured video profile, loss before FEC, recovered
fragments and the two local adapters. Missing data appears as a dash.
The link widgets use the best available signal. The strongest RSSI and
highest SNR can come from different cards.

Expand **Settings** on the card to select SmartLink, the rate limit, loss
tolerance, MCS ceiling, power and channel when the corresponding model
exposes them. In manual mode use fixed MCS and parity. Manual mode does
not retransmit. Passive Ground reports disable Air edits. Parameter writes
use the normal OpenHD parameter service.

Ascent uses OHL1, with its own MCS, width and link quality. Update Ascent
Air and Ground together. For all payloads see the
[OpenHD link telemetry reference](https://github.com/OpenHD/OpenHD/blob/openhd-4.0/docs/mavlink-dialect.md).

## Data path

QOpenHD communicates exclusively with OpenHD over MAVLink. OpenHD owns
the Wave service connection. The UI needs no Wave libraries or sockets.
The system, adapter and camera models drive the existing HUD and status
page. WVR1 supplies the Ground sample and WVT1 the selected Air profile.
WVR1 recovery totals cover both cameras. They stay at link level to avoid
counting the same recovery twice. Individual adapter observations can
include duplicates and do not establish how many video packets arrived.

OHLU link 1 carries the Air payload rate and separate camera categories
1 and 2. The video widget shows those rates before FEC. Actual radio
throughput, per-camera post-FEC losses and per-antenna RSSI cannot be
deduced from these reports. A timeout clears the corresponding readings.
Ascent reports continue through the independent OHL1 path.

## Verification

Run the following on Linux with Qt 6 development packages installed and
the Qt tools directory on PATH.

```sh
g++ -std=c++17 tests/wave/test_wave_rx.cpp $(pkg-config --cflags --libs Qt6Core) -o /tmp/wave-rx
/tmp/wave-rx
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QUICK_CONTROLS_STYLE=Basic
qmltestrunner -input tests/wave
qmltestrunner -input tests/tst_adaptive_feedback.qml
python3 tests/run_link_page_layout_test.py --qt-bin "$(dirname "$(command -v qmltestrunner)")"
```

The C++ fixtures cover a Ground capture with simulated adapters and a
report from the Ascent Air encoder. Qt tests exercise the controls, failed
writes, passive mode, stale samples and layout. Python is a test dependency.

For a full desktop test, close other clients listening on UDP 14550 and run
`tests/wave/test_replay.sh /absolute/path/to/QOpenHD` with the MAVLink
headers submodule initialized. The test starts the app offscreen with
temporary settings and sends synthetic OpenHD messages over localhost.
It checks diversity, loss, aggregate recovery, MCS, width, parity and a
30 Mbit/s payload split into two streams at 20 and 10 Mbit/s. It sends
wrong-role and wrong-component messages, then stops sending and verifies
that stale values disappear. These rates are test inputs.


## Local diagnostics

OpenHD sends WVD1 (44 bytes) or WVD2 (56 bytes) via DATA96 type 0x57,
component 191. The Wave card shows Air and Ground separately, including
the channel and any nonzero local errors. WVD2 includes application
rejections, expired video and video congestion. These are session counters.
USB and driver errors can overlap. They are never added to radio loss.
Each system clears its diagnostics after 2.5 seconds without a valid update.
The UDP replay checks both systems and rejects an unrelated component.

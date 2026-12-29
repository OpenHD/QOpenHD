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

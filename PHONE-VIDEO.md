# QOpenHD Android video priority edition

This experimental source variant targets the OPPO CPH2931 with a 720p H.264 stream. It starts from OpenHD/QOpenHD dev-release commit `01d3adc38e0b1debe39752934cd69571dcbee77d`. The v24 APK in the phone report logged a different recovery implementation. This source is not an exact rebuild of that APK.

## Build and select

The source ZIP includes the pinned MAVLink headers. To use the patch instead, apply it in a clean checkout of the base revision.

```sh
git clone https://github.com/OpenHD/QOpenHD.git
cd QOpenHD
git checkout -b phone-video 01d3adc38e0b1debe39752934cd69571dcbee77d
git submodule update --init --recursive
git apply ../QOpenHD-phone.patch
```

Use the Qt 5 Android qmake build in `.github/workflows/build_android_unsigned.yml`. Select the armv8 job and its arm64-v8a debug APK for this phone. That job uses Qt 5.15.2, NDK r21e, Android SDK 34 and the project's GStreamer and TLS dependencies. No APK is included. The package ID is unchanged, so installing over another build requires a matching signature.

Enable Advanced settings and open Video → Decoder Settings. Native H.264 receiver and Prioritize video over HUD are both on by default. Restart after changing either setting. Turn off Native H.264 receiver to return to GStreamer. The secondary video path, audio and primary H.265 continue using their existing implementations.

## What changes

* The main H.264 path listens for IPv4 UDP RTP payload 96 on the selected stream port, normally 5600. It supports single NAL, STAP-A and FU-A, and needs proper timestamps, end-of-picture markers, SPS, PPS and IDRs.
* Two completed pictures may wait for MediaCodec. The receiver reuses storage and never waits on codec input. It rejects incomplete pictures, skips stale queued pictures over 80 ms old, and waits for an IDR after dependency loss. No keyframe request is sent. Long keyframe intervals or frequent packet reordering can cause long freezes.
* The decoder requests low latency on Android 11 or newer, retries without the hint if configuration fails, and requests higher worker priority where allowed. A codec input timeout of 8 ms or an output gap over 300 ms during submission can trigger a reset. These are starting values to tune on hardware. The app closes the native stream when hidden or suspended and reopens it on resume.
* The HUD samples roll, pitch and heading at about 30 Hz and speed and altitude at about 10 Hz. Related smoothing animations are disabled in this mode. Video presentation, telemetry processing and alerts are independent of these timers.

## Bench validation

Test with the vehicle stationary before relying on live video. Compare the same 720p source in GStreamer and native mode, then toggle HUD priority independently. Check normal playback, short packet interruptions, background and resume, and port changes. Verify that controls and warnings remain responsive.

Enable Log native video statistics in Decoder Settings and capture the one-second summaries.

```sh
adb logcat -v time | grep NativeAVC
```

Compare rx_fps (assembled pictures) with output_fps (decoder buffers released for presentation). The latter does not measure screen presentation. Check queue depth, latest age_ms from first packet to submission attempt, and decode_ms from submission to output. Packet gaps, rejected pictures, pictures waiting for IDR, drops, submission failures (stalls) and resets are cumulative per session. A static image with rising waiting_idr suggests checking keyframe delivery. Repeated resets with clean input suggest testing a longer codec timeout.

## Tests

```sh
c++ -std=c++17 -pthread -fsanitize=address,undefined tests/phone_avc.cpp -o /tmp/phone-avc
/tmp/phone-avc
python3 tests/check_phone_hud.py /path/to/qt/bin/qmltestrunner
python3 tests/run_video_settings_test.py --qt-bin /path/to/qt/bin
```

The receiver tests use synthetic packets and real loopback UDP. Qt 5.15.2 settings and simulated HUD tests passed on macOS. ARM64 object compilation passed for the Android player, secondary player, low-lag decoder, surface texture and two Qt meta-object files. The full application was not linked, packaged or measured on the phone.

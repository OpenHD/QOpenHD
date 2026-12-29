#!/bin/sh
# Run with no other ground client on UDP 14550.
set -eu
app="${1:?Pass the absolute path to the QOpenHD executable}"
tmp=$(mktemp -d)
pid=
cleanup() {
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
cd "$(dirname "$0")/../.."
"${CXX:-c++}" -std=c++17 -Wno-address-of-packed-member -Ilib/mavlink-headers/mavlink/v2.0 \
    tests/wave/replay.cpp -o "$tmp/replay"
HOME="$tmp" XDG_CONFIG_HOME="$tmp" QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    QT_QUICK_CONTROLS_STYLE=Basic "$app" >"$tmp/log" 2>&1 &
pid=$!
for i in $(seq 1 100); do
    if grep -q 'UDP start receiving.*14550' "$tmp/log"; then break; fi
    sleep 0.1
done
grep -q 'UDP start receiving.*14550' "$tmp/log" || { tail "$tmp/log"; exit 1; }
"$tmp/replay"
sleep 10
grep telemetry-model-v1 "$tmp/log"
grep -Eq 'ground_rssi= -45 ground_loss= 1 ground_fec= 39 air_mcs= 5 air_width= 40 air_parity= 2 air_bps= 30000000 video1_bps= 20000000 video2_bps= 10000000' "$tmp/log"
grep telemetry-model-v1 "$tmp/log" | tail -1 | grep -q 'ground_rssi= -128 ground_loss= -1 ground_fec= -1 air_mcs= -1 air_width= -1 air_parity= -1 air_bps= -1 video1_bps= 0 video2_bps= 0'
grep -q 'ground_rx_drops= 7 air_tx_busy= 3' "$tmp/log"
grep telemetry-model-v1 "$tmp/log" | tail -1 | grep -q 'ground_rx_drops= -1 air_tx_busy= -1'
if grep -E 'TypeError|ReferenceError|failed to load component' "$tmp/log"; then exit 1; fi

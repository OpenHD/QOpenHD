#!/bin/sh
set -eu
base=${QOPENHD_ROCKCHIP_HOME:-/usr/local/share/qopenhd-rockchip}
export XDG_RUNTIME_DIR=${ROCKCHIP_RUNTIME_DIR:-/run/qopenhd-rockchip}
export LD_LIBRARY_PATH="$base/mali${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
device=${ROCKCHIP_DRM_DEVICE:-}
if [ -z "$device" ] && [ -e /dev/dri/by-path/platform-display-subsystem-card ]; then
    device=$(basename "$(readlink -f /dev/dri/by-path/platform-display-subsystem-card)")
fi
if [ -z "$device" ]; then
    for card in /sys/class/drm/card[0-9]*; do
        [ -f "$card/device/uevent" ] || continue
        if grep -q '^DRIVER=rockchip' "$card/device/uevent"; then
            device=$(basename "$card"); break
        fi
    done
fi
if [ -z "$device" ]; then
    echo 'QOpenHD: Rockchip display DRM card unavailable' >&2
    exit 1
fi
shell=kiosk-shell.so
if [ -f "$base/kiosk-shell-black.so" ]; then shell="$base/kiosk-shell-black.so"; fi
. "$base/deployment/display-profile.sh"
if [ -z "${ROCKCHIP_WESTON_CONFIG:-}" ]; then
    runtime_config="$XDG_RUNTIME_DIR/weston-display.ini"
    if ! python3 "$base/deployment/select-display-mode.py" "/dev/dri/$device" "$display_config" > "$runtime_config"; then
        cp "$display_config" "$runtime_config"
    fi
    display_config=$runtime_config
fi
if use_paced_display; then
    drm_backend="$base/weston-9/drm-backend.so"
    if [ -r "$drm_backend" ] && [ "$shell" = "$base/kiosk-shell-black.so" ]; then
        export WESTON_MODULE_MAP="drm-backend.so=$drm_backend${WESTON_MODULE_MAP:+;$WESTON_MODULE_MAP}"
        export WESTON_OPENHD_VIDEO_PLANES=1
        select_pointer
        paced=1
    else
        echo 'QOpenHD: the 120 Hz profile requires the packaged Weston 9 DRM and kiosk modules' >&2
    fi
fi
if [ -z "${ROCKCHIP_WESTON_CONFIG:-}" ] && [ "${paced:-0}" = 1 ]; then
    # Keep the tested 120 Hz timing. At 60 Hz with hardware planes the
    # ROCK 3A can accept newer buffers closer to the next scanout.
    repaint=6
    if rock3a_full_hd; then
        repaint=4
    fi
    awk -v repaint="$repaint" '
        /^\[/ { core = ($0 == "[core]") }
        core && /^repaint-window=/ { next }
        { print }
        core && /^\[core\]$/ { print "repaint-window=" repaint }
    ' "$display_config" > "$runtime_config.tmp"
    mv "$runtime_config.tmp" "$runtime_config"
fi
exec /usr/bin/weston --backend=drm-backend.so --drm-device="$device" \
    --shell="$shell" --socket=wayland-qopenhd --idle-time=0 \
    --continue-without-input --config="$display_config" "$@"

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
if use_paced_display; then
    drm_backend="$base/weston-9/drm-backend.so"
    if [ -r "$drm_backend" ] && [ "$shell" = "$base/kiosk-shell-black.so" ]; then
        export WESTON_MODULE_MAP="drm-backend.so=$drm_backend${WESTON_MODULE_MAP:+;$WESTON_MODULE_MAP}"
        export WESTON_OPENHD_VIDEO_PLANES=1
        paced=1
    else
        echo 'QOpenHD: the 120 Hz profile requires the packaged Weston 9 DRM and kiosk modules' >&2
    fi
fi
if [ -z "${ROCKCHIP_WESTON_CONFIG:-}" ]; then
    # Keep SysUtils' connector choices, including automatic EDID selection.
    # Older Weston needs the CTA modeline for monitors omitting 720p120 in EDID.
    runtime_config="$XDG_RUNTIME_DIR/weston-display.ini"
    awk -v paced="${paced:-0}" '
        /^\[/ { core = ($0 == "[core]") }
        core && paced && /^repaint-window=/ { next }
        { if ($0 == "mode=1280x720@120")
              print "mode=148.50 1280 1390 1430 1650 720 725 730 750 +hsync +vsync"
          else print }
        core && paced && /^\[core\]$/ { print "repaint-window=6" }
    ' "$display_config" > "$runtime_config"
    display_config=$runtime_config
fi
exec /usr/bin/weston --backend=drm-backend.so --drm-device="$device" \
    --shell="$shell" --socket=wayland-qopenhd --idle-time=0 \
    --continue-without-input --config="$display_config" "$@"

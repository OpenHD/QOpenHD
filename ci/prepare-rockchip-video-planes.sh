#!/usr/bin/env bash
# Build the opt-in DRM backend for Weston 9 on the Rockchip Ground bench.
# Enable with WESTON_MODULE_MAP=drm-backend.so=/path/to/module and
# WESTON_OPENHD_VIDEO_PLANES=1, alongside the black kiosk shell and EGL Qt HUD.
# Set QOPENHD_HUD_CURSOR=1 for QOpenHD to include its pointer in the same HUD.
# For the single-display ROCK 3A, set WESTON_OPENHD_CURSOR_PLANE=1 and
# QOPENHD_HUD_CURSOR=0 together in /etc/default/qopenhd-rockchip to let
# Weston move the pointer independently using a spare Smart overlay.
set -euo pipefail
work=${1:?Usage: prepare-rockchip-video-planes.sh WORK OUTPUT [MESON OPTIONS]}
output=${2:?}
shift 2
patch_file="$(dirname "$(realpath "$0")")/weston-9-rockchip-video-planes.patch"
version=9.0.0
sha=5cf5d6ce192e0eb15c1fc861a436bf21b5bb3b91dbdabbdebe83e1f83aa098fe
mkdir -p "$work" "$(dirname "$output")"
archive="$work/weston-$version.tar.xz"
source="$work/weston-$version"
build="$work/build"
if [[ ! -s "$archive" ]]; then
    curl --fail --location --retry 4 \
        "https://wayland.freedesktop.org/releases/weston-$version.tar.xz" -o "$archive.partial"
    mv "$archive.partial" "$archive"
fi
echo "$sha  $archive" | sha256sum -c -
[[ -d "$source" ]] || tar -xf "$archive" -C "$work"
if ! patch --force --silent --dry-run --reverse -d "$source" -p1 < "$patch_file" >/dev/null 2>&1; then
    patch --batch --forward -d "$source" -p1 < "$patch_file"
fi

if [[ ! -f "$build/build.ninja" ]]; then
    meson setup "$build" "$source" --prefix=/usr --buildtype=release \
        -Dbackend-drm=true -Dbackend-drm-screencast-vaapi=false \
        -Dbackend-headless=false -Dbackend-rdp=false -Dbackend-wayland=false \
        -Dbackend-x11=false -Dbackend-fbdev=false -Dscreenshare=false -Dxwayland=false \
        -Dremoting=false -Dpipewire=false -Dweston-launch=false -Dsystemd=false \
        -Dlauncher-logind=true -Dshell-desktop=false -Dshell-fullscreen=false \
        -Dshell-ivi=false -Dshell-kiosk=true -Dcolor-management-lcms=false \
        -Dcolor-management-colord=false -Dimage-jpeg=false -Dimage-webp=false \
        -Ddemo-clients=false -Dsimple-clients=[] -Dtools=[] -Dwcap-decode=false \
        -Dtest-junit-xml=false "$@"
fi
ninja -C "$build" libweston/backend-drm/drm-backend.so
install -m644 "$build/libweston/backend-drm/drm-backend.so" "$output"
install -m644 "$source/COPYING" "$output.COPYING"
printf '%s\n' "Weston $version DRM backend" \
    "Source: https://wayland.freedesktop.org/releases/weston-$version.tar.xz" \
    "SHA256: $sha" "Change: $(basename "$patch_file")" > "$output.SOURCE"

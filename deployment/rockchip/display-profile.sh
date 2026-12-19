# Sourced by the Weston and QOpenHD launchers.
display_config=${ROCKCHIP_WESTON_CONFIG:-/etc/qopenhd-rockchip/weston.ini}
rock3a_full_hd() {
    grep -Eq '^mode=1920x1080@60$' "$display_config" &&
        grep -aq 'radxa,rock-3a' /proc/device-tree/compatible
}
use_paced_display() {
    case ${QOPENHD_ROCKCHIP_120HZ:-auto} in
        1) return 0 ;;
        auto) grep -Eq '^mode=[0-9]+x[0-9]+@120$' "$display_config" || rock3a_full_hd ;;
        *) return 1 ;;
    esac
}

# The Weston shell and the Qt launcher must agree on who paints the pointer.
# Only the single-display ROCK 3A profile has been tested with a spare plane.
select_pointer() {
    if rock3a_full_hd && [ "$(grep -hsx connected /sys/class/drm/card*-*/status | wc -l)" -eq 1 ]; then
        export WESTON_OPENHD_CURSOR_PLANE=${WESTON_OPENHD_CURSOR_PLANE:-1}
    fi
    if [ "${WESTON_OPENHD_CURSOR_PLANE:-0}" = 1 ]; then
        export QOPENHD_HUD_CURSOR=${QOPENHD_HUD_CURSOR:-0}
    else
        export QOPENHD_HUD_CURSOR=${QOPENHD_HUD_CURSOR:-1}
    fi
    if [ "$QOPENHD_HUD_CURSOR" = 1 ]; then
        export WESTON_OPENHD_CURSOR_PLANE=0
    fi
}

# Sourced by the Weston and QOpenHD launchers.
display_config=${ROCKCHIP_WESTON_CONFIG:-/etc/qopenhd-rockchip/weston.ini}
use_paced_display() {
    case ${QOPENHD_ROCKCHIP_120HZ:-auto} in
        1) return 0 ;;
        auto) grep -Eq '^mode=[0-9]+x[0-9]+@120$' "$display_config" ;;
        *) return 1 ;;
    esac
}

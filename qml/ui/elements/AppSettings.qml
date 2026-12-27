/******************************************************************************
 * OpenHD
 *
 * Licensed under the GNU General Public License (GPL) Version 3.
 *
 * This software is provided "as-is," without warranty of any kind, express or
 * implied, including but not limited to the warranties of merchantability,
 * fitness for a particular purpose, and non-infringement. For details, see the
 * full license in the LICENSE file provided with this source code.
 *
 * Non-Military Use Only:
 * This software and its associated components are explicitly intended for
 * civilian and non-military purposes. Use in any military or defense
 * applications is strictly prohibited unless explicitly and individually
 * licensed otherwise by the OpenHD Team.
 *
 * Contributors:
 * A full list of contributors can be found at the OpenHD GitHub repository:
 * https://github.com/OpenHD
 *
 * © OpenHD, All Rights Reserved.
 ******************************************************************************/

import QtQuick 2.12
import Qt.labs.settings 1.0



Settings {
    id: settings

    property double global_scale: 1.0
    // Set a custom font dpi instead of QT high dpi auto scaling.
    // Requires restart to be applied
    property int screen_custom_font_dpi: 0
    // Consti10: Since we rely on font.pixel size in the HUD anyways, in general,
    // small to medium sized text should use this pixel size. Please dont't touch for now,
    // in general, if you increase this value, text(fields) with hard coded width / height values
    // will not handle this value properly ! If you increase this one, you (might) have to touch
    // 100s of code places, too
    property int qopenhd_general_font_pixel_size: 14

    // Dirty, rotate everything even though that can create issues
    property int general_screen_rotation: 0

    property string locale: "en"


    // ----------------------------------------------------------------------------------
    // All video (streaming) related settings local to qopenhd (nothing to do with openhd) begin
    // ----------------------------------------------------------------------------------

    // Updated automatically from confirmed Air camera state. Retained for decoder compatibility.
    property int dev_qopenhd_n_cameras:1
    Component.onCompleted: {
        // Reconfirm camera presence for this session rather than showing a saved empty widget.
        dev_qopenhd_n_cameras = 1
    }
    // Camera availability starts the decoder; it must not depend on the Air
    // pipeline already reporting "streaming" (older backends can report unknown).
    readonly property bool secondary_camera_available: dev_qopenhd_n_cameras > 1 && _ohdSystemAir.is_alive

    // Inside QOpenHD, swap primary and secondary camera - on platforms that only are capable of showing one video stream,
    // this can be used to switch between 2 different video feeds
    // When the app is started, this value is automatically reset to false
    property bool qopenhd_switch_primary_secondary: false

    // Android debugging helper: disable the primary video renderer while keeping the secondary stream available
    property bool android_native_avc: true
    property bool android_video_first: true
    property bool android_avc_stats: false
    property bool dev_disable_primary_video: false
    property bool color_preview_enabled: false
    property int color_preview_temperature: 6500
    property double color_preview_red: 1.0
    property double color_preview_green: 1.0
    property double color_preview_blue: 1.0

    // Video decode settings, per primary / secondary video
    property int qopenhd_primary_video_rtp_input_port: 5600
    property string qopenhd_primary_video_rtp_input_ip: "127.0.0.1"
    // Video codec of the primary video stream (main window).
    property int qopenhd_primary_video_codec: 0 //0==h264,1==h265,2==MJPEG, other (error) default to h264
    property bool qopenhd_primary_video_force_sw: false

    property int qopenhd_secondary_video_rtp_input_port: 5601
    property string qopenhd_secondary_video_rtp_input_ip: "127.0.0.1"
    property int qopenhd_secondary_video_codec: 0
    property bool qopenhd_secondary_video_force_sw: false

    // enably a test video source instead of decoding actual video data, if supported by the platform
    // 0 = disabled
    // 1 = raw video
    // 2 = raw vide encode and then decode
    property int dev_test_video_mode:0 // 0 is disabled
    // Switch input source for secondary video (android only)
    // 0 = UDP secondary port, 1 = UDP primary port, 2 = HTTP test clip
    property int dev_secondary_video_input_mode: 0
    // When this one is set to true, we read a file (where you can then write your custom rx gstreamer pipeline
    // that ends with qmlglsink )
    property bool dev_enable_custom_pipeline: false
    // only for ffmpeg
    property int dev_limit_fps_on_test_file: -1
    property bool dev_draw_alternating_rgb_dummy_frames: false;
    // r.n only works on h264 / h265 and on select video stream(s)
    // does not work on mjpeg, but as far as I can see, mjpeg doesn't suffer from the "one frame buffering" issue in avcodec
    property bool dev_use_low_latency_parser_when_possible: true;
    property bool dev_feed_incomplete_frames_to_decoder:false;

    // dirty, perhaps temporary
    property bool dev_rpi_use_external_omx_decode_service: true;
    property bool dev_always_use_generic_external_decode_service: false

    // The user can controll the width and height the secondary video has when in minimized state
    // (By that he also controlls the ratio).
    // And he can specify a factor by which the secondary video is maximized when clicked
    property int secondary_video_minimized_width : 320
    property int secondary_video_minimized_height : 240
    property int secondary_video_maximize_factor_perc : 200

    // ----------------------------------------------------------------------------------
    // All video (streaming) related settings local to qopenhd (nothing to do with openhd) end
    // ----------------------------------------------------------------------------------


    // Sys id QOpenHD uses itself
    property int qopenhd_mavlink_sysid: 255

    //WARNING: THIS ALLOWS THE USER TO MAKE BREAKING CHANGES
    property bool dev_show_whitelisted_params: false
    property bool dev_show_advanced_button: false
    property bool dev_allow_freq_change_when_armed: false
    property bool dev_show_5180mhz_lowband: false
    property bool dev_disable_autofetch: false
    // UI-only link fixtures. They do not create or alter any real transport.
    property bool dev_show_link_routing: false
    property bool dev_show_link_usage: true
    property bool dev_simulate_ethernet_link: false
    property bool dev_simulate_wifibroadcast_link: false
    property bool dev_simulate_uart_link: false
    // Channel scan bandwidth (used by "Find Air Unit")
    property int scan_channel_width_mhz: 20
    property bool scan_passive_nexmon: false
    // WARNING END
    //WARNING: THIS makes the RC panel visible
    property bool app_show_RC: false


    property bool app_background_transparent: true
    // devices that use drm/kms (e.g. rpi) are always fullscreen anyways
    // aka this setting only has an effect when running QOpenHD on a PC, and there also
    // pretty much only during development
    property bool app_explicit_window_fullscreen: false


    property bool enable_speech: true
    property bool wifi_temperature_alarm_sound: true
    property bool enable_imperial: false
    property bool enable_hybrid: false
    property string speech_voice: ""
    property double speech_rate: 1.0
    property double speech_volume: 1.0
    property bool enable_rc: false

    property string color_shape: "white"
    property string color_text: "white"
    property string color_glow: "black"
    property string color_warn: "red"
    property string color_caution: "yellow"
    property string font_text: "Sans Serif"
    property double osd_opacity: 1.0
    // Empty bar overrides preserve the original shared HUD style.
    property string osd_top_bar_background_color: ""
    property string osd_top_bar_text_color: ""
    property string osd_top_bar_font: ""
    property string osd_bottom_bar_background_color: ""
    property string osd_bottom_bar_text_color: ""
    property string osd_bottom_bar_font: ""

    // animation smoothing value, in ms
    // Note that low fps like on embedded devices also adds some latency - because of that, default to 100ms here
    property int smoothing: 33

    property bool show_widgets: true
    // Legacy setting keys retained so existing layouts keep working.
    // The widgets now expose normalized TX/RX temperature states.
    property bool show_txc_temp_air: false
    property bool show_txc_temp_gnd: false
    property bool show_retransmission_stats: false
    property bool show_downlink_rssi: false
    property bool show_link_overview_widget: true
    property bool show_link_overview_widget_bottom: true
    property int link_snr_min_db: 0
    property int link_snr_max_db: 40
    property double link_overview_widget_scale: 1.0
    property double link_overview_widget_opacity: 1.0
    property string link_overview_widget_bg_color: "#000000"
    //Const10
    property bool downlink_show_dbm_and_packets_per_card: true
    property bool downlink_dbm_per_card_show_multiple_antennas:false
    property bool downlink_show_current_bitrate: false
    property bool downlink_cards_right: false
    property bool downlink_rssi_declutter: false
    property double downlink_rssi_warn: 0
    property double downlink_rssi_caution: 0
    // r.n one of the most important statistics about link quality
    property int downlink_packet_loss_perc_caution : 10
    property int downlink_packet_loss_perc_warn : 20
    property bool downlink_dbm_warning: true
    property bool downlink_signal_quality_show: false
    property bool downlink_pollution_show: false
    property bool downlink_calc_quality_enabled: true
    property double downlink_quality_loss_weight: 0.60
    property double downlink_quality_snr_weight: 0.30
    property double downlink_quality_rssi_weight: 0.10
    property double downlink_quality_offset: 0.0

    property bool show_uplink_rssi: false
    property bool uplink_rssi_declutter: false
    property double uplink_rssi_warn: 0
    property double uplink_rssi_caution: 0

    property bool show_rc_rssi: false
    property bool rc_rssi_declutter: false
    property double rc_rssi_warn: 0
    property double rc_rssi_caution: 0

    property bool show_bitrate: false
    property bool show_link_repair_debug_widget: false
    property bool show_video_pipeline_debug_widget: false
    property bool show_video_latency_widget: false
    property bool show_artosyn_debug_widget: true
    property bool bitrate_declutter: false
    property double bitrate_warn: 0
    property double bitrate_caution: 0
    property bool camera_bitrate_widget_show_recording: true
    //
    property bool qrenderstats_show: false
    property bool qrenderstats_declutter: false
    property double qrenderstats_warn: 0
    property double qrenderstats_caution: 0


    property bool show_air_battery: false
    property bool show_ground_battery: false
    property bool air_battery_show_voltage_current: true
    property bool air_battery_show_single_cell: false
    property bool air_battery_use_batt_id_0_only: false
    // Capacity value offered when writing the battery capacity to the FC over MAVLink.
    property int air_battery_capacity_mah: 5000

    property bool ground_battery_show_voltage_current: false
    property bool ground_battery_show_single_cell: false
    property bool ground_battery_show_fc_percent: false
    // Local ground battery configuration; this is not an FC parameter.
    property int ground_battery_capacity_mah: 0
    property int ground_battery_cells: 3
    property int ground_battery_type: 1
    property int ground_battery_low: 35
    property int ground_battery_mid: 39
    property int ground_battery_full: 42
    property int ground_voltage_in_percent: 0


    property bool show_gps: false
    property bool gps_position_popup_open: false
    property bool gps_show_all: true
    property bool gps_hide_identity_using_offset: false
    property bool gps_declutter: false
    property double gps_warn: 3
    property double gps_caution: 2

    property bool show_home_distance: false
    property double home_saved_lat: 0.0
    property double home_saved_lon: 0.0

    property bool show_flight_time: false

    property bool show_flight_mode: false
    property bool flight_mode_show_disarmed: true

    property bool show_flight_distance: false

    property bool show_flight_mah: false

    property bool show_flight_mah_km: false

    property bool show_imu_temp: false
    property bool imu_temp_declutter: false
    property double imu_temp_warn: 75
    property double imu_temp_caution: 65

    property bool show_press_temp: false
    // 0/1/2 select SCALED_PRESSURE / SCALED_PRESSURE2 / SCALED_PRESSURE3.
    property int press_temp_source: 0
    property bool press_temp_declutter: false
    property double press_temp_warn: 75
    property double press_temp_caution: 60

    property bool show_press_temp2: false
    property bool press_temp_declutter2: false
    //AC180 or another 8812 wifi module temperature ranges (datasheet 125 max)
    property double press_temp_warn2: 75
    property double press_temp_caution2: 60
    
    property bool show_press_temp3: false
    property bool press_temp_declutter3: false
    //AC180 or another 8812 wifi module temperature ranges (datasheet 125 max)
    property double press_temp_warn3: 75
    property double press_temp_caution3: 60


    property bool show_airspeed_temp: false
    property bool airspeed_temp_declutter: false
    property double airspeed_temp_warn: 0
    property double airspeed_temp_caution: 10

    property bool show_esc_temp: false
    property bool esc_temp_declutter: false
    property double esc_temp_warn: 75
    property double esc_temp_caution: 60

    property bool show_battery_temp: false
    property bool battery_temp_declutter: false
    //samsung 35e has -10 to 60 temp range
    property double battery_temp_warn: 60
    property double battery_temp_caution: 40

    property bool show_ground_status: false
    property bool ground_status_declutter: false
    property bool ground_status_show_undervolt_icon: true
    property double ground_status_cpu_caution: 50
    property double ground_status_cpu_warn: 70
    property double ground_status_temp_caution: 60
    property double ground_status_temp_warn: 70

    property bool show_air_status: false
    property bool air_status_declutter: false
    property bool air_status_show_undervolt_icon: true
    property double air_status_cpu_caution: 50
    property double air_status_cpu_warn: 70
    property double air_status_temp_caution: 60
    property double air_status_temp_warn: 70

    // Local status warnings; telemetry and hardware protection remain unchanged.
    property bool ground_status_temp_muted: false
    property bool ground_status_cpu_muted: false
    property bool ground_status_undervolt_muted: false
    property bool air_status_temp_muted: false
    property bool air_status_cpu_muted: false
    property bool air_status_undervolt_muted: false
    property bool fc_status_health_muted: false
    property bool ground_status_radio_muted: false
    property bool air_status_radio_muted: false
    property int audio_warning_tts_temp_mode: 0
    property int audio_warning_tts_cpu_mode: 0
    property int audio_warning_tts_undervolt_mode: 0
    property int audio_warning_tts_radio_mode: 0
    property int audio_warning_tts_fc_mode: 0
    property int audio_warning_tts_message_mode: 0
    property int audio_warning_tts_interval: 30
    property bool audio_warning_tts_temp_enabled: false
    property bool audio_warning_tts_cpu_enabled: false
    property bool audio_warning_tts_undervolt_enabled: false
    property bool audio_warning_tts_radio_enabled: false
    property bool audio_warning_tts_fc_enabled: false
    property bool audio_warning_tts_message_enabled: false
    property bool audio_warning_tts_openhd_message_enabled: false
    property string audio_warning_tts_temp_phrase: "{message}"
    property string audio_warning_tts_cpu_phrase: "{message}"
    property string audio_warning_tts_undervolt_phrase: "{message}"
    property string audio_warning_tts_radio_phrase: "{message}"
    property string audio_warning_tts_fc_phrase: "{message}"
    property int audio_warning_tts_openhd_message_mode: 0
    property string audio_warning_tts_openhd_message_phrase: "{message}"
    property string audio_warning_tts_message_phrase: "{message}"
    property double x20_status_temp_caution: 74
    property double x20_status_temp_warn: 78
    property double x20_status_cpu_caution: 85
    property double x20_status_cpu_warn: 95

    property bool show_message_hud: true
    property int message_hud_size_percent: 100
    property bool message_hud_minimal: true

    property bool show_horizon: false
    property bool horizon_invert_pitch: false
    property bool horizon_invert_roll: false
    property double horizon_width: 2
    property int horizon_ladder_spacing: 180
    property int horizon_range: 50
    property int horizon_step: 10
    property bool show_horizon_ladder: true
    property bool show_horizon_heading_ladder: true
    property bool show_horizon_home: true
    property bool horizon_show_center_indicator: true
    property double horizon_clip_area_scale: 1.0

    property bool heading_ladder_text: true //shared between heading and horizon

    property bool show_heading: true
    property bool show_heading_ladder: true

    // experimental
    property bool show_performance_horizon: true
    // experimental end

    // false by default for now, since it has a big performance hit. (only noticeable on embedded devices like rpi -
    // but rpi is one of our main user(s) platforms
    property bool show_flight_path_vector: false
    property bool fpv_dynamic: true    
    property int fpv_sensitivity: 5
    property bool fpv_invert_pitch: false
    property bool fpv_invert_roll: false //currently not used
    property double fpv_vertical_limit: 60
    property double fpv_lateral_limit: 60


    property bool speed_ladder_show: true
    property bool speed_ladder_show_ladder: true
    property bool speed_ladder_show_unit: true
    property bool speed_ladder_use_kmh: true
    property bool speed_ladder_use_groundspeed: false
    property int speed_ladder_range: 100
    property int speed_ladder_minimum: 0

    property bool show_speed_second: false
    property bool speed_second_use_groundspeed: true
    property bool speed_second_use_kmh: true
    property bool speed_second_show_unit: true

    property bool altitude_ladder_show: true
    property bool altitude_ladder_show_ladder: true
    property bool altitude_ladder_use_msl: false
    property int altitude_ladder_range: 100
    property bool altitude_ladder_show_unit: true

    property bool show_altitude_second: false
    property bool altitude_second_msl_rel: false

    property bool show_arrow: true
    property bool arrow_invert: false

    property bool show_map: false
    property double map_opacity_minimized: 1
    property double map_opacity_maximized: 1
    property bool map_orientation: false
    property bool map_drone_track: true
    property bool map_show_mission_waypoints: true
    property string map_api_key: ""

    property bool adsb_enable: false
    property double adsb_radius: 50000 //using meters for now- api is in NM
    // 0 = public internet feed, 1 = OpenHD/dump1090 SDR feed.
    property int adsb_source: 0
    property bool adsb_show_unknown_or_zero_alt: false //alot of traffic has no alt and is not useful
    property bool adsb_show_nearest_widget: true
    property bool adsb_widget_minimal: true
    property bool adsb_show_osd_markers: false

    property int map_zoom: 18
    property double map_size: 1
    property bool map_round: true
    property bool map_minimal: true
    property bool show_throttle: false

    property bool show_control: false
    property bool double_control: true
    property bool control_rev_pitch: false
    property bool control_rev_roll: false
    property bool control_rev_yaw: false
    property bool control_rev_throttle: false
    property bool control_widget_use_fc_channels: true

    property bool show_gpio: false
    property int selected_map_provider: -1
    property int selected_map_variant: 0

    property bool show_vibration: false

    // Simple is on by default, gauge is off by default
    // simple / minimal
    property bool show_vertical_speed_simple_widget: false
    property bool vertical_speed_simple_widget_show_unit: true
    property bool vertical_speed_simple_widget_show_up_down_arrow: true
    // gauge
    property bool show_vertical_speed_gauge_widget: false
    property int vertical_speed_gauge_widget_max: 20


    property bool show_wind: false
    property bool wind_plane_copter: false //should default to plane
    property bool wind_arrow_circle: false
    //tumbler value had to be split into two values..
    property double wind_tumbler_decimal: 5
    property double wind_tumbler_tens: 13
    property double wind_max_quad_speed: wind_tumbler_tens+(wind_tumbler_decimal*.1)

    // Default to false, since while really usefully for advanced flyers, not really a common OSD element
    property bool bank_angle_indicator_widget_show: false
    property bool bank_angle_indicator_widget_roll_invert: false
    property bool bank_angle_indicator_widget_show_arc: true
    property bool bank_angle_indicator_widget_show_numbers: true
    property bool bank_angle_indicator_widget_sky_pointer: false

    property bool show_mission: false

    property bool show_record_widget: true
    property double recordTextSize: 14
    property bool show_minimal_record_widget: true

    property bool show_aoa: false
    property bool aoa_declutter: false
    property double aoa_warn: 10
    property double aoa_caution: 8
    property double aoa_max: 20

    property bool show_example_widget: false
    property bool show_ip_camera_control_widget: false
    property bool show_focus_widget: false

    property bool show_distance_sensor_widget: false
    // (GPS) time
    property bool show_time_widget: false

    // N of battery cells (generic) of the vehicle, used for the show voltage per cell setting
    // Proper way would be to query / get that via mavlink, but this is more complicated than it seems at glance
    property int vehicle_battery_n_cells: 3

    // Show FC mavlink messages in the HUD
    property bool show_fc_messages_in_hud: true

    // Set the mavlink message rate(s) via qopenhd
    property bool set_mavlink_message_rates: true
    // Double the default rate(s) - for people who want more mavlink
    property bool mavlink_message_rates_high_speed: false
    property bool mavlink_message_rates_high_speed_rc_channels: true
    // log a warning if fc is quiet - happened to a lot of people new to mavlink
    property bool log_quiet_fc_warning_to_hud : true
    // Reduce log spam in system logs
    property bool log_warnings_only: true

    // only works on select platforms (on rpi, we are automatically already full screen)
    property bool dev_force_show_full_screen: false

    // experimental
    property string audio_speech_language: "en"
    property bool audio_welcome_sound: true
    property bool audio_warning_sound: true
    property int audio_notification_volume: 70
    property bool dev_enable_live_audio_playback: true
    // might / might not work
    property bool dev_set_swap_interval_zero: false

    // Discard actual video ratio and fit primary video to whatever ratio the screen is at (might distort video)
    property bool primary_video_scale_to_fit: false

    // HUD WB link rate control element settings
    property bool wb_link_rate_control_widget_show: false
    property bool wb_link_rate_control_widget_show_frequency: true
    property bool wb_link_rate_control_widget_show_bitrate: true
    property bool wb_link_rate_control_widget_show_fec_and_keyframe: true
     property bool wb_link_rate_control_widget_show_throttle_warning: true

    property bool wb_link_rate_control_widget_show_bitrate_detailed: true

    // really really dirty, i want to get rid of it as soon as possible

    property int custom_cursor_type: 0
    property int custom_cursor_scale: 1 // arbitrary scale values - higher == bigger,
    property bool enable_cursor_auto_hide: typeof _mouseHelper !== "undefined" && _mouseHelper.cursorAutoHideDefault === true

    // message can be removed if needed.
    property bool dev_wb_show_no_stbc_enabled_warning: false

    property int screen_settings_overlay_size_percent : 100
    property bool screen_settings_openhd_parameters_transparent: false

    // Enable Linux KMS DRM overlay renderer (requires restart)
    property bool enable_kms_renderer: false

    property double hide_identity_latitude_offset: 0.0
    property double hide_identity_longitude_offset: 0.0

    property bool show_sidebar: true
    property real sidebar_popup_scale: 1.2
    property real sidebar_show_icon_scale: 1.0
    property real sidebar_rail_button_scale: 1.25
    property string rc_keyboard_mappings: "{}"

    property int qopenhd_mavlink_connection_mode: 0;
    property string qopenhd_mavlink_connection_manual_tcp_ip: "192.168.1.42"
    property string wind_unit: "km/h"


    property int qopenhd_frequency_filter_selection: 0;

    property bool show_dev_stats_overlay: false
}

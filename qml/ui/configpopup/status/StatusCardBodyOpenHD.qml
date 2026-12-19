import QtQuick 2.12
import "SystemHealth.js" as SystemHealth

Column {
    id: body
    width: parent.width
    spacing: 0

    property bool m_is_ground: false

    property var m_model: m_is_ground ? _ohdSystemGround : _ohdSystemAir

    property string m_version: m_model.openhd_version
    property bool m_is_alive: m_model.is_alive
    property int m_ground_settings_update_count: _ohdSystemGroundSettings.update_count
    property int m_air_settings_update_count: _ohdSystemAirSettingsModel.update_count

    readonly property bool hasBatterySensor: m_is_alive && m_model.ina219_voltage_millivolt > 0
    readonly property bool useFlightControllerBattery: !m_is_ground && m_is_alive && !hasBatterySensor
        && _fcMavlinkSystem.is_alive
        && _fcMavlinkSystem.craft_diagnostics.heartbeatAge >= 0
        && _fcMavlinkSystem.craft_diagnostics.heartbeatAge < 5
        && _fcMavlinkSystem.battery_voltage_volt > 0
    readonly property real batteryVoltage: hasBatterySensor ? m_model.ina219_voltage_millivolt / 1000
        : useFlightControllerBattery ? _fcMavlinkSystem.battery_voltage_volt : 0
    readonly property int batteryPercent: hasBatterySensor ? m_model.battery_percent
        : useFlightControllerBattery ? _fcMavlinkSystem.battery_percent : -1

    readonly property int temperature: m_model.curr_soc_temp_degree
    readonly property int cpuLoad: m_model.curr_cpuload_perc
    // Legacy core telemetry defaults to zero until a sample arrives.
    readonly property bool hasTemperature: m_is_alive && temperature > 0
    readonly property bool hasCpuLoad: m_is_alive && cpuLoad >= 0 && cpuLoad <= 100
                                       && (m_model.onboard_uptime_ms >= 0 || hasTemperature)
    readonly property var health: SystemHealth.evaluate(m_model, m_is_ground, settings)
    readonly property bool healthWarning: health.severity === 2
    readonly property bool healthCaution: health.severity === 1

    function warningActions() { return [healthRow, temperatureRow] }
    function openWarnings(kind) { statusPanel.openWarningSettings(m_is_ground ? 0 : 1, kind || "") }

    function get_gnd_active_cards(){
        var ret=0;
        if(_wifi_card_gnd0.alive) ret++;
        if(_wifi_card_gnd1.alive) ret++;
        if(_wifi_card_gnd2.alive) ret++;
        if(_wifi_card_gnd3.alive) ret++;
        return ret;
    }
    function ground_artosyn_detected(){
        return _ohdSystemGround.artosyn_link_detected
                || _ohdSystemGround.primary_link_type === 4
                || _ohdSystemGround.artosyn_debug_stats_available
                || ground_primary_link_is_artosyn()
                || _wifi_card_gnd0.card_type_as_string === "ARTOSYN";
    }
    function air_artosyn_detected(){
        return _ohdSystemAir.artosyn_link_detected
                || _ohdSystemAir.primary_link_type === 4
                || _ohdSystemAir.artosyn_debug_stats_available
                || air_primary_link_is_artosyn()
                || ground_artosyn_detected()
                || _wifi_card_air.card_type_as_string === "ARTOSYN";
    }
    function settings_string_contains_artosyn(model, param_id, update_count){
        var unused = update_count;
        if(!model.system_is_alive()) return false;
        if(!model.has_params_fetched) return false;
        if(!model.param_string_exists(param_id)) return false;
        var value = model.get_cached_string(param_id);
        return value.indexOf("ARTOSYN") >= 0 || value.indexOf("artosyn") >= 0;
    }
    function settings_primary_link_is_artosyn(model, update_count){
        return settings_string_contains_artosyn(model, "PRIMARY_LINK", update_count)
                || settings_string_contains_artosyn(model, "WIFI_IFACES", update_count);
    }
    function ground_primary_link_is_artosyn(){
        return settings_primary_link_is_artosyn(_ohdSystemGroundSettings, m_ground_settings_update_count);
    }
    function air_primary_link_is_artosyn(){
        return settings_primary_link_is_artosyn(_ohdSystemAirSettingsModel, m_air_settings_update_count);
    }

    // Settings cached before the unit last went away may belong to another unit:
    // the release is shown again only once its settings were fetched anew.
    property bool m_release_stale: false
    onM_is_aliveChanged: if (!m_is_alive) m_release_stale = true
    readonly property var m_settings_model: m_is_ground ? _ohdSystemGroundSettings : _ohdSystemAirSettingsModel
    readonly property int m_settings_fetch_count: m_settings_model.fetch_count
    onM_settings_fetch_countChanged: m_release_stale = false
    // Nothing else reads the settings again after a reconnect; the model limits how often
    Timer {
        interval: 1000; repeat: true
        running: body.visible && body.m_is_alive && body.m_release_stale
        onTriggered: body.m_settings_model.ensure_parameters_available(true)
    }
    // Release of the image the unit runs (3.0.0-rc1), offered by OpenHD as a read-only setting
    function imageRelease(){
        var model = m_is_ground ? _ohdSystemGroundSettings : _ohdSystemAirSettingsModel
        var unused = m_is_ground ? m_ground_settings_update_count : m_air_settings_update_count
        if(!m_is_alive || m_release_stale || !model.has_params_fetched || !model.param_string_exists("IMAGE_RELEASE")) return ""
        return model.get_cached_string("IMAGE_RELEASE")
    }
    readonly property bool healthKnown: health.known
    readonly property string healthText: !healthKnown ? qsTr("Not reported") : (healthWarning ? qsTr("Warning") : (healthCaution ? qsTr("Caution") : (health.mutedCount > 0 ? qsTr("Muted") : qsTr("Healthy"))))
    readonly property color healthColor: !healthKnown || (health.severity === 0 && health.mutedCount > 0) ? "#94a9b9" : (healthWarning ? settings_form.errorColor : (healthCaution ? settings.color_caution : "#3bda69"))
    function linkText() {
        if (!m_is_alive) return qsTr("Not reported")
        var names = [], usage = m_model.link_usage
        var labels = {1: "WiFiBroadcast", 2: "Ethernet", 3: "UART", 4: "Microhard", 5: "ARTOSYN", 6: "FleetControl", 7: "mLRS"}
        for (var i = 0; usage && i < usage.length; ++i)
            if (labels[usage[i].id] && names.indexOf(labels[usage[i].id]) < 0) names.push(labels[usage[i].id])
        if (names.length) return names.join(" + ")
        if (m_is_ground ? ground_artosyn_detected() : air_artosyn_detected()) return "ARTOSYN"
        if (m_model.primary_link_type === 1) return "WiFiBroadcast"
        if (m_model.primary_link_type === 2) return "Ethernet"
        if (m_model.primary_link_type === 3) return "Microhard"
        if (m_model.primary_link_type === 5) return "FleetControl"
        if (m_is_ground ? get_gnd_active_cards() > 0 : _wifi_card_air.alive) return "WiFiBroadcast"
        return qsTr("Not reported")
    }
    StatusCardRow { m_left_text: qsTr("Platform"); m_icon: "\uf0e8"; m_right_text: m_model.ohd_platform_type_as_string }
    StatusCardRow { objectName: body.m_is_ground ? "groundVersion" : "airVersion"; m_left_text: qsTr("Version"); m_icon: "\uf013"
        m_right_text: body.imageRelease() !== "" ? qsTr("%1 (OpenHD %2)").arg(body.imageRelease()).arg(m_version) : m_version }
    StatusCardRow { m_left_text: qsTr("Link"); m_icon: "\uf0c1"; m_value_icon: m_right_text.indexOf("WiFiBroadcast") >= 0 ? "\uf1eb" : ""; m_right_text: body.linkText() }
    StatusCardRow { id: healthRow; objectName: body.m_is_ground ? "groundHealthWarning" : "airHealthWarning"
        actionable: body.health.alerts.length > 0; onActivated: body.openWarnings("")
        m_left_text: qsTr("System health"); m_icon: "\uf2db"; m_right_text: body.healthText; m_status_dot: body.healthKnown; m_right_text_color: body.healthColor }
    StatusCardRow {
        m_left_text: qsTr("Battery"); m_icon: "\uf2c2"
        m_right_text: body.batteryVoltage > 0
                      ? (body.batteryPercent >= 0 && body.batteryPercent <= 100
                         ? qsTr("%1 V (%2 %)").arg(body.batteryVoltage.toFixed(1)).arg(body.batteryPercent)
                         : qsTr("%1 V").arg(body.batteryVoltage.toFixed(1)))
                      : qsTr("Not reported")
    }
    StatusCardRow { id: temperatureRow; objectName: body.m_is_ground ? "groundTemperatureWarning" : "airTemperatureWarning"
        actionable: body.health.alerts.some(function(alert) { return alert.kind === "temp" }); onActivated: body.openWarnings("temp")
        m_right_text_color: body.hasTemperature && !SystemHealth.muted(body.m_is_ground, settings, "temp") && body.temperature >= SystemHealth.threshold(body.m_model, body.m_is_ground, settings, "temp", "warn") ? settings_form.errorColor : "#dce6ef"
        m_left_text: qsTr("Temperature"); m_icon: "\uf2c9"; m_right_text: body.hasTemperature ? qsTr("%1 \u00b0C").arg(body.temperature) : qsTr("Not reported") }
}

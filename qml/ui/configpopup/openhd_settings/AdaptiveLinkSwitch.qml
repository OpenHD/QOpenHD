import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import "../MenuTypography.js" as MenuTypography

RowLayout {
    id: row
    property int channelWidth
    property bool simulated: false
    property alias focusControl: toggle
    signal navigate(var event)
    readonly property var air: _ohdSystemAirSettingsModel
    readonly property var ground: _ohdSystemGroundSettings
    readonly property int revision: air.update_count + ground.update_count
    readonly property bool supported: revision >= 0 && ground.param_int_exists("WB_AUTO_RATE")
                                      && ground.param_int_exists("WB_FAST_REPAIR")
    readonly property bool autoRate: supported && revision >= 0 && on(ground, "WB_AUTO_RATE")
    readonly property bool repair: revision >= 0 && on(ground, "WB_FAST_REPAIR")
    // A legacy repair-only configuration must still be possible to turn off.
    readonly property bool configured: autoRate || repair
    readonly property string rateId: {
        revision
        if (air.param_int_exists("V_AUTO_BITRATE")) return "V_AUTO_BITRATE"
        return air.param_int_exists("VARIABLE_BITRATE") ? "VARIABLE_BITRATE" : ""
    }
    function on(model, id) {
        return !!id && model.param_int_exists(id) && model.get_cached_int(id) > 0
    }
    readonly property string unavailable: {
        revision
        if (!_ohdSystemGround.is_alive) return qsTr("Ground offline")
        if (!_ohdSystemAir.is_alive) return qsTr("Air offline")
        if (!air.has_params_fetched) return qsTr("Reading Air settings...")
        if (!on(air, "WB_AUTO_CAP") || !on(air, "WB_REPAIR_CAP") || !rateId)
            return qsTr("Air does not support Smart Link")
        if (on(ground, "WB_PASSIVE_MODE")) return qsTr("Turn off passive mode to send feedback")
        if (on(air, "WB_FHSS") || on(air, "WB_ADAPT_CH"))
            return qsTr("Turn off hopping and automatic channel selection")
        if (on(air, "MCS_VIA_RC") || on(air, "BW_VIA_RC"))
            return qsTr("RC controls MCS or channel width")
        if (channelWidth !== 20 && channelWidth !== 40) return qsTr("Select 20 or 40 MHz")
        return ""
    }
    readonly property bool partial: configured && (!autoRate || !repair)
    property bool addedRepair: false
    property string pending: ""
    property bool turningOn: false
    property string errorText: ""
    readonly property bool saving: pending !== ""

    // XParam allows one outstanding write. Wait for the matching reply
    // before requesting the next prerequisite, including over a tether.
    function write(model, id, value) {
        pending = id
        model.try_set_param_int_async(id, value, false)
    }
    function apply(turnOn) {
        errorText = ""
        turningOn = turnOn
        addedRepair = false
        advance()
    }
    function advance() {
        if (!turningOn) {
            if (autoRate) write(ground, "WB_AUTO_RATE", 0)
            else if (repair) write(ground, "WB_FAST_REPAIR", 0)
            else pending = ""
        } else if (unavailable) {
            abortEnable()
        } else if (!on(air, rateId)) write(air, rateId, 1)
        else if (!repair) write(ground, "WB_FAST_REPAIR", 1)
        else if (!autoRate) write(ground, "WB_AUTO_RATE", 1)
        else pending = ""
    }
    function abortEnable() {
        errorText = qsTr("Could not enable Smart Link. Try again.")
        if (addedRepair && repair && !autoRate && _ohdSystemGround.is_alive) {
            turningOn = false
            Qt.callLater(row.advance)
        } else pending = ""
    }
    function finished(model, id, success) {
        if (!saving || id !== pending) return
        if (model !== (id === "WB_AUTO_RATE" || id === "WB_FAST_REPAIR" ? ground : air)) return
        if (!success || on(model, id) !== turningOn) {
            if (turningOn) abortEnable()
            else {
                errorText = qsTr("Could not turn off Smart Link completely. Try again.")
                pending = ""
            }
            return
        }
        if (turningOn && id === "WB_FAST_REPAIR") addedRepair = true
        // Let the MAVLink callback release its lock before another write.
        if (turningOn ? autoRate && repair : !autoRate && !repair) pending = ""
        else Qt.callLater(row.advance)
    }
    Connections {
        target: row.air
        function onParameterWriteFinished(id, success) { row.finished(row.air, id, success) }
    }
    Connections {
        target: row.ground
        function onParameterWriteFinished(id, success) { row.finished(row.ground, id, success) }
    }

    visible: supported || _qopenhd.debugMenuPreview
    spacing: 10
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        Text {
            text: qsTr("Smart Link")
            color: settings_form.primaryText
            font.family: MenuTypography.family
            font.pixelSize: MenuTypography.body
            font.bold: true
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: row.saving ? qsTr("Applying settings...") : row.errorText || row.unavailable ||
                  (row.partial ? qsTr("Partially enabled. Switch off to clear both settings.")
                   : row.configured && !row.on(row.air, row.rateId) ? qsTr("Automatic bitrate is off. Switch Smart Link off and on to restore it.")
                   : qsTr("Adjusts bitrate, MCS, channel width and FEC. Retries missing packets without delaying new video."))
            color: row.errorText ? settings_form.errorColor : settings_form.secondaryText
            font.family: MenuTypography.family
            font.pixelSize: MenuTypography.helper
        }
    }
    Switch {
        id: toggle
        objectName: "adaptiveLinkSwitch"
        Accessible.name: qsTr("Smart Link")
        font.family: MenuTypography.family
        font.pixelSize: MenuTypography.body
        text: !row.saving && row.partial ? qsTr("Partial") : checked ? qsTr("On") : qsTr("Off")
        checked: row.saving ? row.turningOn : row.configured
        enabled: row.supported && !row.simulated && !_qopenhd.debugMenuPreview &&
                 _ohdSystemGround.is_alive && !row.ground.ui_is_busy && !row.saving &&
                 (row.configured || (!row.unavailable && !row.air.ui_is_busy))
        onClicked: row.apply(checked)
        Keys.onPressed: row.navigate(event)
    }
}

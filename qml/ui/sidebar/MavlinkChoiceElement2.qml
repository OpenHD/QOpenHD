import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import QtQuick.Controls.Material 2.12

import Qt.labs.settings 1.0

import OpenHD 1.0

import "../elements"


//
// Complex ;)
// Way more javascript code than i'd like, but as long as you:
// 1) Specify the right param_id
// 2) Specify the right settings model instance
// 3) Declare a matching choices-model here
// This handles all the edge cases that might arise ;)
BaseJoyEditElement2{
    id: mavlinkChoiceElement2
    // Needs to contain the unique ID of the param inside the param set
    property string m_param_id: "FILL ME"
    // Set to air / ground /air cam 1 / air cam 2 depending on where the param is stored
    property var m_settings_model: _ohdSystemGroundSettings
    // Int param is much more common, but string param is also possible
    property bool override_takes_string_param: false
    property var integer_range: null
    property string integer_suffix: ""
    property string integer_default_text: ""
    // contains the actual, current param
    property int m_actual_value_int: -1;
    property string m_actual_value_string: ""
    // set to true if the value exists inside the param set
    property bool m_param_exists: false

    // EXTRA
    property string mPARAM_ID_CHANNEL_WIDTH: "CHANNEL_WIDTH"
    property string mPARAM_ID_FREQUENCY: "FREQUENCY"
    property string mPARAM_ID_RATE: "RATE"


    signal goto_previous();
    signal goto_next();

    MappedMavlinkChoices{
        id: mappedMavlinkChoices
    }

    Keys.onPressed: (event)=> {
                        console.log("BaseJoyElement"+m_title+" key was pressed:"+event);
                        if(event.key == Qt.Key_Left){
                            sidebar.regain_control_on_sidebar_stack();
                            event.accepted=true;
                        }else if(event.key == Qt.Key_Right){
                            open_choices_menu(false);
                            event.accepted=true;
                        }else if(event.key==Qt.Key_Up){
                            choiceSelector.discard_and_close();
                            goto_previous()
                            event.accepted=true;
                        }else if(event.key==Qt.Key_Down){
                            choiceSelector.discard_and_close();
                            goto_next();
                            event.accepted=true;
                        }else if(event.key==Qt.Key_Enter || event.key==Qt.Key_Return){
                            open_choices_menu(false);
                            event.accepted=true;
                        }
                    }

    onBase_joy_edit_element_clicked: {
        if(choiceSelector.visible){
            choiceSelector.close_choices();
        }else{
            open_choices_menu(true);
        }
    }

    function open_choices_menu(clickable){
        if(!m_param_exists){
            _qopenhd.show_toast(qsTr("N/A"));
            return;
        }
        if(m_settings_model.ui_is_busy){
            _qopenhd.show_toast(qsTr("Busy, please try again later"));
            return;
        }
        if (integer_range) {
            const hasBounds = m_settings_model.int_param_has_min_max(m_param_id);
            const minimum = hasBounds ? m_settings_model.int_param_get_min_value(m_param_id) : integer_range[0];
            const maximum = hasBounds ? m_settings_model.int_param_get_max_value(m_param_id) : integer_range[1];
            choiceSelector.open_integer(m_actual_value_int, this, minimum, maximum);
            return;
        }
        const m_elements_model=mappedMavlinkChoices.get_model(m_param_id);
        if(override_takes_string_param){
            choiceSelector.open_choices(m_elements_model,m_actual_value_string,mavlinkChoiceElement2)
        }else{
            choiceSelector.open_choices(m_elements_model,m_actual_value_int,mavlinkChoiceElement2)
        }
        choiceSelector.set_clickable(clickable)
    }

    onVisibleChanged: {
        if(visible){
            populate();
            extra_populate();
        }
    }

    property int m_update_count: m_settings_model.update_count
    onM_update_countChanged: {
        if(visible){
            // Full fetches replace the cache without setting an individual
            // last_updated_param_id. Refresh availability for those too.
            populate();
            extra_populate();
        }
    }
    property bool m_has_params_fetched: m_settings_model.has_params_fetched
    onM_has_params_fetchedChanged: {
        if(visible){
            populate();
        }
    }

    // Avoid binding loop
    property string populate_display_text:"I SHOULD NEVER APPEAR"

    function populate(){
        // Don't mind those 3
        if(m_param_id==mPARAM_ID_CHANNEL_WIDTH || m_param_id==mPARAM_ID_FREQUENCY || m_param_id==mPARAM_ID_RATE){
            return;
        }
        // First, check if the system is alive
        if(!m_settings_model.system_is_alive()){
            // Do not enable the elements, system is not alive
            m_param_exists=false;
            populate_display_text=qsTr("N/A");
            return;
        }
        if(!m_settings_model.has_params_fetched){
            m_param_exists=false;
            populate_display_text=qsTr("N/A");
            return;
        }
        if(override_takes_string_param){
            m_param_exists=m_settings_model.param_string_exists(m_param_id)
        }else{
            m_param_exists=m_settings_model.param_int_exists(m_param_id)
        }
        if(!m_param_exists){
            console.log("Param "+m_param_id+" does not exist");
            populate_display_text=qsTr("NOT\nAVAILABLE");
            return;
        }
        if(override_takes_string_param){
            var actual_value_string=m_settings_model.get_cached_string(m_param_id);
            update_display_text(actual_value_string);
        }else{
            var actual_value_int=m_settings_model.get_cached_int(m_param_id);
            update_display_text(actual_value_int);
        }
        m_param_exists=true;
    }


    function update_display_text(value){
        if(override_takes_string_param){
            m_actual_value_string=value
        }else{
            m_actual_value_int=value;
        }
        if (integer_range) {
            populate_display_text = value === 0 && integer_default_text !== ""
                    ? integer_default_text : String(value) + integer_suffix;
            return;
        }
        const m_elements_model=mappedMavlinkChoices.get_model(m_param_id);
        var model_index=-1;
        for(var i=0;i<m_elements_model.count;i++){
            const tmp=m_elements_model.get(i).value;
            if(value===tmp){
                model_index=i;
                break;
            }
        }
        if(model_index==-1){
            if (m_param_id === "GX_GAIN" || m_param_id === "GX_AE_MAX_GAIN") {
                populate_display_text = (value / 10).toFixed(1) + " dB";
                return;
            }
            if (m_param_id === "GX_SHUTTER_US" || m_param_id === "GX_AE_MAX_US") {
                populate_display_text = (value / 1000).toFixed(2) + " ms";
                return;
            }
            // The current value does not exist inside the model
            var tmp="{";
            tmp+=value;
            tmp+="}\n"+qsTr("CUSTOM");
            populate_display_text=tmp
        }else{
            populate_display_text=m_elements_model.get(model_index).verbose;
        }
    }

    m_displayed_value: {
        return populate_display_text;
    }


    function user_selected_value(value_new){
        if (!override_takes_string_param) {
            value_new = Number(value_new);
            if (!isFinite(value_new)) return;
        }
        if (m_param_id === "RK_CAM_MODE" && value_new === 2 &&
                (!m_settings_model.param_string_exists("RK_FMT_HDR") ||
                 m_settings_model.get_cached_string("RK_FMT_HDR").length === 0)) {
            _qopenhd.show_toast(m_settings_model.param_string_exists("RK_HDR_STATUS") ?
                m_settings_model.get_cached_string("RK_HDR_STATUS") : qsTr("HDR video is unavailable on this image"));
            return;
        }
        // A few need to be handled specially
         if(m_param_id==mPARAM_ID_FREQUENCY){
            if(_fcMavlinkSystem.is_alive && _fcMavlinkSystem.armed){
                if(settings.dev_allow_freq_change_when_armed){
                    // okay
                }else{
                    _qopenhd.show_toast(qsTr("ARMED, change not possible"));
                    return;
                }
            }
        }
        if(m_param_id==mPARAM_ID_FREQUENCY){
            const new_frequency=value_new;
            _qopenhd.set_busy_for_milliseconds(2000,qsTr("CHANGING FREQUENCY"));
            var success = false;
            if(_ohdSystemAir.is_alive && _ohdSystemGround.is_alive){
                success = _wbLinkSettingsHelper.change_param_air_and_ground_frequency(value_new) === 0;
            }else if(_ohdSystemAir.is_alive){
                success = _wbLinkSettingsHelper.change_param_air_only_frequency(value_new);
            }else if(_ohdSystemGround.is_alive){
                success = _wbLinkSettingsHelper.change_param_ground_only_frequency(value_new);
            }else{
                _qopenhd.show_toast(qsTr("No ground connection"));
                return;
            }
            _qopenhd.show_toast(success ? qsTr("Frequency change accepted") : qsTr("Frequency change failed"));
            return;
        }else if(m_param_id==mPARAM_ID_CHANNEL_WIDTH){
            const channel_width_mhz=value_new;
            _qopenhd.set_busy_for_milliseconds(2000,qsTr("CHANGING BW"));
            if(_ohdSystemAir.is_alive){
                _wbLinkSettingsHelper.change_param_air_channel_width_async(channel_width_mhz,true);
            }else if(_ohdSystemGround.is_alive){
                _wbLinkSettingsHelper.change_param_ground_only_channel_width(channel_width_mhz);
            }else{
                _qopenhd.show_toast(qsTr("No ground connection"));
            }
            return;
        }else if(m_param_id==mPARAM_ID_RATE){
            const mcs_index=value_new;
            _qopenhd.set_busy_for_milliseconds(2000,qsTr("CHANGING RATE"));
            if(_ohdSystemAir.is_alive){
                _wbLinkSettingsHelper.set_param_air_only_mcs_async(mcs_index)
            }else if(_ohdSystemGround.is_alive){
                _wbLinkSettingsHelper.change_param_ground_only_mcs(mcs_index)
            }else{
                _qopenhd.show_toast(qsTr("No ground connection"));
            }
            return;
        }else{
            // 'normal' params
            if(override_takes_string_param){
                m_settings_model.try_set_param_string_async(m_param_id,value_new,true);
            }else{
                m_settings_model.try_set_param_int_async(m_param_id,value_new,true);
            }
        }
    }


    // -------------- EXTRA --------------
    property int curr_channel_mhz: _ohdSystemAir.curr_channel_mhz
    onCurr_channel_mhzChanged: {
        extra_populate();
    }
    property int curr_gnd_channel_mhz: _ohdSystemGround.curr_channel_mhz
    onCurr_gnd_channel_mhzChanged: {
        extra_populate();
    }
    property int curr_mcs_index:_ohdSystemAir.curr_mcs_index;
    onCurr_mcs_indexChanged: {
        extra_populate();
    }
    property int curr_gnd_mcs_index:_ohdSystemGround.curr_mcs_index;
    onCurr_gnd_mcs_indexChanged: {
        extra_populate();
    }
    property int curr_bandwidth_mhz: _ohdSystemAir.curr_channel_width_mhz
    onCurr_bandwidth_mhzChanged: {
        extra_populate();
    }
    property int curr_gnd_bandwidth_mhz: _ohdSystemGround.curr_channel_width_mhz
    onCurr_gnd_bandwidth_mhzChanged: {
        extra_populate();
    }
    property bool m_air_alive: _ohdSystemAir.is_alive
    onM_air_aliveChanged: {
        if (visible) populate();
        extra_populate();
    }
    property bool m_ground_alive: _ohdSystemGround.is_alive
    onM_ground_aliveChanged: {
        if (visible) populate();
        extra_populate();
    }

    function extra_populate(){
        if(!(m_param_id==mPARAM_ID_CHANNEL_WIDTH || m_param_id==mPARAM_ID_FREQUENCY || m_param_id==mPARAM_ID_RATE)){
            return;
        }
        if(m_param_id==mPARAM_ID_FREQUENCY){
            var value = _ohdSystemAir.is_alive ? curr_channel_mhz : curr_gnd_channel_mhz;
            if(value<=0){
                const m_elements_model=mappedMavlinkChoices.get_model(m_param_id);
                if(m_elements_model.count>0){
                    update_display_text(m_elements_model.get(0).value);
                    m_param_exists=true;
                }else{
                    m_param_exists=false;
                    populate_display_text=qsTr("N/A");
                }
                return;
            }
            update_display_text(value);
            m_param_exists=true;
        }else if(m_param_id==mPARAM_ID_RATE){
            var value = _ohdSystemAir.is_alive ? curr_mcs_index : curr_gnd_mcs_index;
            if(value>=0){
                update_display_text(value);
                m_param_exists=true;
                return;
            }
            const m_elements_model=mappedMavlinkChoices.get_model(m_param_id);
            if(m_elements_model.count>0){
                update_display_text(m_elements_model.get(0).value);
                m_param_exists=true;
            }else{
                m_param_exists=false;
                populate_display_text=qsTr("N/A");
            }
            return;
        }else if(m_param_id==mPARAM_ID_CHANNEL_WIDTH){
            var value = _ohdSystemAir.is_alive ? curr_bandwidth_mhz : curr_gnd_bandwidth_mhz;
            if(value<=0){
                const m_elements_model=mappedMavlinkChoices.get_model(m_param_id);
                if(m_elements_model.count>0){
                    update_display_text(m_elements_model.get(0).value);
                    m_param_exists=true;
                }else{
                    m_param_exists=false;
                    populate_display_text=qsTr("N/A");
                }
                return;
            }
            update_display_text(value);
            m_param_exists=true;
        }
    }

}

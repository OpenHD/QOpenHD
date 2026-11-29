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

import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.12

import QtQuick.Shapes 1.0
import QtQuick.Controls.Material 2.0

import Qt.labs.settings 1.0

import OpenHD 1.0

import "../elements"

SideBarBasePanel{
    id: cameraPanel
    override_title: "Camera"
    headerIcon: "\uf030"
    property var imageReset: null
    headerAction: Component {
        CameraImageReset {
            iconOnly: true
            visible: available
            settingsModel: _airCameraSettingsModel
            Keys.onLeftPressed: sidebar.regain_control_on_sidebar_stack()
            Keys.onUpPressed: sidebar.regain_control_on_sidebar_stack()
            Keys.onDownPressed: cameraPanel.takeover_control()
            Component.onCompleted: cameraPanel.imageReset = this
        }
    }
    property int cameraParamUpdates: _airCameraSettingsModel.update_count
    function cameraHas(id) {
        return cameraParamUpdates >= 0 && _airCameraSettingsModel.has_params_fetched
                && _airCameraSettingsModel.param_int_exists(id);
    }
    property bool arducam_camera: cameraHas("ISP_AE_MODE") || cameraHas("ISP_AE_PROFILE")
                                   || cameraHas("ISP_EXPOSURE_US") || cameraHas("ISP_GAIN")
                                   || cameraHas("ISP_WB_AUTO") || cameraHas("ISP_WB_K")
                                   || cameraHas("ISP_GAMMA")
    property bool gx_camera: _cameraStreamModelPrimary.camera_type === 64
    property bool manualExposure: cameraParamUpdates >= 0 &&
        (!_airCameraSettingsModel.param_int_exists("ISP_AE_MODE") ||
         _airCameraSettingsModel.get_cached_int("ISP_AE_MODE") !== 0)
    property bool manualWhiteBalance: cameraParamUpdates >= 0 &&
        _airCameraSettingsModel.param_int_exists("ISP_WB_AUTO") &&
        _airCameraSettingsModel.get_cached_int("ISP_WB_AUTO") === 0
    property int arducamAeProfile: cameraParamUpdates >= 0 &&
        _airCameraSettingsModel.param_int_exists("ISP_AE_PROFILE") ?
        _airCameraSettingsModel.get_cached_int("ISP_AE_PROFILE") : 0
    function focusReset() {
        if (imageReset && imageReset.visible && imageReset.enabled) {
            imageReset.forceActiveFocus();
        } else {
            sidebar.regain_control_on_sidebar_stack();
        }
    }
    function focusRow(repeater, index, direction) {
        for (var i = index; i >= 0 && i < repeater.count; i += direction) {
            var control = repeater.itemAt(i);
            if (control && control.visible) {
                control.takeover_control();
                return true;
            }
        }
        return false;
    }

    // Opening camera controls must request missing parameters even when the
    // radio-uplink status used by background autofetch is unavailable.
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: cameraPanel.visible && !_airCameraSettingsModel.has_params_fetched
        onTriggered: {
            if (_airCameraSettingsModel.system_is_alive()
                    && !_ohdSystemGroundSettings.ui_is_busy
                    && !_ohdSystemAirSettingsModel.ui_is_busy
                    && !_airCameraSettingsModel.ui_is_busy
                    && !_airCameraSettingsModel2.ui_is_busy)
                _airCameraSettingsModel.ensure_parameters_available()
        }
    }

    property int air_settings_update_count: _ohdSystemAirSettingsModel.update_count
    property bool camera_plugin_active: {
        var unused = air_settings_update_count
        if (!_ohdSystemAirSettingsModel.has_params_fetched) return false
        return (_ohdSystemAirSettingsModel.param_int_exists("CAM_CTRL_ACTIVE")
                && _ohdSystemAirSettingsModel.get_cached_int("CAM_CTRL_ACTIVE") === 1)
                || (_ohdSystemAirSettingsModel.param_int_exists("TOPOTEK_ACTIVE")
                    && _ohdSystemAirSettingsModel.get_cached_int("TOPOTEK_ACTIVE") === 1)
                || (_ohdSystemAirSettingsModel.param_int_exists("SIYI_ACTIVE")
                    && _ohdSystemAirSettingsModel.get_cached_int("SIYI_ACTIVE") === 1)
    }

    function takeover_control() {
        if (focusRow(ispControls, 0, 1) || focusRow(gxControls, 0, 1)
                || focusRow(imageControls, 0, 1))
            return;
        focusReset();
    }

    Column {
        anchors.top: parent.top
        anchors.topMargin: 0
        spacing: 5
        width: secondaryUiWidth
        Label {
            visible: cameraPanel.arducam_camera
            text: qsTr("Live camera controls")
            color: sidebar.textColor("white")
            font.bold: true
            leftPadding: 6
        }
        Label {
            visible: cameraPanel.arducam_camera
            width: parent.width - 12
            leftPadding: 6
            wrapMode: Text.WordWrap
            color: sidebar.textColor("white")
            font.pixelSize: 12
            text: cameraPanel.manualExposure ?
                qsTr("Exposure mode changes may briefly pause video. Other adjustments apply live.") :
                cameraPanel.arducamAeProfile === 1 ?
                qsTr("Sport limits shutter to 2 ms to reduce motion blur. Gain rises when needed; low light can look noisier.") :
                cameraPanel.arducamAeProfile === 2 ?
                qsTr("Fly prioritizes the lower part of the displayed image and allows bright sky to clip. Experimental; outdoor testing is pending.") :
                qsTr("Auto adjusts shutter and gain. Select Manual to set them. Turn off auto white balance to set color temperature.")
        }
        Repeater {
            id: ispControls
            // Keep delegates alive when AE/AWB changes: ChoiceSelector returns
            // focus to the row that opened it after saving a selection.
            model: cameraPanel.arducam_camera ? [
                ["Exposure mode", "ISP_AE_MODE"],
                ["Auto exposure profile", "ISP_AE_PROFILE"],
                ["Exposure (us)", "ISP_EXPOSURE_US", [100, 4000], ""],
                ["Gain (%)", "ISP_GAIN", [100, 800], "%"],
                ["Auto white balance", "ISP_WB_AUTO"],
                ["Color temperature (K)", "ISP_WB_K", [2000, 10000], " K"],
                ["Gamma (%)", "ISP_GAMMA", [0, 200], "%"]
            ] : []
            delegate: MavlinkChoiceElement2 {
                visible: cameraPanel.cameraHas(m_param_id) &&
                         (m_param_id !== "ISP_AE_PROFILE" || !cameraPanel.manualExposure) &&
                         (m_param_id !== "ISP_EXPOSURE_US" && m_param_id !== "ISP_GAIN" || cameraPanel.manualExposure) &&
                         (m_param_id !== "ISP_WB_K" || cameraPanel.manualWhiteBalance)
                m_title: modelData[0]
                m_param_id: modelData[1]
                integer_range: modelData.length > 2 ? modelData[2] : null
                integer_suffix: modelData.length > 3 ? modelData[3] : ""
                integer_default_text: m_param_id === "ISP_GAMMA" ? qsTr("Camera default") : ""
                m_settings_model: _airCameraSettingsModel
                onGoto_previous: {
                    if (!cameraPanel.focusRow(ispControls, index - 1, -1)) cameraPanel.focusReset();
                }
                onGoto_next: {
                    if (!cameraPanel.focusRow(ispControls, index + 1, 1)
                            && !cameraPanel.focusRow(imageControls, 0, 1))
                        sidebar.regain_control_on_sidebar_stack();
                }
            }
        }
        Repeater {
            id: imageControls
            model: cameraPanel.gx_camera ? [] : [
                [qsTr("Brightness"), "BRIGHTNESS"],
                [qsTr("Saturation"), "SATURATION"],
                [qsTr("Contrast"), "CONTRAST"],
                [qsTr("Sharpness"), "SHARPNESS"]
            ]
            delegate: MavlinkChoiceElement2 {
                visible: cameraPanel.cameraHas(m_param_id)
                m_title: modelData[0]
                m_param_id: modelData[1]
                m_settings_model: _airCameraSettingsModel
                onGoto_previous: {
                    if (!cameraPanel.focusRow(imageControls, index - 1, -1)
                            && !cameraPanel.focusRow(ispControls, ispControls.count - 1, -1))
                        cameraPanel.focusReset();
                }
                onGoto_next: {
                    if (!cameraPanel.focusRow(imageControls, index + 1, 1))
                        sidebar.regain_control_on_sidebar_stack();
                }
            }
        }

        Repeater {
            id: gxControls
            model: cameraPanel.gx_camera ? [
                ["Day/night & IR-cut", "GX_DAYNIGHT"],
                ["IR-cut direction", "GX_IRCUT_DIR"],
                ["IR-cut periodic control", "GX_IRCUT_TIMER"],
                ["Exposure mode", "GX_EXPOSURE"],
                ["Manual gain (dB)", "GX_GAIN"],
                ["Manual shutter", "GX_SHUTTER_US"],
                ["AE target brightness", "GX_AE_TARGET"],
                ["AE maximum shutter", "GX_AE_MAX_US"],
                ["AE maximum gain (dB)", "GX_AE_MAX_GAIN"],
                ["AE strategy", "GX_AE_STRATEGY"],
                ["White balance mode", "GX_WB_MODE"],
                ["Manual WB red gain", "GX_WB_RED"],
                ["Manual WB blue gain", "GX_WB_BLUE"],
                ["Sharpness", "GX_SHARPNESS"],
                ["2D noise reduction", "GX_DENOISE_2D"],
                ["3D noise reduction", "GX_DENOISE_3D"],
                ["Saturation", "GX_SATURATION"],
                ["Contrast", "GX_CONTRAST"],
                ["Hue", "GX_HUE"],
                ["Gamma", "GX_GAMMA"],
                ["Dynamic range compression", "GX_DRC"]
            ] : []
            delegate: MavlinkChoiceElement2 {
                visible: cameraPanel.cameraHas(m_param_id)
                m_title: modelData[0]
                m_param_id: modelData[1]
                m_settings_model: _airCameraSettingsModel
                onGoto_previous: {
                    if (!cameraPanel.focusRow(gxControls, index - 1, -1)) cameraPanel.focusReset();
                }
                onGoto_next: {
                    if (!cameraPanel.focusRow(gxControls, index + 1, 1)) sidebar.regain_control_on_sidebar_stack();
                }
            }
        }

        ColumnLayout {
            visible: camera_plugin_active
            width: secondaryUiWidth
            spacing: 4

            Label {
                Layout.fillWidth: true
                text: qsTr("IP camera controls")
                color: sidebar.textColor("white")
                font.bold: true
                horizontalAlignment: Text.AlignHCenter
                topPadding: 8
            }

            GridLayout {
                Layout.alignment: Qt.AlignHCenter
                columns: 3
                rowSpacing: 3
                columnSpacing: 3

                Item { width: 72; height: 36 }
                Button {
                    text: "Up"
                    onPressed: _ohdAction.siyi_gimbal_rate(45, 0)
                    onReleased: _ohdAction.siyi_gimbal_rate(0, 0)
                    onCanceled: _ohdAction.siyi_gimbal_rate(0, 0)
                }
                Item { width: 72; height: 36 }
                Button {
                    text: "Left"
                    onPressed: _ohdAction.siyi_gimbal_rate(0, -45)
                    onReleased: _ohdAction.siyi_gimbal_rate(0, 0)
                    onCanceled: _ohdAction.siyi_gimbal_rate(0, 0)
                }
                Button {
                    text: qsTr("Center")
                    onClicked: _ohdAction.siyi_gimbal_center()
                }
                Button {
                    text: "Right"
                    onPressed: _ohdAction.siyi_gimbal_rate(0, 45)
                    onReleased: _ohdAction.siyi_gimbal_rate(0, 0)
                    onCanceled: _ohdAction.siyi_gimbal_rate(0, 0)
                }
                Item { width: 72; height: 36 }
                Button {
                    text: "Down"
                    onPressed: _ohdAction.siyi_gimbal_rate(-45, 0)
                    onReleased: _ohdAction.siyi_gimbal_rate(0, 0)
                    onCanceled: _ohdAction.siyi_gimbal_rate(0, 0)
                }
                Item { width: 72; height: 36 }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Button {
                    text: qsTr("Zoom -")
                    onPressed: _ohdAction.siyi_zoom(-1)
                    onReleased: _ohdAction.siyi_zoom(0)
                    onCanceled: _ohdAction.siyi_zoom(0)
                }
                Button {
                    text: qsTr("Zoom +")
                    onPressed: _ohdAction.siyi_zoom(1)
                    onReleased: _ohdAction.siyi_zoom(0)
                    onCanceled: _ohdAction.siyi_zoom(0)
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Button {
                    text: qsTr("Focus -")
                    onPressed: _ohdAction.siyi_focus(-1)
                    onReleased: _ohdAction.siyi_focus(0)
                    onCanceled: _ohdAction.siyi_focus(0)
                }
                Button {
                    text: qsTr("AF")
                    onClicked: _ohdAction.siyi_autofocus()
                }
                Button {
                    text: qsTr("Focus +")
                    onPressed: _ohdAction.siyi_focus(1)
                    onReleased: _ohdAction.siyi_focus(0)
                    onCanceled: _ohdAction.siyi_focus(0)
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                Button {
                    text: qsTr("Photo")
                    onClicked: _ohdAction.siyi_take_photo()
                }
                Button {
                    text: qsTr("Rec")
                    onClicked: _ohdAction.siyi_set_recording(true)
                }
                Button {
                    text: qsTr("Stop")
                    onClicked: _ohdAction.siyi_set_recording(false)
                }
            }
        }

    }
}

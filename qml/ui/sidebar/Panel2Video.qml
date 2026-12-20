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
    id: videoPanel
    override_title: "Video"
    headerIcon: "\uf03d"
    readonly property bool npuLicensed: typeof _fleetControlLte !== "undefined" && _fleetControlLte.npuLicensed

    onNpuLicensedChanged: {
        if (npuLicensed) return
        if (choiceSelector.visible && (choiceSelector.m_parent === detector ||
                choiceSelector.m_parent === detection_model || choiceSelector.m_parent === detection_filter)) {
            choiceSelector.discard_and_close()
            edit_resolution_element.takeover_control()
        }
    }
    property int cameraParamUpdates: _airCameraSettingsModel.update_count
    property bool hasReadoutModes: cameraParamUpdates >= 0 &&
                                  _airCameraSettingsModel.param_int_exists("RK_CAM_MODE")

    property bool hasArducamHdr: cameraParamUpdates >= 0 &&
                                _airCameraSettingsModel.param_int_exists("ARDUCAM_HDR")
    readonly property int airPlatform: _ohdSystemAir.ohd_platform_type
    readonly property bool hasStreamingFormat: cameraParamUpdates >= 0 &&
        !(airPlatform >= 10 && airPlatform <= 13) &&
        _airCameraSettingsModel.param_int_exists("VIDEO_CODEC") &&
        _airCameraSettingsModel.get_ui_metadata("VIDEO_CODEC").cameraSupported === true
    readonly property bool hasScale: hasCameraSwitch("VIDEO_SCALE")
    readonly property bool hasIntraRefresh: hasCameraSwitch("MPP_IR_ENABLE")
    readonly property bool hasCenterRoi: hasCameraSwitch("MPP_ROI_ENABLE")
    readonly property bool hasRotation: cameraParamUpdates >= 0 &&
        _airCameraSettingsModel.param_int_exists("ROTATION_DEG") &&
        _airCameraSettingsModel.get_ui_metadata("ROTATION_DEG").cameraSupported === true
    readonly property bool hasFlip: cameraParamUpdates >= 0 &&
        _airCameraSettingsModel.param_int_exists("ROTATION_FLIP") &&
        _airCameraSettingsModel.get_ui_metadata("ROTATION_FLIP").cameraSupported === true

    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: videoPanel.visible && !_airCameraSettingsModel.has_params_fetched
        onTriggered: _airCameraSettingsModel.ensure_parameters_available()
    }

    function hasCameraSwitch(parameterId) {
        return cameraParamUpdates >= 0 && _ohdSystemAir.is_alive &&
            _airCameraSettingsModel.has_params_fetched &&
            _airCameraSettingsModel.param_int_exists(parameterId)
    }

    function focusAfterStreamingFormat() {
        if (hasIntraRefresh) intra_refresh.takeover_control()
        else focusAfterIntraRefresh()
    }

    function focusAfterIntraRefresh() {
        if (hasCenterRoi) center_roi.takeover_control()
        else focusOrientation()
    }

    function focusBeforeCenterRoi() {
        if (hasIntraRefresh) intra_refresh.takeover_control()
        else focusBeforeIntraRefresh()
    }

    function focusBeforeOrientation() {
        if (hasCenterRoi) center_roi.takeover_control()
        else focusBeforeCenterRoi()
    }


    function focusBeforeIntraRefresh() {
        if (hasStreamingFormat) streaming_format.takeover_control()
        else if (hasScale) scale.takeover_control()
        else focusBeforeScale()
    }

    function focusBeforeScale() {
        if (detection_filter.visible) detection_filter.takeover_control()
        else if (detection_model.visible) detection_model.takeover_control()
        else if (detector.visible) detector.takeover_control()
        else if (object_detection.visible) object_detection.takeover_control()
        else edit_resolution_element.takeover_control()
    }

    function focusAfterDetection() {
        if (hasScale) scale.takeover_control()
        else if (hasStreamingFormat) streaming_format.takeover_control()
        else focusAfterStreamingFormat()
    }

    function focusOrientation() {
        if (hasRotation) rotation_degree.takeover_control()
        else if (hasFlip) rotation_flip.takeover_control()
        else sidebar.regain_control_on_sidebar_stack()
    }

    function takeover_control(){
        if (hasReadoutModes) readout_mode.takeover_control();
        else if (hasArducamHdr) arducam_hdr.takeover_control();
        else edit_resolution_element.takeover_control();
    }

    component CameraSwitch: ActionElement {
        property string parameterId
        signal previousRequested
        signal nextRequested

        readonly property bool enabledOnAir: videoPanel.cameraParamUpdates >= 0 &&
            visible && _airCameraSettingsModel.get_cached_int(parameterId) === 1
        m_displayed_value: enabledOnAir ? "ON" : "OFF"
        inlineToggle: true

        Accessible.role: Accessible.CheckBox
        Accessible.name: m_title
        Accessible.checked: enabledOnAir
        Accessible.onPressAction: toggle()

        function toggle() {
            if (!visible || !videoPanel.hasCameraSwitch(parameterId)) return
            if (_airCameraSettingsModel.ui_is_busy) {
                _qopenhd.show_toast(qsTr("Busy, please try again later"))
                return
            }
            _airCameraSettingsModel.try_set_param_int_async(parameterId, enabledOnAir ? 0 : 1, true)
        }

        onBase_joy_edit_element_clicked: toggle()
        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter ||
                event.key === Qt.Key_Space || event.key === Qt.Key_Right) {
                toggle()
            } else if (event.key === Qt.Key_Up) {
                previousRequested()
            } else if (event.key === Qt.Key_Down) {
                nextRequested()
            } else if (event.key === Qt.Key_Left) {
                sidebar.regain_control_on_sidebar_stack()
            } else {
                return
            }
            event.accepted = true
        }
    }


    Column {
        anchors.top: parent.top
        anchors.topMargin: 0
        spacing: 5

        MavlinkChoiceElement2 {
            id: readout_mode
            visible: videoPanel.hasReadoutModes
            m_title: "Sensor mode"
            m_param_id: "RK_CAM_MODE"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: sidebar.regain_control_on_sidebar_stack()
            onGoto_next: edit_resolution_element.takeover_control()
        }
        Label {
            visible: videoPanel.hasReadoutModes
            width: secondaryUiWidth - 12
            leftPadding: 6
            wrapMode: Text.WordWrap
            color: sidebar.textColor("white")
            font.pixelSize: 12
            text: videoPanel.cameraParamUpdates >= 0 && _airCameraSettingsModel.param_int_exists("RK_FPS_LOCK") &&
                  _airCameraSettingsModel.get_cached_int("RK_FPS_LOCK") === 1 ?
                  qsTr("Exposure is limited by FPS. Lower FPS allows a brighter image.") :
                  qsTr("Sensor mode options supplied by the air unit.")
        }
        MavlinkChoiceElement2 {
            id: arducam_hdr
            visible: videoPanel.hasArducamHdr
            m_title: qsTr("Arducam HDR")
            m_param_id: "ARDUCAM_HDR"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: sidebar.regain_control_on_sidebar_stack()
            onGoto_next: camera_controls.takeover_control()
        }
        Label {
            visible: videoPanel.hasArducamHdr
            width: secondaryUiWidth - 12
            leftPadding: 6
            wrapMode: Text.WordWrap
            color: sidebar.textColor("white")
            font.pixelSize: 12
            text: qsTr("HDR uses three exposures, the full field of view and 30 fps. Manual exposure; experimental ISP tuning.")
        }
        ActionElement {
            id: camera_controls
            visible: videoPanel.hasArducamHdr
            m_title: qsTr("Exposure & color")
            m_displayed_value: qsTr("Open controls")
            function open_controls() {
                sidebar.update_stack_index(3);
                sidebar.handover_joystick_control_to_panel(3);
            }
            onBase_joy_edit_element_clicked: open_controls()
            Keys.onPressed: {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Right) {
                    open_controls(); event.accepted = true;
                } else if (event.key === Qt.Key_Up) {
                    arducam_hdr.takeover_control(); event.accepted = true;
                } else if (event.key === Qt.Key_Down) {
                    edit_resolution_element.takeover_control(); event.accepted = true;
                } else if (event.key === Qt.Key_Left) {
                    sidebar.regain_control_on_sidebar_stack(); event.accepted = true;
                }
            }
        }
        MavlinkChoiceElement2{
            id: edit_resolution_element
            m_title: "Resolution/\nframerate"
            m_param_id: "RESOLUTION_FPS"
            m_settings_model: _airCameraSettingsModel
            override_takes_string_param: true;
            onGoto_previous: {
                if (videoPanel.hasReadoutModes) readout_mode.takeover_control();
                else if (videoPanel.hasArducamHdr) camera_controls.takeover_control();
                else sidebar.regain_control_on_sidebar_stack()
            }
            onGoto_next: {
                if (object_detection.visible) object_detection.takeover_control()
                else videoPanel.focusAfterDetection()
            }
        }
        CameraSwitch {
            id: object_detection
            objectName: "sidebarObjectDetection"
            parameterId: "NPU_DETECT"
            visible: videoPanel.npuLicensed && videoPanel.hasCameraSwitch(parameterId)
            m_title: qsTr("Object detection")
            onPreviousRequested: edit_resolution_element.takeover_control()
            onNextRequested: {
                if (detector.visible) detector.takeover_control()
                else if (detection_model.visible) detection_model.takeover_control()
                else if (detection_filter.visible) detection_filter.takeover_control()
                else videoPanel.focusAfterDetection()
            }
        }
        MavlinkChoiceElement2 {
            id: detector
            visible: object_detection.visible && videoPanel.hasCameraSwitch(m_param_id)
            m_title: qsTr("Detector")
            m_param_id: "NPU_DETECTOR"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: object_detection.takeover_control()
            onGoto_next: {
                if (detection_model.visible) detection_model.takeover_control()
                else if (detection_filter.visible) detection_filter.takeover_control()
                else videoPanel.focusAfterDetection()
            }
        }
        MavlinkChoiceElement2 {
            id: detection_model
            objectName: "sidebarDetectionModel"
            visible: object_detection.visible && videoPanel.hasCameraSwitch(m_param_id) &&
                     (!detector.visible || (videoPanel.cameraParamUpdates >= 0 &&
                         _airCameraSettingsModel.get_cached_int("NPU_DETECTOR") === 0))
            m_title: qsTr("YOLO input size")
            m_param_id: "NPU_MODEL"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: {
                if (detector.visible) detector.takeover_control()
                else object_detection.takeover_control()
            }
            onGoto_next: {
                if (detection_filter.visible) detection_filter.takeover_control()
                else videoPanel.focusAfterDetection()
            }
        }
        MavlinkChoiceElement2 {
            id: detection_filter
            visible: object_detection.visible && videoPanel.hasCameraSwitch(m_param_id)
            m_title: qsTr("Detect")
            m_param_id: "NPU_FILTER"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: {
                if (detection_model.visible) detection_model.takeover_control()
                else if (detector.visible) detector.takeover_control()
                else object_detection.takeover_control()
            }
            onGoto_next: videoPanel.focusAfterDetection()
        }
        MavlinkChoiceElement2 {
            id: scale
            visible: videoPanel.hasScale
            m_title: qsTr("Scale")
            m_param_id: "VIDEO_SCALE"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: videoPanel.focusBeforeScale()
            onGoto_next: {
                if (videoPanel.hasStreamingFormat) streaming_format.takeover_control()
                else videoPanel.focusAfterStreamingFormat()
            }
        }
        MavlinkChoiceElement2 {
            id: streaming_format
            visible: videoPanel.hasStreamingFormat
            m_title: qsTr("Streaming format")
            m_param_id: "VIDEO_CODEC"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: {
                if (videoPanel.hasScale) scale.takeover_control()
                else videoPanel.focusBeforeScale()
            }
            onGoto_next: videoPanel.focusAfterStreamingFormat()
        }
        CameraSwitch {
            id: intra_refresh
            objectName: "sidebarIntraRefresh"
            parameterId: "MPP_IR_ENABLE"
            visible: videoPanel.hasIntraRefresh
            m_title: qsTr("Intra refresh")
            onPreviousRequested: videoPanel.focusBeforeIntraRefresh()
            onNextRequested: videoPanel.focusAfterIntraRefresh()
        }
        CameraSwitch {
            id: center_roi
            objectName: "sidebarCenterRoi"
            parameterId: "MPP_ROI_ENABLE"
            visible: videoPanel.hasCenterRoi
            m_title: qsTr("Center ROI")
            onPreviousRequested: videoPanel.focusBeforeCenterRoi()
            onNextRequested: videoPanel.focusOrientation()
        }

        MavlinkChoiceElement2{
            id: rotation_degree
            visible: videoPanel.hasRotation
            m_title: qsTr("Rotation")
            m_param_id: "ROTATION_DEG"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: videoPanel.focusBeforeOrientation()
            onGoto_next: {
                if (videoPanel.hasFlip) rotation_flip.takeover_control()
                else sidebar.regain_control_on_sidebar_stack()
            }
        }
        MavlinkChoiceElement2{
            id: rotation_flip
            visible: videoPanel.hasFlip
            m_title: qsTr("Mirror / flip")
            m_param_id: "ROTATION_FLIP"
            m_settings_model: _airCameraSettingsModel
            onGoto_previous: {
                if (videoPanel.hasRotation) rotation_degree.takeover_control()
                else videoPanel.focusBeforeOrientation()
            }
            onGoto_next: {
                sidebar.regain_control_on_sidebar_stack()
            }
        }
    }
}


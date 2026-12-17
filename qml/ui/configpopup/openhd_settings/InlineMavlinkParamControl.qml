import "../MenuTypography.js" as MenuTypography
import QtQuick 2.12
import QtQuick.Controls 2.12

FocusScope {
    id: root
    property var settingsModel
    property string paramId: ""
    property int valueType: 0
    property var paramValue
    property string displayValue: ""
    property bool readOnly: false
    property bool busy: false
    property bool compact: false
    property bool preferStepper: false
    property var stageChange: null
    property var minimumOverride: undefined
    property var maximumOverride: undefined
    // Values which are documented globally but unsupported by the active hardware.
    property var blockedEnumValues: []

    readonly property bool isInteger: valueType === 0
    readonly property bool cameraInteger: paramId === "ISP_EXPOSURE_US" || paramId === "ISP_GAIN"
                                          || paramId === "ISP_WB_K" || paramId === "ISP_GAMMA"
    // A prepared page may have been built from fallback labels before the
    // camera metadata arrived. Refresh a stale model once on entry, without
    // rebuilding open combo boxes for every telemetry update.
    property int enumRevision: -1
    function syncEnumRevision() {
        if (settingsModel && typeof settingsModel.update_count === "number")
            enumRevision = settingsModel.update_count
    }
    Component.onCompleted: syncEnumRevision()
    onVisibleChanged: if (visible) syncEnumRevision()
    readonly property var enumOptions: {
        var revision = enumRevision
        if (!settingsModel || !paramId) return null
        if (isInteger) {
            if (!settingsModel.int_param_has_enum_keys_values(paramId)) return null
            return {keys: settingsModel.int_param_get_enum_keys(paramId),
                    values: settingsModel.int_param_get_enum_values(paramId)}
        }
        if (!settingsModel.string_param_has_enum(paramId)) return null
        return {keys: settingsModel.string_param_get_enum_keys(paramId),
                values: settingsModel.string_param_get_enum_values(paramId)}
    }
    readonly property bool hasEnum: enumOptions !== null
    readonly property var rawEnumKeys: hasEnum ? enumOptions.keys : []
    readonly property var rawEnumValues: hasEnum ? enumOptions.values : []
    readonly property var enumKeys: filteredEnumPart(true)
    readonly property var enumValues: filteredEnumPart(false)

    function valueBlocked(value) {
        for (var i = 0; i < blockedEnumValues.length; ++i)
            if (String(blockedEnumValues[i]) === String(value)) return true
        return false
    }
    function filteredEnumPart(keys) {
        var result = []
        for (var i = 0; i < rawEnumValues.length; ++i) {
            var value = rawEnumValues[i]
            if (valueBlocked(value)) continue
            var label = rawEnumKeys[i]
            if (paramId === "VIDEO_CODEC") {
                if (Number(value) === 0) label = "H.264"
                if (Number(value) === 1) label = "H.265"
            }
            result.push(keys ? label : value)
        }
        return result
    }

    function valueIndex() {
        for (var i = 0; i < enumValues.length; ++i) {
            if (String(enumValues[i]) === String(paramValue))
                return i
        }
        return -1
    }
    function warnIfNeeded() {
        var warning = settingsModel.get_warning_before_safe(paramId)
        if (warning !== "")
            _messageBoxInstance.set_text_and_show(warning)
    }
    function commitInt(value) {
        if (stageChange) {
            stageChange(Number(value))
            return
        }
        warnIfNeeded()
        settingsModel.try_set_param_int_async(paramId, Number(value), true)
    }
    function commitString(value) {
        if (stageChange) {
            stageChange(String(value))
            return
        }
        warnIfNeeded()
        settingsModel.try_set_param_string_async(paramId, String(value), true)
    }
    function gainFocus() {
        if (editorLoader.item)
            editorLoader.item.forceActiveFocus()
    }

    Loader {
        id: editorLoader
        anchors.fill: parent
        sourceComponent: root.readOnly ? readOnlyEditor
                                      : (root.isInteger && root.paramId === "ETH_LINK_EN" ? ethernetToggleEditor : root.hasEnum && !root.preferStepper && !root.cameraInteger ? enumEditor
                                                      : (root.isInteger ? integerEditor : stringEditor))
    }

    Component {
        id: ethernetToggleEditor
        Switch {
            id: ethernetToggle
            objectName: "ethernetLinkToggle"
            checked: Number(root.paramValue) !== 0
            enabled: !root.busy
            onToggled: root.commitInt(checked ? 1 : 0)
            Accessible.name: qsTr("Ethernet link")
            indicator: Rectangle {
                implicitWidth: 38; implicitHeight: 22
                x: ethernetToggle.width - width; y: (ethernetToggle.height - height) / 2
                radius: 11
                color: ethernetToggle.checked ? settings_form.accentColor : settings_form.lineColor
                opacity: ethernetToggle.enabled ? 1 : 0.5
                Rectangle {
                    width: 18; height: 18; radius: 9; y: 2
                    x: ethernetToggle.checked ? parent.width - width - 2 : 2
                    color: "white"
                }
            }
        }
    }

    Component {
        id: enumEditor
        CompactLinkComboBox {
            objectName: "parameterEnumEditor"
            compact: root.compact
            model: root.enumKeys
            currentIndex: root.valueIndex()
            displayText: currentIndex >= 0 ? String(root.enumKeys[currentIndex]) : root.displayValue
            enabled: !root.busy
            popupWidth: Math.max(width, root.compact ? 176 : 260)
            onActivated: function(index) {
                if (index < 0 || index >= root.enumValues.length)
                    return
                if (root.isInteger)
                    root.commitInt(root.enumValues[index])
                else
                    root.commitString(root.enumValues[index])
            }
        }
    }

    Component {
        id: integerEditor
        SpinBox {
            id: spin
            objectName: root.compact ? "portNumberEditor" : ""
            from: root.minimumOverride !== undefined ? Number(root.minimumOverride) : root.settingsModel.int_param_has_min_max(root.paramId)
                  ? root.settingsModel.int_param_get_min_value(root.paramId) : 0
            to: root.maximumOverride !== undefined ? Number(root.maximumOverride) : root.settingsModel.int_param_has_min_max(root.paramId)
                ? root.settingsModel.int_param_get_max_value(root.paramId) : 2147483647
            value: Number(root.paramValue)
            editable: true
            enabled: !root.busy
            font.pixelSize: MenuTypography.body; font.family: MenuTypography.family
            onValueModified: root.commitInt(value)
            textFromValue: function(value, locale) { return String(value) }
            valueFromText: function(text, locale) { return Number(text) }
            leftPadding: 28; rightPadding: 28
            Binding on topPadding { when: root.compact; value: 0 }
            Binding on bottomPadding { when: root.compact; value: 0 }
            contentItem: TextInput {
                text: spin.textFromValue(spin.value, spin.locale)
                font: spin.font; color: settings_form.primaryText
                horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                readOnly: !spin.editable; validator: spin.validator
                inputMethodHints: Qt.ImhFormattedNumbersOnly
            }
            background: Rectangle {
                radius: 7
                color: root.compact ? settings_form.panelBackgroundRaised : settings_form.panelBackground
                border.color: spin.activeFocus ? settings_form.accentColor : settings_form.lineColor
            }
            up.indicator: Item {
                x: spin.width - width; width: 28; height: spin.height
                Text { anchors.centerIn: parent; text: "+"; color: root.compact && spin.up.enabled ? settings_form.accentColor : spin.up.enabled ? settings_form.primaryText : settings_form.secondaryText; font.pixelSize: MenuTypography.sectionTitle }
            }
            down.indicator: Item {
                width: 28; height: spin.height
                Text { anchors.centerIn: parent; text: root.compact ? "−" : "-"; color: root.compact && spin.down.enabled ? settings_form.accentColor : spin.down.enabled ? settings_form.primaryText : settings_form.secondaryText; font.pixelSize: MenuTypography.sectionTitle }
            }
        }
    }

    Component {
        id: stringEditor
        TextField { verticalAlignment: TextInput.AlignVCenter; leftPadding: 12; rightPadding: 12; topPadding: 6; bottomPadding: 6;
            id: field
            text: String(root.paramValue)
            enabled: !root.busy
            selectByMouse: true
            font.pixelSize: MenuTypography.body; font.family: MenuTypography.family
            color: settings_form.primaryText
            onEditingFinished: {
                if (text !== String(root.paramValue))
                    root.commitString(text)
            }
            background: Rectangle {
                radius: 7
                color: settings_form.panelBackgroundRaised
                border.color: field.activeFocus ? settings_form.accentColor : settings_form.lineColor
                border.width: field.activeFocus ? 2 : 1
            }
        }
    }

    Component {
        id: readOnlyEditor
        Rectangle {
            color: settings_form.panelBackgroundRaised
            radius: 7
            border.color: settings_form.lineColor
            Text {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                text: root.displayValue
                color: settings_form.secondaryText
                font.pixelSize: MenuTypography.body; font.family: MenuTypography.family
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideLeft
            }
        }
    }
}

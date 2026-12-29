import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import "../MenuTypography.js" as Typography

Rectangle {
    id: root
    objectName: "waveLinkCard"
    property var host
    property int cardIndex: -1
    property bool keyboardSelected: false
    property var sample: ({})
    property var receiver
    function radioLine(name, d) {
        if (!d || !d.channel) return ""
        var parts = [name + " · " + qsTr("CH %1").arg(d.channel)]
        if (d.appRejected) parts.push(qsTr("OpenHD rejected %1").arg(d.appRejected))
        if (d.videoExpired) parts.push(qsTr("Video expired %1").arg(d.videoExpired))
        if (d.videoCongested) parts.push(qsTr("Video congestion %1").arg(d.videoCongested))
        if (d.busy) parts.push(qsTr("TX busy %1").arg(d.busy))
        if (d.expired) parts.push(qsTr("TX expired %1").arg(d.expired))
        if (d.driver) parts.push(qsTr("Driver errors %1").arg(d.driver))
        if (d.other) parts.push(qsTr("Other TX errors %1").arg(d.other))
        if (d.rxDrops) parts.push(qsTr("Local RX drops %1").arg(d.rxDrops))
        // USB failures can overlap driver errors. Never sum them.
        if (d.usbFailed) parts.push(qsTr("USB errors %1").arg(d.usbFailed))
        return parts.join(" · ")
    }
    property var transmitter
    property var air
    property var ground
    property bool airAlive: false
    property bool groundAlive: false
    property bool preview: false
    property color ink: "#eef4fa"
    property color muted: "#a7b6c4"
    property color panel: "#172331"
    property color edge: "#344454"
    property color accent: "#48cfbf"
    property color good: "#73d79d"
    readonly property bool live: !!sample && sample.cards !== undefined
    readonly property var rows: live ? sample.cards : []
    readonly property int revision: (air ? air.update_count : 0) + (ground ? ground.update_count : 0)
    readonly property int activeCards: rows.filter(function(c) { return c.fresh }).length
    readonly property int smart: transmitter && transmitter.link_smart >= 0 ? transmitter.link_smart : read(air, "WAVE_SMART")
    readonly property int channel: read(ground, "WAVE_CUR_CH")
    readonly property int parity: transmitter && transmitter.link_parity >= 0 ? transmitter.link_parity : read(air, "WAVE_CUR_FEC")
    readonly property string profile: live && sample.mcs !== undefined
                                      ? "MCS " + sample.mcs + " · " + sample.width + " MHz" : "—"
    function read(source, key) {
        revision
        if (!source || !(source === air ? airAlive : groundAlive) || !source.param_int_exists(key)) return -1
        return source.get_cached_int(key)
    }
    function fetch(source) {
        if (source === air && live && sample.passive) return
        if (source && !preview && source.system_is_alive() && !source.has_params_fetched && !source.ui_is_busy)
            source.ensure_parameters_available()
    }
    onAirAliveChanged: fetch(air)
    onGroundAliveChanged: fetch(ground)
    onAirChanged: fetch(air)
    onGroundChanged: fetch(ground)
    function gainFocus() { expand.forceActiveFocus() }
    function toggle() {
        if (host) {
            if (host.expandedCardIndex === cardIndex) host.collapseCard(cardIndex)
            else host.enterCard(cardIndex)
        } else localExpanded = !localExpanded
    }
    property bool localExpanded: false
    readonly property bool expanded: host ? host.expandedCardIndex === cardIndex : localExpanded
    implicitHeight: body.implicitHeight + 28
    radius: 10
    color: panel
    border.color: keyboardSelected ? accent : edge
    Keys.onEscapePressed: if (expanded) toggle()

    ColumnLayout {
        id: body
        width: parent.width - 28
        x: 14; y: 14
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                implicitWidth: 8; implicitHeight: 8; radius: 4
                color: root.activeCards ? root.good : root.muted
            }
            Text {
                text: "OpenHD Wave"
                color: root.ink; font.family: Typography.family
                font.bold: true; font.pixelSize: 17
                Layout.fillWidth: true; elide: Text.ElideRight
            }
            Text {
                text: root.smart === 1 ? "SmartLink" : root.smart === 0 ? qsTr("Manual") : ""
                color: root.accent; font.bold: true; font.pixelSize: Typography.body
            }
            ToolButton {
                id: expand
                objectName: "waveExpand"
                text: root.expanded ? qsTr("Close") : qsTr("Settings")
                font.pixelSize: Typography.body
                Layout.preferredHeight: Typography.controlHeight
                contentItem: Text {
                    text: expand.text; color: root.accent; font: expand.font
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 6; color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.1)
                    border.color: expand.activeFocus ? root.accent : "transparent"
                }
                onClicked: root.toggle()
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: width < 440 ? 2 : 4
            columnSpacing: 8; rowSpacing: 10
            Repeater {
                model: [
                    {label: qsTr("RX profile"), value: root.profile},
                    {label: qsTr("Pre-FEC loss"), value: root.live && root.sample.loss !== undefined ? root.sample.loss.toFixed(2) + " %" : "—"},
                    {label: qsTr("FEC recovered"), value: root.live ? root.sample.recovered : "—"},
                    {label: qsTr("Channel"), value: root.channel > 0 ? root.channel : "—"}
                ]
                ColumnLayout {
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    spacing: 3
                    Text { text: modelData.label; color: root.muted; font.pixelSize: Typography.helper; elide: Text.ElideRight; Layout.fillWidth: true }
                    Text { text: modelData.value; color: root.ink; font.bold: true; font.pixelSize: 16; minimumPixelSize: 10; fontSizeMode: Text.HorizontalFit; Layout.fillWidth: true }
                }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.edge }
        Repeater {
            model: [root.radioLine(qsTr("Air"), root.transmitter && root.transmitter.wave_radio),
                    root.radioLine(qsTr("Ground"), root.receiver && root.receiver.wave_radio)]
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: modelData
                wrapMode: Text.Wrap
                color: root.muted
                font.pixelSize: Typography.helper
            }
        }
        Text {
            visible: !root.live || !root.activeCards
            text: !root.live ? qsTr("Waiting for Ground telemetry") : qsTr("No recent radio packets")
            color: root.muted; font.pixelSize: Typography.body
        }
        Repeater {
            model: root.rows
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "RX " + (index + 1); color: modelData.fresh ? root.ink : root.muted; font.bold: true; font.pixelSize: Typography.body }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 5; radius: 3; color: root.edge
                        Rectangle {
                            height: parent.height; radius: 3; color: root.accent
                            width: modelData.rssi === undefined ? 0 : parent.width * Math.min(1, Math.max(0, (modelData.rssi + 100) / 65))
                        }
                    }
                    Text {
                        text: modelData.rssi !== undefined ? "RSSI " + modelData.rssi + " dBm" : "RSSI —"
                        color: root.ink; font.pixelSize: Typography.body
                    }
                    Text {
                        text: "SNR " + (modelData.snr !== undefined ? modelData.snr + " dB" : "—")
                        color: root.muted; font.pixelSize: Typography.body
                    }
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: !modelData.fresh ? qsTr("No recent packets") :
                        qsTr("%1 received · %2 video · %3 parity").arg(modelData.seen).arg(modelData.video).arg(modelData.parity)
                    color: root.muted; font.pixelSize: Typography.helper
                }
            }
        }
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: qsTr("Loss over the last second. Packet counts and FEC recovery cover this session.")
                  + (root.parity >= 0 ? " " + qsTr("Active parity %1").arg(root.parity) : "")
            color: root.muted; font.pixelSize: Typography.helper
        }
        ColumnLayout {
            visible: root.expanded
            Layout.fillWidth: true
            spacing: 6
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.edge }
            Repeater {
                model: [
                    {key:"V_AUTO_BITRATE", title:"SmartLink", toggle:true},
                    {key:"WAVE_MCS", title:root.smart === 1 ? qsTr("MCS ceiling") : qsTr("Manual MCS")},
                    {key:"WAVE_FEC", title:qsTr("Manual parity")},
                    {key:"WAVE_MAX_KBITS", title:qsTr("Limit (kbit/s)")},
                    {key:"WAVE_LOSS_BP", title:qsTr("Loss tolerance (100 = 1%)")},
                    {key:"WAVE_PWR_IDX", title:qsTr("Air power index")},
                    {key:"WAVE_PWR_IDX", title:qsTr("Ground power index"), local:true},
                    {key:"WAVE_CHANNEL", title:qsTr("Requested channel"), local:true}
                ]
                RowLayout {
                    id: field
                    readonly property var source: modelData.local ? root.ground : root.air
                    readonly property int cached: root.read(source, modelData.key)
                    readonly property var meta: {
                        root.revision
                        return cached >= 0 ? source.get_ui_metadata(modelData.key) : ({})
                    }
                    visible: cached >= 0 && (!modelData.toggle || root.read(root.air, "WAVE_MAX_KBITS") >= 0)
                    enabled: visible && !root.preview && (modelData.local || !root.live || !root.sample.passive) && !source.ui_is_busy && !meta.readOnly
                             && meta.control !== "unsupported" && !(root.smart === 1 && modelData.key === "WAVE_FEC")
                    opacity: enabled ? 1 : 0.6
                    Layout.fillWidth: true
                    function commit(n) {
                        if (enabled && n !== cached) source.try_set_param_int_async(modelData.key, n, true)
                    }
                    Text { text: modelData.title; color: root.ink; font.pixelSize: Typography.body; Layout.fillWidth: true; wrapMode: Text.Wrap }
                    Switch {
                        objectName: "switch_" + modelData.key
                        visible: !!modelData.toggle
                        checked: field.cached === 1
                        onClicked: { field.commit(checked ? 1 : 0); checked = Qt.binding(function() {return field.cached === 1}) }
                    }
                    TextField {
                        id: editor
                        objectName: "edit_" + modelData.key
                        visible: !modelData.toggle
                        Layout.preferredWidth: 92
                        Layout.preferredHeight: Typography.controlHeight
                        color: root.ink; selectionColor: root.accent
                        selectedTextColor: root.panel
                        background: Rectangle {
                            color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.04)
                            radius: 6
                            border.color: editor.activeFocus ? root.accent : root.edge
                        }
                        horizontalAlignment: Text.AlignRight
                        font.pixelSize: Typography.body
                        inputMethodHints: Qt.ImhDigitsOnly
                        validator: IntValidator {
                            bottom: field.meta.minimum === undefined ? 0 : field.meta.minimum
                            top: field.meta.maximum === undefined ? 30000 : field.meta.maximum
                        }
                        Binding { target: editor; property: "text"; value: String(field.cached); when: !editor.activeFocus }
                        onAccepted: { if (acceptableInput) field.commit(Number(text)); focus = false }
                        onActiveFocusChanged: if (activeFocus) {
                            selectAll()
                            if (root.host) root.host.ensureItemVisible(editor)
                        }
                    }
                }
            }
            Text {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: root.muted; font.pixelSize: Typography.helper
                text: qsTr("Press Enter to apply. A channel change can briefly interrupt video.")
            }
        }
    }
}

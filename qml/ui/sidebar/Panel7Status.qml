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
import "../configpopup/status" as StatusDialogs
import "../configpopup/status/SystemHealth.js" as SystemHealth

SideBarBasePanel {
    id: statusPanel
    override_title: "Status"
    headerIcon: "\uf21e"

    readonly property var air: _ohdSystemAir
    readonly property var ground: _ohdSystemGround
    readonly property bool flightControllerOnline: _fcMavlinkSystem.is_alive
    readonly property bool airShutdownAvailable: air.is_alive && !_fcMavlinkSystem.armed
    readonly property color mutedText: sidebar.textColor("#acbfd1")
    readonly property color onlineColor: "#62e6a8"

    function takeover_control() {
        if (shutdownButton.enabled) {
            shutdownButton.forceActiveFocus()
            ensure_body_item_visible(shutdownButton)
        }
    }

    StatusDialogs.DeferredStatusDialog {
        id: airShutdownDialog
        objectName: "sidebarAirShutdownDialog"
        sourceComponent: StatusDialogs.PowerActionDialoque {
            confirmationAllowed: statusPanel.airShutdownAvailable
            closeOrigin: function() { sidebar.close() }
        }
    }

    ColumnLayout {
        x: 24
        y: 14
        width: parent.width - 48
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Repeater {
                model: [statusPanel.air, statusPanel.ground]

                Rectangle {
                    id: unitCard
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 130
                    radius: 14
                    color: sidebar.controlColor("#213548", 0.72)
                    border.color: "#365169"

                    readonly property var unit: modelData
                    readonly property bool online: unit.is_alive
                    readonly property bool hasTemp: online && unit.curr_soc_temp_degree > 0
                    readonly property bool hasCpu: online && unit.curr_cpuload_perc >= 0
                        && unit.curr_cpuload_perc <= 100 && (unit.onboard_uptime_ms >= 0 || hasTemp)
                    readonly property var health: SystemHealth.evaluate(unit, index === 1, settings)
                    readonly property color statusColor: !online ? statusPanel.mutedText
                        : health.severity === 2 ? "#ff9292"
                        : health.severity === 1 ? "#ffcb76" : statusPanel.onlineColor

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 4
                        Label {
                            text: index === 0 ? qsTr("Air unit") : qsTr("Ground unit")
                            font.pixelSize: 22
                            font.weight: Font.DemiBold
                            color: sidebar.textColor("#f2f8ff")
                        }
                        Label {
                            Layout.fillWidth: true
                            text: !unitCard.online ? qsTr("Offline")
                                : unitCard.health.severity === 2 ? qsTr("Warning")
                                : unitCard.health.severity === 1 ? qsTr("Caution") : qsTr("Online")
                            color: unitCard.statusColor
                            font.pixelSize: 19
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            text: {
                                if (!unitCard.online) return "\u2014"
                                var metrics = []
                                if (unitCard.hasTemp) metrics.push(qsTr("%1 \u00b0C").arg(unitCard.unit.curr_soc_temp_degree))
                                if (unitCard.hasCpu) metrics.push(qsTr("%1% CPU").arg(unitCard.unit.curr_cpuload_perc))
                                return metrics.length ? metrics.join("  \u00b7  ") : qsTr("No readings yet")
                            }
                            font.pixelSize: 18
                            color: statusPanel.mutedText
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 68
            radius: 12
            color: sidebar.controlColor("#1a2b3b", 0.62)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 16

                Repeater {
                    model: [
                        { label: qsTr("Downlink signal"),
                          value: statusPanel.ground.is_alive && statusPanel.ground.current_rx_rssi > -128 && statusPanel.ground.current_rx_rssi < 0
                              ? qsTr("%1 dBm").arg(statusPanel.ground.current_rx_rssi) : "\u2014" },
                        { label: qsTr("Packet loss"),
                          value: statusPanel.ground.is_alive && statusPanel.ground.curr_rx_packet_loss_perc >= 0 && statusPanel.ground.curr_rx_packet_loss_perc <= 100
                              ? qsTr("%1%").arg(statusPanel.ground.curr_rx_packet_loss_perc) : "\u2014" }
                    ]

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        spacing: 1
                        Label {
                            Layout.fillWidth: true
                            text: modelData.label
                            color: statusPanel.mutedText
                            font.pixelSize: 17
                            elide: Text.ElideRight
                        }
                        Label {
                            text: modelData.value
                            color: sidebar.textColor("#f2f8ff")
                            font.pixelSize: 21
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            Label {
                Layout.fillWidth: true
                text: qsTr("Flight controller")
                color: sidebar.textColor("#e5eef7")
                font.pixelSize: 20
                elide: Text.ElideRight
            }
            Rectangle {
                width: 8
                height: 8
                radius: 4
                color: statusPanel.flightControllerOnline ? statusPanel.onlineColor : statusPanel.mutedText
            }
            Label {
                text: statusPanel.flightControllerOnline ? qsTr("Online") : qsTr("Offline")
                color: statusPanel.flightControllerOnline ? statusPanel.onlineColor : statusPanel.mutedText
                font.pixelSize: 19
            }
        }

        Button {
            id: shutdownButton
            objectName: "sidebarAirShutdown"
            Layout.fillWidth: true
            Layout.preferredHeight: 52
            text: qsTr("Shut down air unit")
            enabled: statusPanel.airShutdownAvailable
            font.pixelSize: 20
            font.weight: Font.DemiBold

            onClicked: airShutdownDialog.open("open_dialoque", [1, false])
            Keys.onUpPressed: sidebar.regain_control_on_sidebar_stack()
            Keys.onDownPressed: sidebar.regain_control_on_sidebar_stack()
            Keys.onLeftPressed: sidebar.regain_control_on_sidebar_stack()
            Keys.onRightPressed: clicked()
            Keys.onReturnPressed: clicked()
            Keys.onEnterPressed: clicked()

            background: Rectangle {
                radius: 12
                color: shutdownButton.down || shutdownButton.activeFocus ? sidebar.highlightFill("#235778", "#203b53", 1.16)
                    : sidebar.controlColor("#203b53", 1)
                border.color: shutdownButton.activeFocus ? sidebar.highlightColor("#71d4ff") : "#395c77"
                border.width: shutdownButton.activeFocus ? 2 : 1
            }
            contentItem: Label {
                text: shutdownButton.text
                font: shutdownButton.font
                color: shutdownButton.enabled ? sidebar.textColor("#e7f6ff") : statusPanel.mutedText
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}

import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import QtQuick.Window 2.12
import "../elements"

BaseWidget {
    id: alertWidget

    property var groups: []
    property int bottomInset: 10

    readonly property color defaultBackground: "#17181e"
    readonly property color defaultText: "#fffefe"
    readonly property color defaultWarning: "#ffc64c"
    readonly property color defaultCritical: "#ff6268"
    property color alertTextColor: settings.value("message_alert_widget_text_color", defaultText)
    property color alertWarningColor: settings.value("message_alert_widget_warning_color", defaultWarning)
    property color alertCriticalColor: settings.value("message_alert_widget_critical_color", defaultCritical)

    readonly property real panelScale: 0.60 * Math.min(3, Math.max(0.5, bw_current_scale))
    readonly property real widthLimit: Math.min(parent.width * 0.65,
        Math.max(0, parent.width - (dragging ? 0 : Math.max(anchors.leftMargin, anchors.rightMargin))))
    readonly property real availableAbove: Math.max(0, y)
    readonly property real availableBelow: Math.max(0, parent.height - y - height)

    objectName: "osdAlertWidget"
    widgetIdentifier: "message_alert_widget"
    bw_verbose_name: qsTr("Log messages")
    bw_current_scale: settings.value(bw_scale_identifier, settings.message_hud_size_percent / 100)
    bw_current_background_color: settings.value(bw_background_color_identifier, defaultBackground)

    defaultAlignment: 3
    defaultXOffset: Math.min(32, parent.width * 0.05)
    defaultYOffset: bottomInset
    hasWidgetDetail: true
    widgetDetailHeight: Math.min(370, Window.window ? Window.window.height - 20 : 370)
    m_show_grid_when_dragging: true
    widgetPreviewContent: messagePanel
    widgetPreviewRect: previewBoundsFor(messagePanel)
    z: 20

    width: Math.min(widthLimit, panelScale * (messagePanel.minimal
        ? messagePanel.compactWidth : messagePanel.implicitWidth))
    height: panelScale * (messagePanel.minimal ? messagePanel.barHeight : messagePanel.implicitHeight)
    visible: settings.show_message_hud && settings.show_widgets && (messagePanel.hasAlerts || dragging)

    onAlertTextColorChanged: saveColor("message_alert_widget_text_color", alertTextColor)
    onAlertWarningColorChanged: saveColor("message_alert_widget_warning_color", alertWarningColor)
    onAlertCriticalColorChanged: saveColor("message_alert_widget_critical_color", alertCriticalColor)
    onDraggingChanged: if (dragging) messagePanel.closeDetails()
    onWidgetTapped: {
        if (messagePanel.minimal)
            messagePanel.toggleDetails()
        else
            openWidgetSettings()
    }

    function saveColor(key, value) {
        settings.setValue(key, value.toString())
        settings.sync()
    }

    function openWidgetSettings() {
        messagePanel.closeDetails()
        widgetDetail.open()
    }

    function moveTo(horizontal, vertical) {
        settings.setValue(hCenterIdentifier, false)
        settings.setValue(vCenterIdentifier, false)
        resetAnchors()
        x = Math.max(0, Math.min(horizontal, parent.width - width))
        y = Math.max(0, Math.min(vertical, parent.height - height))
        saveAlignment()
        loadAlignment()
    }

    function resetWidgetSettings() {
        bw_set_current_scale(1)
        bw_set_current_opacity(1)
        bw_current_background_color = defaultBackground
        alertTextColor = defaultText
        alertWarningColor = defaultWarning
        alertCriticalColor = defaultCritical
        settings.setValue(hCenterIdentifier, false)
        settings.setValue(vCenterIdentifier, false)
        settings.setValue(alignmentIdentifier, defaultAlignment)
        settings.setValue(xOffsetIdentifier, defaultXOffset)
        settings.setValue(yOffsetIdentifier, defaultYOffset)
        settings.sync()
        loadAlignment()
    }

    MessageHUD {
        id: messagePanel
        width: alertWidget.widthLimit > 0
            ? Math.min(implicitWidth, alertWidget.widthLimit / alertWidget.panelScale) : 0
        maximumHeight: alertWidget.parent.height * 0.20 / alertWidget.panelScale
        transformOrigin: Item.TopLeft
        scale: alertWidget.panelScale
        opacity: alertWidget.bw_current_opacity
        preview: alertWidget.widgetGalleryPreview
        groups: alertWidget.groups
        minimal: settings.message_hud_minimal
        textFamily: settings.font_text
        backgroundColor: alertWidget.bw_current_background_color
        textColor: alertWidget.alertTextColor
        warningColor: alertWidget.alertWarningColor
        criticalColor: alertWidget.alertCriticalColor
        handlePointer: false
        alertPopup: alertList
    }

    Popup {
        id: alertList
        objectName: "osdAlertListPopup"

        readonly property bool openBelow: alertWidget.availableBelow > alertWidget.availableAbove
        readonly property real gap: 4
        parent: alertWidget
        width: Math.min(350 * alertWidget.panelScale, alertWidget.parent.width * 0.65)
        height: alertListContent.implicitHeight * alertWidget.panelScale
        x: Math.min(0, alertWidget.parent.width - alertWidget.x - width)
        y: openBelow ? alertWidget.height + gap : -height - gap
        padding: 0
        focus: true
        closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape
        background: null

        contentItem: Item {
            MessageHUD {
                id: alertListContent
                width: alertList.width / alertWidget.panelScale
                height: implicitHeight
                maximumHeight: Math.max(0, Math.min(alertWidget.parent.height * 0.34,
                    (alertList.openBelow ? alertWidget.availableBelow : alertWidget.availableAbove)
                        - alertList.gap)) / alertWidget.panelScale
                groups: alertList.visible ? alertWidget.groups : []
                minimal: false
                transformOrigin: Item.TopLeft
                scale: alertWidget.panelScale
                opacity: alertWidget.bw_current_opacity
                textFamily: messagePanel.textFamily
                backgroundColor: messagePanel.backgroundColor
                textColor: messagePanel.textColor
                warningColor: messagePanel.warningColor
                criticalColor: messagePanel.criticalColor
            }
        }
    }

    widgetDetailComponent: ScrollView {
        clip: true
        contentWidth: availableWidth
        contentHeight: options.implicitHeight
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.horizontal.opacity: 0

        ColumnLayout {
            id: options
            width: parent.width
            spacing: 6

            BaseWidgetDefaultUiControlElements {
                Layout.fillWidth: true
                show_background_color: true
                background_color_target: alertWidget
                additional_colors: [
                    {label: qsTr("Text Color"), propertyName: "alertTextColor", objectName: "alertTextColorSwatch"},
                    {label: qsTr("Warning Color"), propertyName: "alertWarningColor", objectName: "alertWarningColorSwatch"},
                    {label: qsTr("Critical Color"), propertyName: "alertCriticalColor", objectName: "alertCriticalColorSwatch"}
                ]
            }

            RowLayout {
                Layout.fillWidth: true
                Label { text: qsTr("Display"); color: "white"; Layout.fillWidth: true }
                DarkComboBox {
                    objectName: "messageHudDisplayMode"
                    Accessible.name: qsTr("Log display mode")
                    model: [qsTr("Detailed"), qsTr("Icons only")]
                    currentIndex: settings.message_hud_minimal ? 1 : 0
                    onActivated: settings.message_hud_minimal = currentIndex === 1
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Label { text: qsTr("Horizontal position"); color: "white"; Layout.fillWidth: true }
                SpinBox {
                    objectName: "alertHorizontalPosition"
                    Accessible.name: qsTr("Horizontal position")
                    from: 0
                    to: Math.max(0, Math.floor(alertWidget.parent.width - alertWidget.width))
                    value: Math.round(alertWidget.x)
                    editable: true
                    onValueModified: alertWidget.moveTo(value, alertWidget.y)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Label { text: qsTr("Vertical position"); color: "white"; Layout.fillWidth: true }
                SpinBox {
                    objectName: "alertVerticalPosition"
                    Accessible.name: qsTr("Vertical position")
                    from: 0
                    to: Math.max(0, Math.floor(alertWidget.parent.height - alertWidget.height))
                    value: Math.round(alertWidget.y)
                    editable: true
                    onValueModified: alertWidget.moveTo(alertWidget.x, value)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Button { text: qsTr("Reset"); onClicked: alertWidget.resetWidgetSettings() }
                Item { Layout.fillWidth: true }
                Button { text: qsTr("Done"); onClicked: alertWidget.widgetDetail.close() }
            }
        }
    }
}

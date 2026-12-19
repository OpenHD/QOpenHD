import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Shapes 1.12

Item {
    id: panel

    property var groups: []
    property string textFamily
    property bool preview: false
    property bool minimal: true
    property real maximumHeight: 240
    property bool detailsOpen: false
    property bool handlePointer: true
    property Popup alertPopup: null
    property color backgroundColor: "#17181e"
    property color textColor: "#fffefe"
    property color warningColor: "#ffc64c"
    property color criticalColor: "#ff6268"

    readonly property real compactWidth: compactTray.implicitWidth
    readonly property bool alertListOpen: alertPopup ? alertPopup.visible : detailsOpen

    readonly property var displayedGroups: preview ? [{
        id: "arming", title: qsTr("Unable to Arm"), icon: "lock", level: 3,
        messages: [{text: qsTr("Compass not calibrated"), icon: "compass", level: 3},
                   {text: qsTr("No GPS Fix"), icon: "gps", level: 3}]
    }, {
        id: "power", title: qsTr("Power"), icon: "battery", level: 4,
        messages: [{text: qsTr("Low Battery"), icon: "battery", level: 4}]
    }, {
        id: "video", title: qsTr("Video"), icon: "video", level: 4,
        messages: [{text: qsTr("Video Link Weak"), icon: "video", level: 4}]
    }] : groups
    readonly property bool hasAlerts: displayedGroups.length > 0
    readonly property bool showList: hasAlerts && (!minimal || detailsOpen)
    readonly property real barHeight: minimal ? 40 : 0
    readonly property real listGap: minimal && showList ? 6 : 0
    readonly property real listHeight: showList
        ? Math.min(contents.height + 14, Math.max(0, maximumHeight - barHeight - listGap)) : 0

    readonly property var compactAlerts: {
        if (!minimal)
            return []
        var icons = []
        displayedGroups.forEach(function(group) {
            var arming = group.id === "arming"
            if (arming)
                icons.push({icon: "lock", arming: true, header: true,
                            level: group.level, description: group.title})
            group.messages.forEach(function(message) {
                icons.push({icon: message.icon, arming: arming, header: false,
                            level: message.level, description: message.text})
            })
        })
        return icons
    }

    objectName: "osdMessagePanel"
    implicitWidth: showList ? Math.max(350, compactTray.implicitWidth) : compactTray.implicitWidth
    implicitHeight: hasAlerts ? listHeight + listGap + barHeight : 0

    onHasAlertsChanged: if (!hasAlerts) closeDetails()
    onMinimalChanged: closeDetails()
    onPreviewChanged: closeDetails()
    onVisibleChanged: if (!visible) closeDetails()

    function closeDetails() {
        if (alertPopup)
            alertPopup.close()
        detailsOpen = false
    }

    function toggleDetails() {
        if (preview || !minimal || !hasAlerts)
            return
        if (alertPopup) {
            if (alertPopup.visible)
                alertPopup.close()
            else
                alertPopup.open()
            return
        }
        detailsOpen = !detailsOpen
        if (detailsOpen) {
            compactTray.forceActiveFocus()
            viewport.contentY = 0
        }
    }

    Rectangle {
        width: parent.width
        height: panel.listHeight
        visible: panel.showList
        radius: 22
        border.color: "#68ffffff"
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.darker(panel.backgroundColor, 1.18) }
            GradientStop { position: 1; color: panel.backgroundColor }
        }
    }

    Flickable {
        id: viewport
        objectName: "osdMessageList"
        visible: panel.showList
        x: 7
        y: 7
        width: Math.max(0, parent.width - 14)
        height: Math.max(0, panel.listHeight - 14)
        clip: true
        contentWidth: width
        contentHeight: contents.height
        interactive: !panel.preview && contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: ScrollBar {
            policy: viewport.interactive ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            opacity: viewport.interactive ? 1 : 0
        }

        Column {
            id: contents
            width: viewport.width
            spacing: 4

            Repeater {
                model: panel.showList ? panel.displayedGroups : []

                delegate: Column {
                    id: section
                    readonly property var group: modelData
                    readonly property bool arming: group.id === "arming"

                    width: contents.width
                    spacing: 4

                    MessageHUDRow {
                        objectName: "osdMessageArmingHeader"
                        width: parent.width
                        visible: section.arming
                        heading: true
                        arming: true
                        label: section.group.title
                        iconName: section.group.icon
                        severity: section.group.level
                        textFamily: panel.textFamily
                        backgroundColor: panel.backgroundColor
                        textColor: panel.textColor
                        warningColor: panel.warningColor
                        criticalColor: panel.criticalColor
                    }

                    Column {
                        id: reasons
                        width: parent.width
                        spacing: 4

                        Repeater {
                            model: section.group.messages

                            delegate: Item {
                                width: reasons.width
                                height: reason.height

                                Shape {
                                    id: branch
                                    visible: section.arming
                                    width: 24
                                    height: parent.height
                                    x: 24
                                    readonly property real mid: height / 2
                                    readonly property bool last: index === section.group.messages.length - 1

                                    ShapePath {
                                        strokeColor: "#a9e3e3ed"
                                        strokeWidth: 1
                                        fillColor: "transparent"
                                        startX: 3
                                        startY: index === 0 ? 1 : -reasons.spacing
                                        PathLine { x: 3; y: branch.last ? branch.mid - 7 : branch.height }
                                    }
                                    ShapePath {
                                        strokeColor: "#a9e3e3ed"
                                        strokeWidth: 1
                                        fillColor: "transparent"
                                        startX: 3
                                        startY: branch.last ? branch.mid - 7 : branch.mid
                                        PathQuad { x: 11; y: branch.mid; controlX: 3; controlY: branch.mid }
                                        PathLine { x: 19; y: branch.mid }
                                    }

                                    ShapePath {
                                        strokeColor: "#a9e3e3ed"
                                        strokeWidth: 1
                                        fillColor: "transparent"
                                        startX: 15
                                        startY: branch.mid - 4
                                        PathLine { x: 19; y: branch.mid }
                                        PathLine { x: 15; y: branch.mid + 4 }
                                    }
                                }

                                MessageHUDRow {
                                    id: reason
                                    objectName: "osdMessageReason"
                                    x: section.arming ? 49 : 4
                                    width: parent.width - x - 7
                                    label: modelData.text
                                    iconName: modelData.icon
                                    severity: modelData.level
                                    arming: section.arming
                                    textFamily: panel.textFamily
                                    backgroundColor: panel.backgroundColor
                                    textColor: panel.textColor
                                    warningColor: panel.warningColor
                                    criticalColor: panel.criticalColor
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: compactTray
        objectName: "osdMessageSymbolBar"
        visible: panel.minimal && panel.hasAlerts
        implicitWidth: panel.minimal ? symbols.width + 12 : 0
        width: Math.min(parent.width, implicitWidth)
        height: panel.barHeight
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        radius: height / 2
        border.color: "#68ffffff"
        color: panel.backgroundColor

        enabled: !panel.preview
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: panel.alertListOpen ? qsTr("Hide full alert list") : qsTr("Show full alert list")
        Accessible.onPressAction: panel.toggleDetails()
        Keys.onReturnPressed: panel.toggleDetails()
        Keys.onSpacePressed: panel.toggleDetails()
        Keys.onEscapePressed: function(event) {
            event.accepted = panel.alertListOpen
            panel.closeDetails()
        }

        TapHandler {
            enabled: compactTray.visible && panel.handlePointer
            gesturePolicy: TapHandler.DragThreshold
            onTapped: panel.toggleDetails()
        }

        Flickable {
            id: compactViewport
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            clip: true
            contentWidth: symbols.width
            contentHeight: height
            interactive: contentWidth > width
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: symbols
                y: (compactViewport.height - height) / 2
                spacing: 4

                Repeater {
                    model: panel.compactAlerts

                    delegate: MessageHUDRow {
                        objectName: modelData.header ? "osdMessageLock" : "osdMessageSymbol"
                        width: 30
                        symbolOnly: true
                        heading: modelData.header
                        iconName: modelData.icon
                        arming: modelData.arming
                        severity: modelData.level
                        backgroundColor: panel.backgroundColor
                        textColor: panel.textColor
                        warningColor: panel.warningColor
                        criticalColor: panel.criticalColor
                        Accessible.role: Accessible.StaticText
                        Accessible.name: modelData.description
                    }
                }
            }
        }
    }
}

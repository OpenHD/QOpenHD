import QtQuick 2.12
import QtTest 1.2
import "../../qml/ui/widgets" as Widgets

Item {
    id: scene
    width: 540
    height: 330

    FontLoader { source: "../../qml/resources/Font Awesome 5 Free-Solid-900.otf" }

    readonly property var alerts: [{
        id: "arming", title: "Cannot Arm", icon: "lock", level: 3,
        messages: [{text: "Compass not calibrated", icon: "compass", level: 3},
                   {text: "No GPS fix", icon: "gps", level: 3}]
    }, {
        id: "warnings", title: "Warnings", icon: "warning", level: 4,
        messages: [{text: "First warning", icon: "warning", level: 4},
                   {text: "Second warning", icon: "warning", level: 4}]
    }]

    Widgets.MessageHUD {
        id: panel
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        maximumHeight: 160
    }

    TestCase {
        name: "MessageHUD"
        when: windowShown

        function itemsNamed(item, name) {
            var matches = item.objectName === name ? [item] : []
            for (var i = 0; i < item.children.length; ++i)
                matches = matches.concat(itemsNamed(item.children[i], name))
            return matches
        }

        function init() {
            panel.minimal = true
            panel.groups = scene.alerts
            panel.detailsOpen = false
        }

        function test_click_shows_every_message() {
            var bar = itemsNamed(panel, "osdMessageSymbolBar")[0]
            var list = itemsNamed(panel, "osdMessageList")[0]
            compare(itemsNamed(bar, "osdMessageSymbol").length, 4)
            compare(itemsNamed(bar, "osdMessageLock").length, 1)
            verify(!list.visible)
            var initialPosition = bar.mapToItem(scene, 0, 0)
            var initialWidth = bar.width

            mouseClick(bar, 10, 10)
            tryCompare(list, "visible", true)
            compare(itemsNamed(list, "osdMessageReason").map(function(row) { return row.label }),
                    ["Compass not calibrated", "No GPS fix", "First warning", "Second warning"])
            compare(bar.mapToItem(scene, 0, 0), initialPosition)
            compare(bar.width, initialWidth)
            compare(itemsNamed(list, "osdMessageArmingHeader").filter(function(row) { return row.visible }).length, 1)
            tryCompare(list, "interactive", true)
            verify(panel.height <= panel.maximumHeight)

            mouseClick(bar, 10, 10)
            tryCompare(list, "visible", false)
            mouseClick(bar, 10, 10)
            keyClick(Qt.Key_Escape)
            tryCompare(list, "visible", false)
        }

        function test_expired_alerts_close_popup() {
            var bar = itemsNamed(panel, "osdMessageSymbolBar")[0]
            mouseClick(bar, 10, 10)
            tryCompare(panel, "detailsOpen", true)
            panel.groups = []
            tryCompare(panel, "detailsOpen", false)
            compare(panel.height, 0)
            panel.groups = scene.alerts
            verify(!panel.detailsOpen)
        }
    }
}

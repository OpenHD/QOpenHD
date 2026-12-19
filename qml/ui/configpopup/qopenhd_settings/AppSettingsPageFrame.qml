import QtQuick 2.12

import ".."

AdvancedPageLoader {
    id: root
    signal backRequested()

    function focusLoadedItem() {
        forceActiveFocus()
        var next = nextItemInFocusChain(true)
        if (next && next !== root)
            next.forceActiveFocus()
    }

    Keys.onEscapePressed: {
        backRequested()
        event.accepted = true
    }
}

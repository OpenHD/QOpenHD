import QtQuick 2.12

// Create only the selected page and retain its controls/state after leaving it.
Loader {
    property bool selected: false
    property bool visited: false
    property string pendingMethod: ""
    asynchronous: true
    active: selected || visited
    onLoaded: {
        visited = true
        if (pendingMethod !== "") {
            var method = pendingMethod
            pendingMethod = ""
            invokeWhenReady(method)
        }
    }

    // Navigation can arrive before asynchronous page creation finishes.
    function invokeWhenReady(method) {
        if (item && status === Loader.Ready) {
            if (method === "gainFocus") focusLoadedItem()
            else if (typeof item[method] === "function") item[method]()
        } else {
            pendingMethod = method
        }
    }

    onSelectedChanged: if (!selected) pendingMethod = ""
    onVisibleChanged: if (!visible) pendingMethod = ""

    function focusLoadedItem() {
        if (typeof item.gainFocus === "function") item.gainFocus()
    }

    function gainFocus() {
        invokeWhenReady("gainFocus")
    }
}

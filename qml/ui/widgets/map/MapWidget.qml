import QtQuick 2.0
import QtQuick.Window 2.14
import QtQml 2.12
//import QtLocation 15.5
//import QtPositioning 15.5

import "../../elements";

// The actual Map canvas is in map/MapComponent.qml
// Here we just do integration with BaseWidget and stuff like
// managing the map pluging and resizing
// Also the .qml file is loaded dynamically, to avoid compilation issues where we don't have the map dependencies
MapWidgetForm {
    id: mapWidget

    useDragHandle: false
    disable_dragging: true // The edge moves the widget; the centre pans the map.

    property bool mapExpanded: false
    readonly property bool mapHalfSize: settings.map_minimal
    readonly property real compactSizeFactor: mapHalfSize ? 0.5 : 1.0
    function toggleHalfSizeMap() {
        settings.map_minimal = !mapHalfSize
        settings.setValue("map_minimal", settings.map_minimal)
        settings.sync()
        // A hold also provides a way back from the expanded map.
        configureSmallMap()
    }

    property bool followDrone: true
    property bool demoFlight: false
    property bool gpsPreviewRequested: typeof QOPENHD_GPS_PREVIEW !== "undefined" && QOPENHD_GPS_PREVIEW
    visible: settings.show_map || gpsPreviewRequested

    property variant map: null
    property var mapPlugin: null
    property string mapFailure: ""
    property bool apiKeyMissing: false
    property string activeProviderName: ""
    // Settings borrow this map's viewport while the HUD is hidden.
    property size settingsPreviewSize: Qt.size(0,0)
    readonly property bool settingsPreviewActive: settingsPreviewSize.width>0 && settingsPreviewSize.height>0
    onSettingsPreviewActiveChanged: scheduleMapConfigure()
    property var supportedMapTypes: []
    property int activeMapTypeIndex: -1

    // Qt.labs.settings restores values after child components complete.
    // Coalesce changes so the provider and token are restored before creating a map.
    property bool mapSettingsReady: false
    Component.onCompleted: {
        // Migrate the previous factory location without moving custom layouts.
        if (Number(settings.value("map_widget_align", defaultAlignment)) === 1
                && Number(settings.value("map_widget_x_offset", defaultXOffset)) === 12
                && Number(settings.value("map_widget_y_offset", defaultYOffset)) === 48
                && !getHCenter() && !getVCenter()) {
            settings.setValue("map_widget_align", defaultAlignment)
            settings.setValue("map_widget_x_offset", defaultXOffset)
            settings.setValue("map_widget_y_offset", defaultYOffset)
            settings.sync()
            loadAlignment()
        }
        mapSettingsReady = true
        mapReconfigure.restart()
    }
    Timer {
        id: mapReconfigure
        interval: 0
        onTriggered: {
            if (settings.show_map || settingsPreviewActive || gpsPreviewRequested) configure()
            else clearMap()
        }
    }
    function scheduleMapConfigure() {
        if (mapSettingsReady) mapReconfigure.restart()
    }

    function configure() {
        if (settings.selected_map_provider < -1 || settings.selected_map_provider >= pluginModel.count) {
            // Fixup possibly invalid index
            settings.selected_map_provider = -1
        }
        var index = settings.selected_map_provider < 0
                ? (_offlineMapTiles.vectorStyleUrl ? 2 : 0) : settings.selected_map_provider
        var provider = pluginModel.get(index)
        activeProviderName = provider.name
        switch (provider.name) {
        case "mapboxgl":{
            createMap(widgetInnerMap, "mapboxgl")
            break
        }
        case "osm":{
            createMap(widgetInnerMap, "osm")
            break
        }
        case "openhd_offline":{
            _offlineMapTiles.reload()
            if (_offlineMapTiles.vectorStyleUrl && (!pendingOfflineRegion || pendingOfflineRegion.vector !== false)) {
                activeProviderName = "openhd_vector"
                createMap(widgetInnerMap, "openhd_vector")
                if (map && !pendingOfflineRegion && followDrone && !demoFlight && !gpsPreviewRequested
                        && !applicationWindow.referencePositionValid) {
                    var vectorRegion = _offlineMapTiles.packages.find(function(region) { return region.vector })
                    if (vectorRegion) map.showOfflineRegion(vectorRegion)
                }
                if (map)
                    break
                if (!_offlineMapTiles.rasterAvailable) {
                    if (settings.selected_map_provider < 0) {
                        activeProviderName = "osm"
                        createMap(widgetInnerMap, "osm")
                    }
                    break
                }
                activeProviderName = "openhd_offline"
            }
            createMap(widgetInnerMap, "openhd_offline")
            break
        }
        default:{
            createMap(widgetInnerMap, "osm")
            break
        }
        }
        setup_map_variant()
        if (map && pendingOfflineRegion) {
            map.showOfflineRegion(pendingOfflineRegion)
            pendingOfflineRegion = null
        }
    }

    function createVectorPlugin() {
        var url = JSON.stringify(_offlineMapTiles.vectorStyleUrl)
        for (var i = 0; i < 2; ++i) {
            var engine = i === 0 ? "maplibre" : "mapboxgl"
            var styleParameter = i === 0 ? "maplibre.map.styles" : "mapboxgl.mapping.additional_style_urls"
            var parameters = 'PluginParameter { name: "' + styleParameter + '"; value: ' + url + ' }'
            if (i === 1)
                parameters += 'PluginParameter { name: "mapboxgl.api_base_url"; value: '
                              + JSON.stringify(_offlineMapTiles.baseUrl) + ' }'
            var plugin = Qt.createQmlObject('import QtLocation 5.15; Plugin { name: "' + engine + '"; '
                                            + parameters + ' }', mapWidget)
            if (plugin.supportsMapping())
                return plugin
            plugin.destroy()
        }
        return null
    }

    // Each map owns a fresh plugin: QtLocation cannot switch an existing map's plugin.
    function clearMap() {
        if (map) {
            map.destroy()
            map = null
        }
        if (mapPlugin) {
            mapPlugin.destroy()
            mapPlugin = null
        }
        supportedMapTypes = []
        activeMapTypeIndex = -1
    }

    function createMap(parent, provider) {
        var previousCenter = map ? map.center : null
        clearMap()
        apiKeyMissing = false
        mapFailure = ""
        var token = settings.map_api_key.trim()
        if (provider === "mapboxgl" && !token) {
            apiKeyMissing = true
            return
        }
        // Encode values as QML literals so pasted text cannot break component creation.
        var parameters = provider === "mapboxgl"
                ? 'PluginParameter { name: "mapboxgl.access_token"; value: ' + JSON.stringify(token) + ' }'
                : 'PluginParameter { name: "osm.mapping.custom.host"; value: '
                  + JSON.stringify(provider === "openhd_offline" ? _offlineMapTiles.baseUrl : _offlineMapTiles.osmBaseUrl) + ' }'
        if (provider !== "mapboxgl") {
            parameters += 'PluginParameter { name: "osm.mapping.providersrepository.disabled"; value: true }'
                        + 'PluginParameter { name: "osm.useragent"; value: "OpenHD-OfflineMaps/1.0 (+https://openhd.org)" }'
                        + 'PluginParameter { name: "osm.mapping.prefetching_style"; value: "NoPrefetching" }'
                        + 'PluginParameter { name: "osm.mapping.cache.directory"; value: '
                        + JSON.stringify(_offlineMapBuilder.mapCacheDirectory(provider)) + ' }'
                        + 'PluginParameter { name: "osm.mapping.custom.mapcopyright"; value: "OpenStreetMap contributors" }'
                        + 'PluginParameter { name: "osm.mapping.custom.datacopyright"; value: "OpenStreetMap contributors" }'
        }
        try {
            mapPlugin = provider === "openhd_vector" ? createVectorPlugin()
                : Qt.createQmlObject('import QtLocation 5.15; Plugin { name: '
                                          + JSON.stringify(provider === "openhd_offline" ? "osm" : provider)
                                          + '; ' + parameters + ' }', mapWidget)
            if (provider === "mapboxgl" && !mapPlugin.supportsMapping()) {
                mapPlugin.destroy()
                mapPlugin = null
                _offlineMapTiles.setMapboxKey(token)
                activeProviderName = "mapbox_raster"
                var rasterParameters = 'PluginParameter { name: "osm.mapping.custom.host"; value: '
                    + JSON.stringify(_offlineMapTiles.mapboxBaseUrl) + ' }'
                    + 'PluginParameter { name: "osm.mapping.providersrepository.disabled"; value: true }'
                    + 'PluginParameter { name: "osm.mapping.prefetching_style"; value: "NoPrefetching" }'
                    + 'PluginParameter { name: "osm.useragent"; value: "OpenHD-OfflineMaps/1.0 (+https://openhd.org)" }'
                    + 'PluginParameter { name: "osm.mapping.cache.directory"; value: '
                    + JSON.stringify(_offlineMapBuilder.mapCacheDirectory("mapbox_raster")) + ' }'
                    + 'PluginParameter { name: "osm.mapping.custom.mapcopyright"; value: '
                    + JSON.stringify('<a href="https://www.mapbox.com/about/maps/">© Mapbox</a> <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap</a> <a href="https://apps.mapbox.com/feedback/">Improve this map</a>') + ' }'
                mapPlugin = Qt.createQmlObject('import QtLocation 5.15; Plugin { name: "osm"; ' + rasterParameters + ' }', mapWidget)
            }
            if (!mapPlugin || !mapPlugin.supportsMapping()) {
                clearMap()
                mapFailure = provider === "openhd_vector" ? qsTr("This QOpenHD build needs a vector map renderer to open MBTiles.")
                    : qsTr("Map provider unavailable. Choose another provider in map settings.")
                return
            }
            var component = Qt.createComponent("MapComponent.qml")
            if (component.status !== Component.Ready) {
                console.warn(component.errorString())
                clearMap()
                mapFailure = qsTr("Unable to load the map. Choose another provider or retry in map settings.")
                return
            }
            map = component.createObject(parent, {
                "width": Qt.binding(function(){return mapWidget.settingsPreviewActive?mapWidget.settingsPreviewSize.width:parent.width}),
                "height": Qt.binding(function(){return mapWidget.settingsPreviewActive?mapWidget.settingsPreviewSize.height:parent.height}),
                "plugin": mapPlugin, "forceCustomMapType": provider === "openhd_offline",
                "compassMode": Qt.binding(function() { return mapWidget.roundMap }),
                "gpsPreview": Qt.binding(function() {
                    return mapWidget.gpsPreviewRequested && !applicationWindow.fcPositionValid
                }),
                "aircraftMarkerScale": Qt.binding(function() {
                    return mapWidget.mapHalfSize && !mapWidget.mapExpanded && !mapWidget.settingsPreviewActive ? 0.5 : 1.0
                }),
                "demoFlight": Qt.binding(function() { return mapWidget.demoFlight })})
            if (!map) {
                clearMap()
                mapFailure = qsTr("Unable to create the map. Choose another provider or retry in map settings.")
                return
            }
            if (provider === "openhd_offline" && _offlineMapTiles.packages.length) {
                var packages = _offlineMapTiles.packages
                var minZoom = 30, maxZoom = 0
                for (var i = 0; i < packages.length; ++i) {
                    if (packages[i].vector === true) continue
                    minZoom = Math.min(minZoom, packages[i].minZoom)
                    maxZoom = Math.max(maxZoom, packages[i].maxZoom)
                }
                if (minZoom <= maxZoom) {
                    map.minimumZoomLevel = minZoom
                    map.maximumZoomLevel = maxZoom
                    map.zoomLevel = Math.max(minZoom, Math.min(maxZoom, settings.map_zoom))
                }
            }
            map.expandRequested.connect(function() {
                if (mapExpanded) configureSmallMap()
                else configureLargeMap()
            })
            map.halfSizeRequested.connect(toggleHalfSizeMap)
            if (map.gesture) map.gesture.enabled = true
            if (!followDrone && previousCenter && previousCenter.isValid)
                map.center = previousCenter
        } catch (error) {
            // Qt errors may include source text containing the token. Never log it.
            clearMap()
            mapFailure = qsTr("Unable to initialize the map. Choose another provider or retry in map settings.")
        }
    }

    property var pendingOfflineRegion: null
    function jumpToOfflineMap(region) {
        if (!region) return
        followDrone = false
        pendingOfflineRegion = region
        settings.show_map = true
        settings.selected_map_provider = 2
        mapReconfigure.restart()
    }
    function zoomMap(delta) {
        if (map) map.zoomLevel = Math.max(map.minimumZoomLevel, Math.min(map.maximumZoomLevel, map.zoomLevel + delta))
    }

    function setup_map_variant() {
        var types = map ? map.supportedMapTypes : []
        supportedMapTypes = types
        if (!types.length) {
            activeMapTypeIndex = -1
            return
        }
        // OSM's built-in Qt 5 styles include retired HTTP endpoints. Our custom
        // style uses the explicit HTTPS (or localhost offline) endpoint above.
        var index = activeProviderName === "openhd_vector" ? 0
            : activeProviderName === "mapboxgl" ? settings.selected_map_variant : types.length - 1
        if (index < 0 || index >= types.length)
            index = 0
        activeMapTypeIndex = index
        map.activeMapType = types[index]
    }

    Rectangle {
        parent: widgetInnerMap
        anchors.fill: parent
        visible: activeProviderName === "openhd_offline" && !_offlineMapTiles.available
        color: "#d0090e0f"
        z: 1
        Text {
            anchors.centerIn: parent
            width: parent.width - 20
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            color: "white"
            text: qsTr("No offline map package installed")
        }
    }

    Connections {
        target: settings
        function onShow_mapChanged() {
            scheduleMapConfigure()
        }
        function onSelected_map_providerChanged() { scheduleMapConfigure() }
        function onSelected_map_variantChanged() { setup_map_variant() }
        function onMap_sizeChanged() { if (!mapExpanded) resizeSmallMap() }
        function onMap_roundChanged() { if (!mapExpanded) resizeSmallMap() }
        function onMap_api_keyChanged() {
            if (settings.selected_map_provider >= 0 && settings.selected_map_provider < pluginModel.count
                    && pluginModel.get(settings.selected_map_provider).name === "mapboxgl") {
                scheduleMapConfigure()
            }
        }
    }

    onCompactSizeFactorChanged: if (!mapExpanded) resizeSmallMap()

    function configureLargeMap() {
        console.log("configureLargeMap()")
        if (mapExpanded == false) {
            resetAnchors()
            setAlignment(0, 0, 48, false, false, true)
            if (map && map.gesture) map.gesture.enabled = true
            mapExpanded = true
            scale = 1
        }
    }

    onFooterHeightChanged: if (!mapExpanded) resizeSmallMap()

    function resizeSmallMap() {
        // Settings restore after construction; keep following the final size bindings.
        mapWidget.width = Qt.binding(function() { return mapWidget.compactWidth })
        mapWidget.height = Qt.binding(function() { return mapWidget.compactHeight })
    }
    function configureSmallMap() {
        console.log("configureSmallMap()")
        resetAnchors()
        mapExpanded = false
        resizeSmallMap()
        loadAlignment()
        if (map && map.gesture) map.gesture.enabled = true
    }

}

import ".."
import "../MenuTypography.js" as MenuTypography
import QtQuick 2.12
import QtQuick.Controls 2.12
import QtQuick.Layouts 1.12
import QtQuick.Controls.Material 2.12
import OpenHD 1.0

Rectangle {
    id: root
    color: "transparent"
    signal backRequested()
    readonly property bool simulatedSystem: typeof _uiSimulator !== "undefined" && _uiSimulator.active
    readonly property bool developer: settings_form.showDeveloperSettings === true
    function linkVisible(kind) { return kind === "ethernet" || kind === "wifi" || kind === "fleetcontrol" || developer }
    readonly property var visibleReportedUsage: reportedUsage.filter(function(link) { return link.id === 1 || link.id === 2 || link.id === 6 || root.developer })
    readonly property var fleetBackend: (typeof _fleetControlLte !== "undefined") ? _fleetControlLte : null
    property alias frequencyModel: frequencyChoices
    property int availableCardColumns: width >= 1050 ? 3 : (width >= 700 ? 2 : 1)
    // A single active link owns the complete content width. Additional active
    // link types share the row only when there is actually something to show.
    property int cardColumns: Math.max(1, Math.min(activeLinks.count, availableCardColumns))
    readonly property bool showIndividualLinkUsage: activeLinks.count > 1
    property int collapsedCardWidth: Math.floor((cardsFlow.width - (cardColumns - 1) * cardsFlow.spacing) / cardColumns)
    property int expandedCardIndex: -1
    readonly property var reportedUsage: {
        var links = _ohdSystemAir.link_usage.slice()
        var local = _ohdSystemGround.link_usage || []
        for (var i=0;i<local.length;i++) {
            var index = links.findIndex(function(link) { return link.id === local[i].id })
            if (index < 0) {
                links.push(local[i])
            } else if (local[i].id === 2 && !(links[index].capacity_bps > 0) && local[i].capacity_bps > 0) {
                // Preserve Air traffic and allocation data when only Ground reports a port speed.
                var merged = {}
                for (var key in links[index]) merged[key] = links[index][key]
                merged.capacity_bps = local[i].capacity_bps
                merged.port_duplex = local[i].port_duplex
                links[index] = merged
            }
        }
        return links
    }
    readonly property string reportedLinkKinds: {
        var ids = []
        for (var i = 0; i < reportedUsage.length; ++i) ids.push(reportedUsage[i].id)
        return ids.sort().join(",")
    }
    readonly property var totalUsage: combinedUsage()
    property bool fleetConfigured: (fleetBackend && fleetBackend.configured) ||
                                   _ohdSystemAir.fleetcontrol_lte_active ||
                                   _ohdSystemAir.fleetcontrol_lte_max_kbit > 0 ||
                                   hasReportedUsage(6)
    property int linkRevision: _ohdSystemGround.primary_link_type + _ohdSystemAir.primary_link_type +
                               _ohdSystemGroundSettings.update_count +
                               _ohdSystemAirSettingsModel.update_count +
                               (_ohdSystemGround.is_alive ? 2048 : 0) + (_ohdSystemAir.is_alive ? 4096 : 0) +
                               _ohdSystemGround.microhard_enabled + _ohdSystemAir.microhard_enabled +
                               (_ohdSystemGround.artosyn_link_detected ? 10 : 0) +
                               (_ohdSystemAir.artosyn_link_detected ? 20 : 0) +
                               (_wifi_card_gnd0.alive ? 40 : 0) + (_wifi_card_air.alive ? 80 : 0) +
                               (_mlrsController.alive ? 160 : 0) +
                               (settings.dev_simulate_ethernet_link ? 320 : 0) +
                               (settings.dev_simulate_wifibroadcast_link ? 640 : 0) +
                               (settings.dev_simulate_uart_link ? 1280 : 0)
    readonly property int airSettingsRevision: _ohdSystemAirSettingsModel.update_count
    readonly property bool linkModeAvailable: {
        linkRevision; airSettingsRevision
        return _ohdSystemGround.is_alive && _ohdSystemAir.is_alive &&
               _ohdSystemGroundSettings.param_int_exists("MULTI_LINK_EN") &&
               _ohdSystemAirSettingsModel.param_int_exists("MULTI_LINK_EN")
    }
    readonly property bool enterpriseEligible: {
        linkRevision; airSettingsRevision
        return linkModeAvailable &&
               _ohdSystemGroundSettings.param_int_exists("MULTI_LINK_CAP") &&
               _ohdSystemAirSettingsModel.param_int_exists("MULTI_LINK_CAP") &&
               _ohdSystemGroundSettings.get_cached_int("MULTI_LINK_CAP") === 1 &&
               _ohdSystemAirSettingsModel.get_cached_int("MULTI_LINK_CAP") === 1
    }
    readonly property bool bothMultiEnabled: {
        linkRevision; airSettingsRevision
        return linkModeAvailable &&
               _ohdSystemGroundSettings.get_cached_int("MULTI_LINK_EN") === 1 &&
               _ohdSystemAirSettingsModel.get_cached_int("MULTI_LINK_EN") === 1
    }
    readonly property bool bothSingleEnabled: {
        linkRevision; airSettingsRevision
        return linkModeAvailable &&
               _ohdSystemGroundSettings.get_cached_int("MULTI_LINK_EN") === 0 &&
               _ohdSystemAirSettingsModel.get_cached_int("MULTI_LINK_EN") === 0
    }

    Material.theme: settings_form.darkMode ? Material.Dark : Material.Light
    Material.accent: settings_form.accentColor
    Material.foreground: settings_form.primaryText
    Material.background: settings_form.panelBackgroundRaised

    ListModel { id: activeLinks }
    ListModel { id: frequencyChoices }

    Timer {
        id: fhssTimer
        interval: 700; repeat: false
        property bool enabling: false
        onTriggered: {
            if (enabling) _ohdSystemAirSettingsModel.try_set_param_int_async("WB_FHSS", 1, true)
            else _ohdSystemGroundSettings.try_set_param_int_async("WB_FHSS", 0, true)
        }
    }

    function primaryLinkActive(id) {
        return (_ohdSystemGround.is_alive && _ohdSystemGround.primary_link_type === id) ||
               (_ohdSystemAir.is_alive && _ohdSystemAir.primary_link_type === id)
    }
    function primaryLinkKnown() {
        return (_ohdSystemGround.is_alive && _ohdSystemGround.primary_link_type > 0) ||
               (_ohdSystemAir.is_alive && _ohdSystemAir.primary_link_type > 0)
    }
    function linkRouted(kind) {
        var id = kind === "wifi" ? 1 : 2
        if (kind === "wifi") return waveActive || primaryLinkActive(1) || hasReportedUsage(1)
        var param = "ETH_LINK_EN"
        if (bothMultiEnabled && _ohdSystemGroundSettings.param_int_exists(param))
            return _ohdSystemGroundSettings.get_cached_int(param) === 1
        if (primaryLinkActive(id)) return true
        if (!bothMultiEnabled && primaryLinkKnown()) return false
        if (_ohdSystemGroundSettings.param_int_exists(param))
            return _ohdSystemGroundSettings.get_cached_int(param) === 1
        return hasReportedUsage(id)
    }
    readonly property bool waveActive: {
        linkRevision
        return !_qopenhd.debugMenuPreview && !simulatedSystem &&
            ((_ohdSystemGround.wave_rx && _ohdSystemGround.wave_rx.cards !== undefined) ||
             (_ohdSystemGround.is_alive && _ohdSystemGroundSettings.param_int_exists("WAVE_CUR_CH")) ||
             (_ohdSystemAir.is_alive && _ohdSystemAirSettingsModel.param_int_exists("WAVE_MCS")))
    }
    onWaveActiveChanged: rebuildLinks()
    function wifiActive() {
        if (waveActive) return true
        if (simulatedSystem) return hasReportedUsage(1)
        if (settings.dev_simulate_wifibroadcast_link) return true
        if (primaryLinkActive(1)) return true
        if (hasReportedUsage(1)) return true
        // Parameters and card models can still describe the previous backend
        // session after its transport changes. Live link telemetry wins.
        if (!bothMultiEnabled && primaryLinkKnown()) return false
        var card = (_wifi_card_gnd0.alive && _wifi_card_gnd0.card_type_as_string !== "ARTOSYN") ||
                   (_wifi_card_air.alive && _wifi_card_air.card_type_as_string !== "ARTOSYN")
        return card
    }
    function hasReportedUsage(id) {
        for (var i = 0; i < reportedUsage.length; ++i)
            if (reportedUsage[i].id === id) return true
        return false
    }
    function fixture(id, capacity, rates) {
        var categories = []
        var total = 0
        for (var i = 0; i < rates.length; ++i) {
            categories.push({id: i + 1, bps: rates[i]})
            total += rates[i]
        }
        return {id: id, total_bps: total, capacity_bps: capacity, categories: categories}
    }
    function usageFor(kind) {
        var id = kind === "wifi" ? 1 : kind === "ethernet" ? 2 :
                 kind === "uart" ? 3 : kind === "microhard" ? 4 :
                 kind === "artosyn" ? 5 : kind === "fleetcontrol" ? 6 : 7
        if (id === 1 && settings.dev_simulate_wifibroadcast_link)
            return fixture(1, 40000000, [12000000, 2000000, 1000000, 400000, 0, 0])
        if (id === 2 && settings.dev_simulate_ethernet_link) {
            var ethernet = fixture(2, 1000000000, [12300000, 0, 0, 200000, 0, 0])
            ethernet.tx_bps = ethernet.total_bps; ethernet.rx_bps = 64000
            ethernet.tx_pps = 1400; ethernet.rx_pps = 55
            ethernet.rtt_us = 2200; ethernet.jitter_us = 300
            ethernet.probe_loss_permille = 0; ethernet.send_errors = 0
            return ethernet
        }
        if (id === 3 && settings.dev_simulate_uart_link)
            return fixture(3, 2000000, [0, 0, 0, 400000, 200000, 200000])
        for (var i = 0; i < reportedUsage.length; ++i)
            if (reportedUsage[i].id === id) return reportedUsage[i]
        return null
    }
    function combinedUsage() {
        var kinds = ["wifi", "microhard", "artosyn", "fleetcontrol", "ethernet", "uart", "mlrs"]
        var links = []
        for (var i = 0; i < kinds.length; ++i) {
            var link = usageFor(kinds[i])
            if (link) links.push(link)
        }
        if (!links.length) return null
        if (links.length === 1) return links[0]
        var total = 0, capacity = 0, capacityKnown = true, rates = {}
        for (var j = 0; j < links.length; ++j) {
            total += Math.max(0, Number(links[j].total_bps) || 0)
            var available = Number(links[j].capacity_bps)
            if (available > 0) capacity += available
            else capacityKnown = false
            var categories = links[j].categories || []
            for (var k = 0; k < categories.length; ++k) {
                var category = categories[k]
                rates[category.id] = (rates[category.id] || 0) + Math.max(0, Number(category.bps) || 0)
            }
        }
        var combined = []
        Object.keys(rates).forEach(function(id) { combined.push({id: Number(id), bps: rates[id]}) })
        return {id: 0, total_bps: total, capacity_bps: capacityKnown ? capacity : 0, categories: combined}
    }
    function ethernetActive() {
        if (simulatedSystem) return hasReportedUsage(2)
        if (settings.dev_simulate_ethernet_link) return true
        if (primaryLinkActive(2) || hasReportedUsage(2)) return true
        if (_ohdSystemGroundSettings.param_int_exists("ETH_LINK_EN"))
            return _ohdSystemGroundSettings.get_cached_int("ETH_LINK_EN") === 1
        // Older units report enabled transports through usage/primary-link telemetry.
        return false
    }
    function uartActive() { if (simulatedSystem) return hasReportedUsage(3); return settings.dev_simulate_uart_link || hasReportedUsage(3) }
    function artosynActive() {
        if (simulatedSystem) return hasReportedUsage(5)
        return hasReportedUsage(5) || _ohdSystemGround.artosyn_link_detected || _ohdSystemAir.artosyn_link_detected ||
               _ohdSystemGround.primary_link_type === 4 || _ohdSystemAir.primary_link_type === 4
    }
    function microhardActive() { if (simulatedSystem) return hasReportedUsage(4); return hasReportedUsage(4) || _ohdSystemGround.microhard_enabled > 0 || _ohdSystemAir.microhard_enabled > 0 }

    readonly property var cardSources: ({
        wifi: "WaveLinkCard.qml",
        ethernet: "SimulatedLinkCard.qml",
        uart: "SimulatedLinkCard.qml",
        microhard: "MicrohardLinkCard.qml",
        artosyn: "ArtosynLinkCard.qml",
        mlrs: "MLRSLinkCard.qml",
        fleetcontrol: "FleetControlLinkCard.qml"
    })

    function rebuildLinks() {
        var kinds = []
        if (_qopenhd.debugMenuPreview) {
            kinds = ["wifi", "ethernet", "uart", "microhard", "artosyn", "mlrs", "fleetcontrol"].filter(linkVisible)
        } else {
            if (wifiActive()) kinds.push("wifi")
            if (ethernetActive()) kinds.push("ethernet")
            if (developer && uartActive()) kinds.push("uart")
            if (developer && microhardActive()) kinds.push("microhard")
            if (developer && artosynActive()) kinds.push("artosyn")
            if (developer && (_mlrsController.alive || hasReportedUsage(7))) kinds.push("mlrs")
            if (fleetConfigured) kinds.push("fleetcontrol")
        }
        // Parameter value updates usually leave the active transports unchanged.
        if (kinds.length === activeLinks.count && kinds.every(function(kind, index) {
            return activeLinks.get(index).kind === kind
        })) return
        expandedCardIndex = -1
        activeLinks.clear()
        for (var i = 0; i < kinds.length; ++i) activeLinks.append({kind: kinds[i]})
    }
    Connections {
        target: _qopenhd
        function onDebugMenuPreviewChanged() { root.rebuildLinks() }
    }

    function rebuildFrequencies() {
        var list = _frequencyHelper.get_frequencies(settings.qopenhd_frequency_filter_selection)
        // Always retain the currently reported channel, even when it sits
        // outside the user's active frequency filter.
        var current = _ohdSystemGround.curr_channel_mhz > 0
                    ? _ohdSystemGround.curr_channel_mhz
                    : (_wbLinkSettingsHelper.curr_channel_mhz > 0
                       ? _wbLinkSettingsHelper.curr_channel_mhz
                       : _ohdSystemAir.curr_channel_mhz)
        if (current > 0 && list.indexOf(current) < 0) list.push(current)
        var unchanged = frequencyChoices.count === list.length
        for (var j = 0; unchanged && j < list.length; ++j)
            unchanged = frequencyChoices.get(j).value === list[j]
        if (unchanged) return
        frequencyChoices.clear()
        for (var k = 0; k < list.length; ++k)
            frequencyChoices.append({title: formatFrequency(list[k]), value: list[k]})
    }

    function formatFrequency(value) {
        return _frequencyHelper.get_frequency_description(value)
                .replace(/\[\s+/g, "[")
                .replace(/Mhz/g, " MHz")
                .trim()
    }
    function chooseFrequency(index) {
        if (index < 0 || index >= frequencyChoices.count) return
        var value = frequencyChoices.get(index).value
        var airAlive = _ohdSystemAir.is_alive
        var groundAlive = _ohdSystemGround.is_alive
        var airCurrent = _ohdSystemAir.curr_channel_mhz
        var groundCurrent = _ohdSystemGround.curr_channel_mhz > 0
                          ? _ohdSystemGround.curr_channel_mhz
                          : _wbLinkSettingsHelper.curr_channel_mhz
        if ((airAlive && groundAlive && airCurrent === value && groundCurrent === value) ||
                (airAlive && !groundAlive && airCurrent === value) ||
                (groundAlive && !airAlive && groundCurrent === value)) return
        // No capability announcement means "unknown", not "unsupported".
        // This is expected while either the air or ground unit is offline;
        // let the connected unit's backend validate the actual request.
        if (groundAlive &&
                _frequencyHelper.has_valid_supported_frequencies_data() &&
                !_frequencyHelper.hw_supports_frequency_threadsafe(value)) {
            _qopenhd.show_toast(qsTr("Your hardware does not support %1 MHz").arg(value)); return
        }
        if (airAlive && groundAlive) {
            frequencyDialog.initialize_and_show_frequency(value)
        } else if (airAlive) {
            singleUnitFrequencyDialog.initialize_and_show_frequency(
                        value, qsTr("Ground unit is offline"), true)
        } else if (groundAlive) {
            singleUnitFrequencyDialog.initialize_and_show_frequency(
                        value, qsTr("Air unit is offline"), false)
        } else {
            _qopenhd.show_toast(qsTr("No OpenHD unit is connected"))
        }
    }
    function setFhss(enabled) {
        if (enabled) {
            _ohdSystemGroundSettings.try_set_param_int_async("WB_FHSS", 1, true); fhssTimer.enabling = true
        } else {
            _ohdSystemAirSettingsModel.try_set_param_int_async("WB_FHSS", 0, true); fhssTimer.enabling = false
        }
        fhssTimer.restart()
    }
    function setBoth(id, value) {
        if (_ohdSystemGroundSettings.param_int_exists(id)) _ohdSystemGroundSettings.try_set_param_int_async(id, value, true)
        if (_ohdSystemAirSettingsModel.param_int_exists(id)) _ohdSystemAirSettingsModel.try_set_param_int_async(id, value, true)
    }
    function openScan() { close_all_dialoques(); scanPopup.open() }
    function openAnalyze() { close_all_dialoques(); analyzePopup.open() }
    function close_all_dialoques() {
        scanPopup.close(); analyzePopup.close()
        singleUnitFrequencyDialog.close(); frequencyDialog.close()
    }
    function focusCard(index) {
        if (activeLinks.count < 1) return
        var next = Math.max(0, Math.min(activeLinks.count - 1, index))
        var card = cards.itemAt(next)
        if (card) {
            card.forceActiveFocus()
            Qt.callLater(function() { ensureItemVisible(card) })
        }
    }
    function enterCard(index) {
        if (index < 0 || index >= activeLinks.count) return
        expandedCardIndex = index
        var card = cards.itemAt(index)
        if (card && card.loadedCard)
            Qt.callLater(card.loadedCard.gainFocus)
    }
    function collapseCard(index) {
        if (expandedCardIndex < 0) return
        var target = index >= 0 ? index : expandedCardIndex
        expandedCardIndex = -1
        Qt.callLater(function() { focusCard(target) })
    }
    function ensureItemVisible(item) {
        if (!item || !linksFlickable) return
        var point = item.mapToItem(linksFlickable.contentItem, 0, 0)
        var margin = 14
        var top = point.y - margin
        var bottom = point.y + item.height + margin
        var viewportTop = linksFlickable.contentY
        var viewportBottom = viewportTop + linksFlickable.height
        var targetY = viewportTop
        if (top < viewportTop)
            targetY = top
        else if (bottom > viewportBottom)
            targetY = bottom - linksFlickable.height
        linksFlickable.contentY = Math.max(0, Math.min(targetY,
                                     Math.max(0, linksFlickable.contentHeight - linksFlickable.height)))
    }
    function gainFocus() { if (activeLinks.count) focusCard(0); else settings_form.side_bar_regain_focus() }
    function user_quidance_animate_channel_scan() {
        if (wifiActive()) focusCard(0)
    }

    onDeveloperChanged: { rebuildLinks(); allocationPopup.close() }
    onLinkRevisionChanged: rebuildLinks()
    onReportedLinkKindsChanged: rebuildLinks()
    onFleetConfiguredChanged: rebuildLinks()
    property int frequencyRevision: _wbLinkSettingsHelper.ui_rebuild_models
    onFrequencyRevisionChanged: rebuildFrequencies()
    property string frequencyCapabilitiesRevision: _ohdSystemGroundSettings.update_count + ":" +
                                                   _ohdSystemAirSettingsModel.update_count
    onFrequencyCapabilitiesRevisionChanged: rebuildFrequencies()
    property int frequencyFilterRevision: settings.qopenhd_frequency_filter_selection
    onFrequencyFilterRevisionChanged: rebuildFrequencies()
    property int reportedFrequencyRevision: _ohdSystemGround.curr_channel_mhz > 0
                                            ? _ohdSystemGround.curr_channel_mhz
                                            : _ohdSystemAir.curr_channel_mhz
    onReportedFrequencyRevisionChanged: rebuildFrequencies()
    Component.onCompleted: { rebuildFrequencies(); rebuildLinks(); close_all_dialoques() }

    Flickable {
        id: linksFlickable
        objectName: "linkPageScroll"
        anchors.fill: parent
        anchors.margins: 8
        contentWidth: width
        contentHeight: Math.max(height, linkContents.implicitHeight)
        flickableDirection: Flickable.VerticalFlick
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
            id: linkContents
            width: linksFlickable.width
            spacing: 10

            Rectangle {
                objectName: "linkRoutingSection"
                visible: root.developer && (_qopenhd.debugMenuPreview || settings.dev_show_link_routing)
                width: parent.width
                height: modeLayout.implicitHeight + 18
                radius: 10
                color: settings_form.panelBackgroundRaised
                border.color: settings_form.lineColor
                ColumnLayout {
                    id: modeLayout
                    anchors.fill: parent
                    anchors.margins: 9
                    spacing: 5
                    Text {
                        text: qsTr("Link routing")
                        color: settings_form.primaryText
                        font.pixelSize: MenuTypography.body; font.family: MenuTypography.family
                        font.bold: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        AdvancedActionButton { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                            text: root.wifiActive() ? qsTr("Wave + UART") : qsTr("One link + UART")
                            highlighted: root.bothSingleEnabled
                            enabled: root.linkModeAvailable &&
                                     !_ohdSystemGroundSettings.ui_is_busy &&
                                     !_ohdSystemAirSettingsModel.ui_is_busy
                            onClicked: root.setBoth("MULTI_LINK_EN", 0)
                        }
                        AdvancedActionButton { font.family: MenuTypography.family; font.pixelSize: MenuTypography.body;
                            text: qsTr("Multiple links (Enterprise)")
                            highlighted: root.bothMultiEnabled
                            enabled: root.enterpriseEligible &&
                                     !_ohdSystemGroundSettings.ui_is_busy &&
                                     !_ohdSystemAirSettingsModel.ui_is_busy
                            onClicked: root.setBoth("MULTI_LINK_EN", 1)
                        }
                        Item { Layout.fillWidth: true }
                    }

                }
            }

            Flow {
                id: cardsFlow
                objectName: "linkTransportCards"
                width: parent.width; spacing: 10
                Repeater {
                    id: cards
                    model: activeLinks
                    delegate: FocusScope {
                        id: cell
                        property var loadedCard: loader.item
                        width: root.expandedCardIndex === index ? cardsFlow.width : root.collapsedCardWidth
                        // Transport cards size themselves to their actual visible controls.
                        height: loadedCard && (kind === "wifi" || kind === "ethernet" || kind === "uart") ? loadedCard.implicitHeight : 570
                        z: root.expandedCardIndex === index ? 2 : 1
                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Loader {
                            id: loader; anchors.fill: parent
                            source: root.cardSources[kind]
                            onLoaded: {
                                if (kind === "ethernet" || kind === "uart") item.linkKind = kind
                                if (kind === "wifi") {
                                    item.preview = Qt.binding(function() { return _qopenhd.debugMenuPreview || root.simulatedSystem })
                                    item.sample = Qt.binding(function() { return _ohdSystemGround.wave_rx })
                                    item.transmitter = _ohdSystemAir
                                    item.receiver = _ohdSystemGround
                                    item.air = _ohdSystemAirSettingsModel
                                    item.ground = _ohdSystemGroundSettings
                                    item.airAlive = Qt.binding(function() { return _ohdSystemAir.is_alive })
                                    item.groundAlive = Qt.binding(function() { return _ohdSystemGround.is_alive })
                                    item.ink = Qt.binding(function() { return settings_form.primaryText })
                                    item.muted = Qt.binding(function() { return settings_form.secondaryText })
                                    item.panel = Qt.binding(function() { return settings_form.panelBackgroundRaised })
                                    item.edge = Qt.binding(function() { return settings_form.lineColor })
                                    item.accent = Qt.binding(function() { return settings_form.accentColor })
                                    item.good = Qt.binding(function() { return settings_form.goodColor })
                                }
                                item.host = root
                                item.cardIndex = index
                                item.keyboardSelected = Qt.binding(function() { return cell.activeFocus })
                            }
                        }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Escape && root.expandedCardIndex === index) {
                                root.collapseCard(index); event.accepted = true
                            } else if (root.expandedCardIndex >= 0) {
                                event.accepted = true
                            } else if (event.key === Qt.Key_Right) { root.focusCard(index + 1); event.accepted = true }
                            else if (event.key === Qt.Key_Left) { root.focusCard(index - 1); event.accepted = true }
                            else if (event.key === Qt.Key_Down) { root.focusCard(index + root.cardColumns); event.accepted = true }
                            else if (event.key === Qt.Key_Up) {
                                if (index < root.cardColumns) settings_form.side_bar_regain_focus(); else root.focusCard(index - root.cardColumns)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.enterCard(index); event.accepted = true
                            } else if (event.key === Qt.Key_Escape) { root.backRequested(); event.accepted = true }
                        }
                    }
                }
                Rectangle {
                    visible: activeLinks.count === 0; width: cardsFlow.width; height: 150; radius: 10
                    color: settings_form.panelBackgroundRaised; border.color: settings_form.lineColor
                    Column {
                        anchors.centerIn: parent; spacing: 8
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "\uf1eb"; font.family: "Font Awesome 5 Free"; font.pixelSize: MenuTypography.sectionIcon; color: settings_form.secondaryText }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("No active links yet"); color: settings_form.primaryText; font.pixelSize: MenuTypography.body; font.family: MenuTypography.family; font.bold: true }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Connect an OpenHD unit to view available links."); color: settings_form.secondaryText; font.pixelSize: MenuTypography.helper; font.family: MenuTypography.family }
                    }
                }
            }
            LinkEncryptionControl { width: parent.width }
            Rectangle {
                objectName: "totalLinkUsageSection"
                visible: root.wifiActive() || root.ethernetActive() || root.visibleReportedUsage.length > 0 || (root.developer && (_qopenhd.debugMenuPreview || settings.dev_show_link_usage))
                width: parent.width
                height: visible ? totalUsageMeter.implicitHeight + 24 : 0
                radius: 10
                color: settings_form.panelBackgroundRaised
                border.color: settings_form.lineColor
                LinkUsageMeter {
                    id: totalUsageMeter
                    anchors.fill: parent
                    anchors.margins: 12
                    usage: root.totalUsage
                    title: qsTr("Total Link Usage")
                    allocationControls: true
                    onAllocationRequested: allocationPopup.open()
                }
            }
        }
    }

    LinkAllocationPopup {
        id: allocationPopup
        usage: root.ethernetActive() ? root.usageFor("ethernet") || {id: 2} : root.usageFor("wifi")
        linkUsages: root.visibleReportedUsage
    }
    onVisibleChanged: if (!visible) allocationPopup.close()

    PopupScanChannels { id: scanPopup }
    PopupAnalyzeChannels { id: analyzePopup }
    DialoqueFreqChangeGndOnly { id: singleUnitFrequencyDialog }
    DialoqueFreqChangeAirGnd { id: frequencyDialog }
}

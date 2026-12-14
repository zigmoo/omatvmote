import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

FloatingWindow {
    id: window

    FileView {
        id: titlebarIdentity
        path: StandardPaths.writableLocation(StandardPaths.GenericCacheLocation) + "/omatvmote/titlebar/TitlebarIdentity.qml"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }
    Loader {
        source: titlebarIdentity.text() ? titlebarIdentity.path : ""
        // Wayland resets the app ID when the same window is shown again.
        onLoaded: item.targetWindow = Qt.binding(function() {
            return window.visible ? titlebar.Window.window : null
        })
    }

    // Live Omarchy theme tokens supplied by Service.qml
    property color themeBackground: "#171c24"
    property color themeForeground: "#e9ecef"
    property color themeAccent: "#93c5aa"
    property color themeWarning: "#edb17a"
    property color themeUrgent: "#e06c75"
    property color themeMuted: "#8d99ae"

    readonly property color surfaceBase: Qt.lighter(themeBackground, 1.18)
    readonly property color surfaceRaised: Qt.lighter(themeBackground, 1.32)
    readonly property color surfaceHover: Qt.lighter(themeBackground, 1.48)
    readonly property color surfaceBorder: Qt.alpha(themeForeground, 0.14)

    Commons.Translations {
        id: strings
        directory: Qt.resolvedUrl("../i18n")
    }
    function t(key) { return strings.t(key) }

    Settings {
        id: prefs
        location: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/omatvmote/ui.ini"
        property int windowWidth: 820
        property int windowHeight: 640
        property int interfaceScalePercent: 100
        property string lastAddress: ""
        property string savedHostsJson: "[]"
        property int skipSeconds: 15
        property bool autoConnectOnOpen: true
    }

    readonly property int minScale: 70
    readonly property int maxScale: 140
    readonly property int scaleStep: 10
    readonly property int interfaceScalePercent: Math.max(minScale, Math.min(maxScale, prefs.interfaceScalePercent))
    readonly property real interfaceScale: interfaceScalePercent / 100
    readonly property size compactLayoutSize: Qt.size(760, 580)
    readonly property real fittedInterfaceScale: interfaceScale * Math.min(1,
        width > 0 ? width / (compactLayoutSize.width * interfaceScale) : 1,
        !collapsed && height > 0 ? height / (compactLayoutSize.height * interfaceScale) : 1)

    function setInterfaceScale(pct) {
        prefs.interfaceScalePercent = Math.max(minScale, Math.min(maxScale, pct))
    }

    property bool collapsed: false
    readonly property int collapsedHeight: Math.ceil(titlebar.height * fittedInterfaceScale)
    property int expandedWidth: Math.max(660, prefs.windowWidth)
    property int expandedHeight: Math.max(520, prefs.windowHeight)

    title: "OmaTVMote"
    visible: false
    implicitWidth: expandedWidth
    implicitHeight: collapsed ? collapsedHeight : expandedHeight
    minimumSize: Qt.size(620, collapsed ? collapsedHeight : 480)
    maximumSize: Qt.size(16777215, collapsed ? collapsedHeight : 16777215)
    color: themeBackground

    // ---- Reactive Controller State
    property string topTab: "controls" // controls | config | about | readme
    property string currentSection: "remote" // remote | apps | stream | devices | info
    property var aboutData: null
    property bool loadingAbout: false
    property var readmeData: null
    property bool loadingReadme: false
    property bool workerReady: false
    property string pyatvVersion: ""
    property bool connected: false
    property bool connecting: false
    property bool scanning: false
    property bool refreshing: false
    property bool keyboardRemoteMode: true
    property string padMode: "dpad" // dpad | touchpad
    property string inputActionMode: "SingleTap" // SingleTap | DoubleTap | Hold

    property string errorMessage: ""
    property string statusMessage: ""
    property string lastActionFeedback: ""
    property string flashAction: ""

    // Keyboard & Vi navigation state across all tabs
    readonly property var sectionOrder: ["remote", "stream", "devices", "apps", "info"]
    readonly property var allNavOrder: ["remote", "stream", "devices", "apps", "info", "config", "about", "readme"]
    readonly property var pairingProtocols: ["Companion", "AirPlay", "DMAP", "MRP", "RAOP"]
    property int appsNavIndex: 0
    property int streamNavIndex: 0
    property int devicesNavIndex: 0

    property var activeDevice: null
    property var discoveredDevices: []
    property string deviceCategoryFilter: "all" // all | apple_tv | homepod | other
    property var featuresMap: ({})
    property var playingData: ({
        media_type: "Unknown",
        device_state: "Idle",
        title: "",
        artist: "",
        album: "",
        genre: "",
        series_name: "",
        season_number: null,
        episode_number: null,
        position: 0,
        total_time: 0,
        repeat: "Off",
        shuffle: "Off",
        app_name: "",
        app_id: ""
    })
    property string artworkPath: ""
    property real volumePercent: 0
    property bool volumeAvailable: false
    property var outputDevices: []
    property string powerState: "Unknown"
    property string keyboardFocus: "Unknown"
    property string keyboardText: ""
    property string keyboardTransport: "unavailable" // companion | dacp_experimental | unavailable
    property bool liveTypeOpen: false
    property bool liveTypeStreamOnKeystroke: true
    property bool liveTypeMaskInput: false
    property var appsList: []
    property var accountsList: []

    // Pairing workflow state
    property bool pairingActive: false
    property string pairingProtocol: "Companion"
    property string pairingTargetAddress: ""
    property string pairingDeviceName: ""
    property bool pairingDeviceProvidesPin: true
    property string pairingGeneratedPin: ""

    // AirPlay Hyprland window / monitor cast state
    property var castSources: []
    property string castLanIp: ""
    property int castPort: 8765
    property string castUfwCommand: "sudo ufw allow from 10.0.1.0/24 to any port 8765"
    property bool castGsrAvailable: true
    property bool castFfmpegAvailable: true
    property bool castActive: false
    property bool castStarting: false
    property string castLabel: ""
    property string castSourceType: ""
    property string castSourceName: ""
    property string castAppClass: ""
    property string castMonitor: ""
    property string castWorkspace: ""
    property string castResolution: ""
    property string castStreamUrl: ""
    property string castPreviewUrl: ""
    property string castSnapshotUrl: ""
    property bool castInlinePreviewOpen: false
    property bool castInlinePreviewMuted: true
    property int castThumbTick: 0
    property var castHttpHits: []
    property int castFps: 30
    property bool castIncludeAudio: false

    // Two-step UFW firewall authorization state (polkit fingerprint/password -> open LAN port)
    property bool fwUfwActive: true
    property bool fwPortOpen: false
    property bool fwAuthorized: false
    property bool fwBusy: false
    property string fwSubnet: "10.0.1.0/24"
    property bool fwPkexecAvailable: true

    property int nextReqId: 1
    property var pendingCommands: []

    // Summary properties read by Service.qml / BarWidget.qml
    readonly property string deviceName: activeDevice && activeDevice.name ? String(activeDevice.name) : ""
    readonly property string deviceAddress: activeDevice && activeDevice.address ? String(activeDevice.address) : ""
    readonly property string deviceModel: activeDevice && activeDevice.model_str ? String(activeDevice.model_str) : ""
    readonly property var deviceSpecs: activeDevice && activeDevice.specs ? activeDevice.specs : null
    readonly property string deviceGeneration: deviceSpecs && deviceSpecs.generation ? String(deviceSpecs.generation) : deviceModel
    readonly property bool isHomePodDevice: !!(activeDevice && activeDevice.category === "homepod")
    readonly property bool isModernTvOsDevice: !!(activeDevice && !isHomePodDevice && ((deviceSpecs && deviceSpecs.supports_tvos_companion) || activeDevice.os === "TvOS"))
    readonly property bool isLegacyAtvDevice: !!(activeDevice && !isHomePodDevice && !isModernTvOsDevice)
    // Exact physical remote profile per Apple TV hardware generation:
    //   "homepod"         -> HomePod / HomePod mini (audio-only controls)
    //   "legacy_aluminum" -> Apple TV 2nd/3rd Gen (AppleTV2,1 / 3,1 / 3,2): Aluminum Apple Remote
    //   "siri_gen1"       -> Apple TV HD (4th Gen, AppleTV5,3) & 4K (1st Gen, AppleTV6,2): Black glass Siri Remote 1st Gen (MENU key)
    //   "siri_gen2"       -> Apple TV 4K (2nd Gen, AppleTV11,1): Aluminum Siri Remote 2nd Gen (< Back chevron, Clickpad ring, Power, Mute)
    //   "siri_gen3"       -> Apple TV 4K (3rd Gen+, AppleTV14,1+): Aluminum Siri Remote 3rd Gen (< Back chevron, Clickpad ring, Power, Mute)
    readonly property string remoteProfile: {
        if (isHomePodDevice) return "homepod"
        if (isLegacyAtvDevice) return "legacy_aluminum"
        var raw = activeDevice && activeDevice.raw_model ? String(activeDevice.raw_model) : ""
        var gen = deviceGeneration || ""
        if (raw === "AppleTV5,3" || raw === "AppleTV6,2" || gen.indexOf("HD") !== -1 || gen.indexOf("4K (1st Gen)") !== -1)
            return "siri_gen1"
        if (raw === "AppleTV11,1" || gen.indexOf("4K (2nd Gen)") !== -1)
            return "siri_gen2"
        if (raw === "AppleTV14,1" || gen.indexOf("4K (3rd Gen)") !== -1)
            return "siri_gen3"
        return isModernTvOsDevice ? "siri_gen3" : "legacy_aluminum"
    }
    readonly property bool isSiriRemoteGen1: remoteProfile === "siri_gen1"
    readonly property bool isSiriRemoteGen2OrNewer: remoteProfile === "siri_gen2" || remoteProfile === "siri_gen3"
    readonly property string remoteProfileTitle: {
        if (remoteProfile === "legacy_aluminum") return "󰑔  Apple Remote · Gen 2/3 (DMAP)"
        if (remoteProfile === "siri_gen1") return "󰻅  Siri Remote (1st Gen) · tvOS"
        if (remoteProfile === "siri_gen2") return "󰻅  Siri Remote (2nd Gen) · tvOS"
        if (remoteProfile === "siri_gen3") return "󰻅  Siri Remote (3rd Gen) · tvOS"
        return "󰻅  Siri Remote · tvOS"
    }
    readonly property bool companionPaired: {
        if (!activeDevice || !activeDevice.services) return false
        for (var i = 0; i < activeDevice.services.length; i++) {
            var s = activeDevice.services[i]
            if (s.protocol === "Companion" && s.paired) return true
        }
        return false
    }
    readonly property bool airPlayPaired: {
        if (!activeDevice || !activeDevice.services) return false
        var hasAirPlay = false
        for (var i = 0; i < activeDevice.services.length; i++) {
            var s = activeDevice.services[i]
            if (s.protocol === "AirPlay") {
                hasAirPlay = true
                if (s.paired || s.pairing !== "Mandatory") return true
            }
        }
        return !hasAirPlay
    }
    readonly property bool needsCompanionPairing: connected && isModernTvOsDevice && !companionPaired
    readonly property bool needsAirPlayPairing: connected && isModernTvOsDevice && !airPlayPaired
    readonly property string deviceSpecsSummary: {
        if (!activeDevice) return ""
        var parts = []
        if (deviceSpecs && deviceSpecs.summary) {
            parts.push(String(deviceSpecs.summary))
        } else {
            if (deviceModel) parts.push(deviceModel)
            if (activeDevice.os) parts.push(activeDevice.os + (activeDevice.version ? (" " + activeDevice.version) : ""))
        }
        if (activeDevice.raw_model && parts.join(" ").indexOf(activeDevice.raw_model) === -1)
            parts.push(String(activeDevice.raw_model))
        if (activeDevice.mac)
            parts.push("MAC " + String(activeDevice.mac))
        return parts.join(" · ")
    }
    readonly property var onlineAppleTvs: {
        var list = discoveredDevices || []
        return list.filter(function(d) { return d && d.category === "apple_tv" })
    }
    readonly property var onlineHomePods: {
        var list = discoveredDevices || []
        return list.filter(function(d) { return d && d.category === "homepod" })
    }
    readonly property var onlineOtherAirPlay: {
        var list = discoveredDevices || []
        return list.filter(function(d) { return d && d.category !== "apple_tv" && d.category !== "homepod" })
    }
    readonly property var visibleDiscoveredDevices: {
        var list = discoveredDevices || []
        if (deviceCategoryFilter === "apple_tv") return onlineAppleTvs
        if (deviceCategoryFilter === "homepod") return onlineHomePods
        if (deviceCategoryFilter === "other") return onlineOtherAirPlay
        return list
    }

    function deviceCategoryIcon(cat) {
        if (cat === "apple_tv") return "󰠹"
        if (cat === "homepod") return "󰓃"
        if (cat === "mac") return "󰌢"
        return "󰄘"
    }

    function deviceCategoryLabel(cat) {
        if (cat === "apple_tv") return "Apple TV"
        if (cat === "homepod") return "HomePod"
        if (cat === "mac") return "Mac"
        return "AirPlay"
    }

    function deviceCategoryColor(cat) {
        if (cat === "apple_tv") return themeAccent
        if (cat === "homepod") return themeWarning
        return Qt.alpha(themeForeground, 0.72)
    }

    readonly property var dropdownDevices: {
        var list = []
        var seen = ({})
        var source = discoveredDevices || []
        for (var i = 0; i < source.length; i++) {
            var d = source[i]
            if (!d || !d.address) continue
            seen[d.address] = true
            var cat = String(d.category || "airplay")
            list.push({
                name: String(d.name || d.address),
                address: String(d.address),
                identifier: String(d.identifier || ""),
                short_gen: String(d.short_gen || d.model_str || ""),
                category: cat,
                type_label: String(d.type_label || deviceCategoryLabel(cat)),
                online: true,
                label: String(d.name || d.address) + " · " + String(d.address)
                    + (d.short_gen ? (" · " + String(d.short_gen)) : "")
            })
        }
        if (activeDevice && activeDevice.address && !seen[activeDevice.address]) {
            seen[activeDevice.address] = true
            var aCat = String(activeDevice.category || "apple_tv")
            list.unshift({
                name: String(activeDevice.name || activeDevice.address),
                address: String(activeDevice.address),
                identifier: String(activeDevice.identifier || ""),
                short_gen: String(activeDevice.short_gen || deviceGeneration || ""),
                category: aCat,
                type_label: String(activeDevice.type_label || deviceCategoryLabel(aCat)),
                online: connected,
                label: String(activeDevice.name || activeDevice.address) + " · " + String(activeDevice.address)
                    + (activeDevice.short_gen ? (" · " + String(activeDevice.short_gen)) : "")
            })
        }
        var saved = savedHosts || []
        for (var j = 0; j < saved.length; j++) {
            var host = String(saved[j] || "")
            if (host && !seen[host]) {
                seen[host] = true
                list.push({
                    name: host,
                    address: host,
                    identifier: "",
                    short_gen: "Saved",
                    category: "apple_tv",
                    type_label: "Saved",
                    online: false,
                    label: host + " · Saved"
                })
            }
        }
        return list
    }
    readonly property int activeDropdownIndex: {
        var addr = deviceAddress || prefs.lastAddress || ""
        for (var i = 0; i < dropdownDevices.length; i++) {
            if (dropdownDevices[i].address === addr) return i
        }
        return dropdownDevices.length > 0 ? 0 : -1
    }
    readonly property string deviceState: (playingData && playingData.device_state && playingData.device_state !== "Idle")
        ? String(playingData.device_state)
        : (castActive ? "Playing" : (playingData && playingData.device_state ? String(playingData.device_state) : "Idle"))
    readonly property string nowPlayingTitle: {
        var t = playingData && playingData.title ? String(playingData.title) : ""
        if (t.length > 0) return t
        if (castActive) return castSourceName || castLabel
        return ""
    }

    readonly property var savedHosts: {
        try {
            var arr = JSON.parse(prefs.savedHostsJson || "[]")
            if (Array.isArray(arr)) return arr
        } catch (e) {}
        return []
    }

    function saveHostsList(list) {
        var clean = []
        for (var i = 0; i < list.length; i++) {
            var h = String(list[i] || "").trim()
            if (h.length > 0 && clean.indexOf(h) === -1) clean.push(h)
        }
        prefs.savedHostsJson = JSON.stringify(clean)
    }

    function addSavedHost(host) {
        var h = String(host || "").trim()
        if (!h) return
        var list = savedHosts.slice()
        if (list.indexOf(h) === -1) {
            list.push(h)
            saveHostsList(list)
        }
    }

    function removeSavedHost(host) {
        var list = savedHosts.filter(function(item) { return item !== host })
        saveHostsList(list)
    }

    function featureState(name) {
        if (!featuresMap || !featuresMap[name]) return "Unknown"
        return String(featuresMap[name])
    }

    function isFeatureSupported(name) {
        if (!connected) return true
        var st = featureState(name)
        return st !== "Unsupported"
    }

    function formatTime(sec) {
        var total = Math.max(0, Math.floor(Number(sec) || 0))
        var h = Math.floor(total / 3600)
        var m = Math.floor((total % 3600) / 60)
        var s = total % 60
        var mm = m < 10 && h > 0 ? "0" + m : String(m)
        var ss = s < 10 ? "0" + s : String(s)
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }

    function featureEntries() {
        var out = []
        if (!featuresMap) return out
        var keys = Object.keys(featuresMap).sort()
        for (var i = 0; i < keys.length; i++) {
            out.push({ name: keys[i], state: String(featuresMap[keys[i]]) })
        }
        return out
    }

    function filteredApps(query) {
        var q = String(query || "").trim().toLowerCase()
        if (!q) return appsList
        return appsList.filter(function(a) {
            return String(a.name || "").toLowerCase().indexOf(q) !== -1
                || String(a.identifier || "").toLowerCase().indexOf(q) !== -1
        })
    }

    readonly property string workerLauncherPath: decodeURIComponent(
        Qt.resolvedUrl("../bin/omatvmote_python.sh").toString().replace(/^file:\/\//, "")
    )

    // ---- Persistent NDJSON Worker Process
    Process {
        id: workerProc
        stdinEnabled: true
        command: [window.workerLauncherPath, "--serve"]
        stdout: SplitParser {
            onRead: function(line) {
                window.handleWorkerLine(line)
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var clean = String(line || "").trim()
                if (clean.length > 0 && !window.errorMessage)
                    window.errorMessage = clean
            }
        }
        onExited: function(code) {
            window.workerReady = false
            window.connecting = false
            window.scanning = false
            if (window.connected) {
                window.connected = false
                window.activeDevice = null
            }
            if (window.visible && code !== 0)
                window.errorMessage = window.t("error.worker")
        }
    }

    function ensureWorkerRunning() {
        if (!workerProc.running) {
            workerReady = false
            workerProc.running = true
        }
    }

    function stopWorker() {
        if (workerProc.running) {
            try {
                workerProc.write(JSON.stringify({ id: nextReqId++, cmd: "quit" }) + "\n")
            } catch (e) {}
            workerStopTimer.restart()
        }
        workerReady = false
        connected = false
        connecting = false
        scanning = false
        pendingCommands = []
    }

    Timer {
        id: workerStopTimer
        interval: 450
        onTriggered: {
            if (workerProc.running && !window.visible)
                workerProc.running = false
        }
    }

    function sendWorkerCommand(payload) {
        ensureWorkerRunning()
        var obj = Object.assign({}, payload)
        obj.id = nextReqId++
        if (!workerReady) {
            pendingCommands.push(obj)
            return obj.id
        }
        try {
            workerProc.write(JSON.stringify(obj) + "\n")
        } catch (err) {
            errorMessage = String(err)
        }
        return obj.id
    }

    function flushPendingCommands() {
        if (!workerReady || pendingCommands.length === 0) return
        var queue = pendingCommands.slice()
        pendingCommands = []
        for (var i = 0; i < queue.length; i++) {
            try {
                workerProc.write(JSON.stringify(queue[i]) + "\n")
            } catch (err) {
                errorMessage = String(err)
            }
        }
    }

    function applyStatePayload(data) {
        if (!data) return
        if (data.connected !== undefined) connected = !!data.connected
        if (data.device !== undefined) {
            activeDevice = data.device
            // Sync refreshed device metadata (e.g. updated Apple TV name) back into discoveredDevices
            if (activeDevice && activeDevice.address && discoveredDevices && discoveredDevices.length > 0) {
                var aAddr = String(activeDevice.address)
                var updatedList = []
                var changed = false
                for (var di = 0; di < discoveredDevices.length; di++) {
                    var item = discoveredDevices[di]
                    if (item && String(item.address || "") === aAddr) {
                        updatedList.push(activeDevice)
                        changed = true
                    } else {
                        updatedList.push(item)
                    }
                }
                if (changed) discoveredDevices = updatedList
            }
        }
        if (data.features) featuresMap = data.features
        if (data.playing) playingData = data.playing
        if (data.artwork !== undefined) artworkPath = String(data.artwork || "")
        if (data.volume !== undefined && data.volume !== null) {
            volumePercent = Number(data.volume)
            volumeAvailable = true
        } else if (data.features) {
            volumeAvailable = (data.features.Volume === "Available" || data.features.SetVolume === "Available")
        }
        if (data.output_devices) outputDevices = data.output_devices
        if (data.power_state) powerState = String(data.power_state)
        if (data.keyboard_focus) keyboardFocus = String(data.keyboard_focus)
        if (data.keyboard_text !== undefined) keyboardText = String(data.keyboard_text || "")
        if (data.keyboard_transport) keyboardTransport = String(data.keyboard_transport)
    }

    function handleWorkerLine(line) {
        var text = String(line || "").trim()
        if (!text) return
        var msg = null
        try {
            msg = JSON.parse(text)
        } catch (e) {
            return
        }
        if (!msg || !msg.type) return

        if (msg.type === "ready") {
            workerReady = true
            pyatvVersion = String(msg.pyatv_version || "")
            if (!msg.pyatv_available) {
                errorMessage = String(msg.error || "pyatv is not installed")
                return
            }
            errorMessage = ""
            flushPendingCommands()
            return
        }

        if (msg.type === "event") {
            if (msg.event === "playing" && msg.playing) {
                playingData = msg.playing
            } else if (msg.event === "artwork") {
                artworkPath = String(msg.path || "")
            } else if (msg.event === "volume" && msg.volume !== null && msg.volume !== undefined) {
                volumePercent = Number(msg.volume)
                volumeAvailable = true
            } else if (msg.event === "output_devices" && msg.output_devices) {
                outputDevices = msg.output_devices
            } else if (msg.event === "power" && msg.power_state) {
                powerState = String(msg.power_state)
            } else if (msg.event === "keyboard_focus" && msg.focus_state) {
                var prevFocus = keyboardFocus
                keyboardFocus = String(msg.focus_state)
                if (keyboardFocus === "Focused" && prevFocus !== "Focused" && window.visible) {
                    openLiveType(true)
                }
            } else if (msg.event === "cast" && msg.cast) {
                applyCastPayload(msg.cast)
            } else if (msg.event === "disconnected") {
                connected = false
                connecting = false
                castActive = false
                castStarting = false
                castStreamUrl = ""
                statusMessage = String(msg.reason || window.t("status.disconnected"))
            }
            return
        }

        if (msg.type === "response") {
            var cmd = String(msg.cmd || "")
            if (cmd === "scan") scanning = false
            if (cmd === "connect") connecting = false
            if (cmd === "refresh") refreshing = false
            if (cmd === "cast_start" || cmd === "cast_stop") castStarting = false
            if (cmd === "firewall_auth" || cmd === "firewall_open" || cmd === "firewall_cancel") fwBusy = false
            if (cmd === "about") loadingAbout = false
            if (cmd === "readme") loadingReadme = false

            if (!msg.ok) {
                errorMessage = String(msg.error || "Command failed")
                return
            }

            errorMessage = ""
            var data = msg.data || {}
            if (cmd === "about") {
                aboutData = data
            } else if (cmd === "readme") {
                readmeData = data
            } else if (cmd === "scan") {
                discoveredDevices = data.devices || []
                // Keep activeDevice name/metadata synced with freshly scanned LAN entries (e.g. after Apple TV rename)
                if (activeDevice && activeDevice.address) {
                    var curAddr = String(activeDevice.address)
                    for (var si = 0; si < discoveredDevices.length; si++) {
                        var scanned = discoveredDevices[si]
                        if (scanned && String(scanned.address || "") === curAddr) {
                            var merged = Object.assign({}, activeDevice, {
                                name: scanned.name || activeDevice.name,
                                services: scanned.services || activeDevice.services,
                                specs: scanned.specs || activeDevice.specs,
                                short_gen: scanned.short_gen || activeDevice.short_gen,
                                os: scanned.os || activeDevice.os,
                                version: scanned.version || activeDevice.version
                            })
                            activeDevice = merged
                            break
                        }
                    }
                }
                var tvCount = discoveredDevices.filter(function(d) { return d && d.category === "apple_tv" }).length
                statusMessage = tvCount > 0
                    ? ("Online: " + tvCount + " Apple TV" + (tvCount === 1 ? "" : "s")
                        + (discoveredDevices.length > tvCount ? (" · " + discoveredDevices.length + " AirPlay total") : ""))
                    : (discoveredDevices.length > 0
                        ? ("Found " + discoveredDevices.length + " AirPlay device" + (discoveredDevices.length === 1 ? "" : "s"))
                        : "No Apple TVs found")
            } else if (cmd === "connect" || cmd === "refresh") {
                applyStatePayload(data)
                if (cmd === "connect" && activeDevice && activeDevice.address) {
                    prefs.lastAddress = String(activeDevice.address)
                    addSavedHost(activeDevice.address)
                    statusMessage = "Connected to " + (activeDevice.name || activeDevice.address)
                } else if (cmd === "refresh" && activeDevice) {
                    statusMessage = "Refreshed " + (activeDevice.name || activeDevice.address || "device")
                }
            } else if (cmd === "disconnect") {
                connected = false
                activeDevice = null
                featuresMap = ({})
                artworkPath = ""
                appsList = []
                accountsList = []
                statusMessage = window.t("status.disconnected")
            } else if (cmd === "remote") {
                lastActionFeedback = String(data.action || "")
                feedbackClearTimer.restart()
            } else if (cmd === "audio") {
                if (data.volume !== undefined && data.volume !== null) {
                    volumePercent = Number(data.volume)
                    volumeAvailable = true
                }
                if (data.output_devices) outputDevices = data.output_devices
            } else if (cmd === "power") {
                if (data.power_state) powerState = String(data.power_state)
                statusMessage = "Power: " + powerState
            } else if (cmd === "keyboard") {
                if (data.keyboard_focus) keyboardFocus = String(data.keyboard_focus)
                if (data.keyboard_text !== undefined) keyboardText = String(data.keyboard_text || "")
                if (data.keyboard_transport) keyboardTransport = String(data.keyboard_transport)
                statusMessage = data.keyboard_transport === "dacp_experimental"
                    ? "Sent text via Gen 3 DACP (experimental)"
                    : "TV keyboard updated"
            } else if (cmd === "apps") {
                if (data.apps) {
                    appsList = data.apps
                    statusMessage = "Loaded " + appsList.length + " apps"
                } else if (data.launched) {
                    statusMessage = "Launched " + data.launched
                }
            } else if (cmd === "accounts") {
                if (data.accounts) {
                    accountsList = data.accounts
                    statusMessage = "Loaded " + accountsList.length + " accounts"
                } else if (data.switched) {
                    statusMessage = "Switched account"
                }
            } else if (cmd === "stream") {
                if (data.streaming) statusMessage = "Streaming: " + data.streaming
                else if (data.closed) statusMessage = "AirPlay stream closed"
            } else if (cmd === "cast_sources") {
                castSources = data.sources || []
                if (data.lan_ip) castLanIp = String(data.lan_ip)
                if (data.subnet) fwSubnet = String(data.subnet)
                if (data.port) castPort = Number(data.port)
                if (data.ufw_command) castUfwCommand = String(data.ufw_command)
                castGsrAvailable = !!data.gsr_available
                castFfmpegAvailable = !!data.ffmpeg_available
                if (data.firewall) applyFirewallPayload(data.firewall)
                if (data.cast) applyCastPayload(data.cast)
            } else if (cmd === "firewall_status" || cmd === "firewall_auth" || cmd === "firewall_open" || cmd === "firewall_cancel") {
                if (data.firewall) applyFirewallPayload(data.firewall)
                if (cmd === "firewall_auth" && fwAuthorized)
                    statusMessage = "Authorized! Click 'Open LAN Port " + castPort + "' to allow AirPlay HLS from " + fwSubnet
                else if (cmd === "firewall_open" && fwPortOpen)
                    statusMessage = "Opened LAN TCP+UDP port " + castPort + " (" + fwSubnet + ") in UFW"
                else if (cmd === "firewall_cancel")
                    statusMessage = "Firewall authorization cancelled"
            } else if (cmd === "cast_start" || cmd === "cast_stop" || cmd === "cast_status") {
                applyCastPayload(data.cast || {})
                if (cmd === "cast_start" && castActive)
                    statusMessage = "Casting to " + (deviceName || "Apple TV") + ": " + (castSourceName || castLabel)
                else if (cmd === "cast_stop")
                    statusMessage = "Stopped AirPlay window cast"
            } else if (cmd === "pair_begin") {
                pairingActive = true
                pairingDeviceName = String(data.name || data.address || "Apple TV")
                pairingProtocol = String(data.protocol || pairingProtocol)
                pairingDeviceProvidesPin = !!data.device_provides_pin
                pairingGeneratedPin = String(data.generated_pin || "")
                statusMessage = "Pairing started (" + pairingProtocol + ")"
            } else if (cmd === "pair_finish") {
                pairingActive = false
                pairingGeneratedPin = ""
                statusMessage = data.paired
                    ? ("Paired " + (data.name || "Apple TV") + " (" + (data.protocol || "") + ") — reconnecting…")
                    : "Pairing did not complete"
                scanDevices()
                if (data.paired && (data.address || deviceAddress))
                    connectToAddress(data.address || deviceAddress)
            } else if (cmd === "pair_cancel") {
                pairingActive = false
                pairingGeneratedPin = ""
                statusMessage = "Pairing cancelled"
            } else if (cmd === "forget_device") {
                connected = false
                activeDevice = null
                featuresMap = ({})
                artworkPath = ""
                statusMessage = data.removed
                    ? ("Forgot pairing for " + (data.name || data.address || "device"))
                    : ("No stored pairing found for " + (data.name || data.address || "device"))
                scanDevices()
            }
        }
    }

    Timer {
        id: feedbackClearTimer
        interval: 1200
        onTriggered: window.lastActionFeedback = ""
    }

    Timer {
        id: flashClearTimer
        interval: 150
        onTriggered: window.flashAction = ""
    }

    function triggerFlash(actionName) {
        flashAction = String(actionName || "")
        flashClearTimer.restart()
    }

    // Periodic position tick while playing and visible
    Timer {
        id: playbackTickTimer
        interval: 1000
        repeat: true
        running: window.visible && window.connected && window.deviceState === "Playing" && (window.playingData.total_time || 0) > 0
        onTriggered: {
            if (window.playingData && window.playingData.position < window.playingData.total_time) {
                var copy = Object.assign({}, window.playingData)
                copy.position = Math.min(copy.total_time, (copy.position || 0) + 1)
                window.playingData = copy
            }
        }
    }

    // ---- High-level Actions
    function scanDevices() {
        scanning = true
        errorMessage = ""
        sendWorkerCommand({ cmd: "scan", hosts: savedHosts, mdns: true, timeout: 3 })
    }

    function connectToAddress(address, identifier) {
        var clean = String(address || "").trim()
        if (!clean && !identifier) return
        connecting = true
        errorMessage = ""
        featuresMap = ({})
        volumeAvailable = false
        padMode = "dpad"
        if (clean) addSavedHost(clean)
        sendWorkerCommand({ cmd: "connect", address: clean, identifier: String(identifier || "") })
    }

    function disconnectDevice() {
        sendWorkerCommand({ cmd: "disconnect" })
    }

    function refreshDevice() {
        refocusSurface()
        statusMessage = connected ? "Refreshing device & LAN list…" : "Scanning LAN devices…"
        if (connected) {
            refreshing = true
            sendWorkerCommand({ cmd: "refresh" })
            if (isFeatureSupported("AppList")) loadApps()
            if (isFeatureSupported("AccountList")) loadAccounts()
        }
        scanDevices()
    }

    function sendRemoteAction(action, overrideInputAction) {
        refocusSurface()
        if (!connected) {
            errorMessage = "Connect to an Apple TV first"
            return
        }
        triggerFlash(action)
        sendWorkerCommand({
            cmd: "remote",
            action: action,
            input_action: overrideInputAction || inputActionMode
        })
    }

    function sendSkip(direction) {
        refocusSurface()
        if (!connected) {
            errorMessage = "Connect to an Apple TV first"
            return
        }
        triggerFlash(direction > 0 ? "skip_forward" : "skip_backward")
        sendWorkerCommand({
            cmd: "remote",
            action: direction > 0 ? "skip_forward" : "skip_backward",
            seconds: prefs.skipSeconds
        })
    }

    function seekTo(positionSec) {
        if (!connected) return
        sendWorkerCommand({ cmd: "remote", action: "set_position", position: Math.max(0, Math.round(positionSec)) })
    }

    function setRepeatMode(mode) {
        if (!connected) return
        sendWorkerCommand({ cmd: "remote", action: "set_repeat", repeat: mode })
    }

    function setShuffleMode(mode) {
        if (!connected) return
        sendWorkerCommand({ cmd: "remote", action: "set_shuffle", shuffle: mode })
    }

    function setVolumeLevel(level) {
        if (!connected) return
        var clamped = Math.max(0, Math.min(100, Number(level) || 0))
        volumePercent = clamped
        sendWorkerCommand({ cmd: "audio", op: "set_volume", level: clamped })
    }

    function sendAudioOp(op, extra) {
        if (!connected) return
        var req = Object.assign({ cmd: "audio", op: op }, extra || {})
        sendWorkerCommand(req)
    }

    function sendPower(op) {
        if (!connected) return
        sendWorkerCommand({ cmd: "power", op: op })
    }

    function sendKeyboardOp(op, text) {
        if (!connected) return
        sendWorkerCommand({ cmd: "keyboard", op: op, text: String(text || "") })
    }

    function openLiveType(autoTriggered) {
        liveTypeOpen = true
        if (keyboardTransport === "companion" && keyboardText.length > 0 && liveTypeInput.text.length === 0)
            liveTypeInput.text = keyboardText
        if (autoTriggered)
            statusMessage = "Apple TV text field focused — type directly on your keyboard"
        Qt.callLater(function() { if (liveTypeInput) liveTypeInput.forceActiveFocus() })
    }

    function closeLiveType() {
        liveTypeDebounce.stop()
        liveTypeOpen = false
        if (liveTypeMaskInput && liveTypeInput)
            liveTypeInput.text = ""
        refocusSurface()
    }

    Timer {
        id: liveTypeDebounce
        interval: 90
        onTriggered: {
            if (!window.connected || !window.liveTypeOpen || !window.liveTypeStreamOnKeystroke) return
            if (window.keyboardTransport === "unavailable") return
            window.sendKeyboardOp("set", liveTypeInput.text)
        }
    }

    function sendTouchSwipe(sx, sy, ex, ey, durMs) {
        if (!connected) return
        sendWorkerCommand({
            cmd: "touch",
            op: "swipe",
            start_x: Math.round(sx),
            start_y: Math.round(sy),
            end_x: Math.round(ex),
            end_y: Math.round(ey),
            duration_ms: Math.round(durMs || 180)
        })
    }

    function sendTouchClick(action) {
        if (!connected) return
        sendWorkerCommand({ cmd: "touch", op: "click", input_action: action || "SingleTap" })
    }

    function loadApps() {
        if (!connected) return
        sendWorkerCommand({ cmd: "apps", op: "list" })
    }

    function launchApp(target) {
        if (!connected) return
        sendWorkerCommand({ cmd: "apps", op: "launch", target: String(target || "").trim() })
    }

    function loadAccounts() {
        if (!connected) return
        sendWorkerCommand({ cmd: "accounts", op: "list" })
    }

    function switchAccount(accountId) {
        if (!connected) return
        sendWorkerCommand({ cmd: "accounts", op: "switch", account_id: String(accountId || "") })
    }

    function streamUrl(url, posSec) {
        if (!connected) return
        var payload = { cmd: "stream", op: "play_url", url: String(url || "").trim() }
        if (posSec !== undefined && posSec !== null && Number(posSec) > 0)
            payload.position = Math.round(Number(posSec))
        sendWorkerCommand(payload)
    }

    function streamLocalFile(filePath) {
        if (!connected) return
        sendWorkerCommand({ cmd: "stream", op: "stream_file", file_path: String(filePath || "").trim() })
    }

    function closeStream() {
        if (castActive) {
            stopCast()
            return
        }
        if (!connected) return
        sendWorkerCommand({ cmd: "stream", op: "close" })
    }

    function loadCastSources() {
        sendWorkerCommand({ cmd: "cast_sources", port: castPort })
    }

    function applyCastPayload(cs) {
        if (!cs) return
        castActive = !!cs.active
        castLabel = String(cs.label || "")
        castSourceType = String(cs.source_type || "")
        castSourceName = String(cs.source_name || "")
        castAppClass = String(cs.app_class || "")
        castMonitor = String(cs.monitor || "")
        castWorkspace = String(cs.workspace || "")
        castResolution = String(cs.resolution || "")
        castStreamUrl = String(cs.stream_url || "")
        castPreviewUrl = String(cs.preview_url || (castStreamUrl ? castStreamUrl.replace(/\/stream\.m3u8$/, "/preview") : ""))
        castSnapshotUrl = String(cs.snapshot_url || (castStreamUrl ? castStreamUrl.replace(/\/stream\.m3u8$/, "/snapshot.jpg") : ""))
        if (!castActive) castInlinePreviewOpen = false
        castHttpHits = cs.http_hits || []
    }

    function startCast(target, label, sourceMeta) {
        refocusSurface()
        if (!connected) {
            errorMessage = "Connect to an Apple TV first"
            return
        }
        castStarting = true
        statusMessage = target === "slurp"
            ? "Click any highlighted window/tile or drag a box to cast…"
            : (target === "portal"
                ? "Choose a Hyprland window in the portal picker…"
                : ("Starting AirPlay cast (" + (label || target) + ")…"))
        sendWorkerCommand({
            cmd: "cast_start",
            target: String(target || "portal"),
            label: String(label || target || "Hyprland Window"),
            fps: castFps,
            audio: castIncludeAudio,
            port: castPort,
            source_meta: sourceMeta || ({})
        })
    }

    function stopCast() {
        refocusSurface()
        castStarting = false
        sendWorkerCommand({ cmd: "cast_stop" })
    }

    function applyFirewallPayload(fw) {
        if (!fw) return
        if (fw.ufw_active !== undefined) fwUfwActive = !!fw.ufw_active
        if (fw.port_open !== undefined) fwPortOpen = !!fw.port_open
        if (fw.authorized !== undefined) fwAuthorized = !!fw.authorized
        if (fw.subnet) fwSubnet = String(fw.subnet)
        if (fw.pkexec_available !== undefined) fwPkexecAvailable = !!fw.pkexec_available
    }

    function authorizeFirewall() {
        refocusSurface()
        fwBusy = true
        statusMessage = "Waiting for fingerprint or password authorization…"
        sendWorkerCommand({ cmd: "firewall_auth", subnet: fwSubnet, port: castPort })
    }

    function openFirewallPort() {
        refocusSurface()
        if (!fwAuthorized) return
        fwBusy = true
        statusMessage = "Opening LAN TCP port " + castPort + " in UFW…"
        sendWorkerCommand({ cmd: "firewall_open" })
    }

    function cancelFirewallAuth() {
        refocusSurface()
        fwBusy = false
        fwAuthorized = false
        sendWorkerCommand({ cmd: "firewall_cancel" })
    }

    function startPairing(address, protocol) {
        var target = String(address || deviceAddress || prefs.lastAddress || "").trim()
        if (!target) {
            errorMessage = "Enter or select an Apple TV address to pair"
            return
        }
        pairingTargetAddress = target
        pairingProtocol = String(protocol || "Companion")
        sendWorkerCommand({ cmd: "pair_begin", address: target, protocol: pairingProtocol })
    }

    function finishPairing(pinStr) {
        sendWorkerCommand({ cmd: "pair_finish", pin: String(pinStr || "").trim() })
    }

    function cancelPairing() {
        sendWorkerCommand({ cmd: "pair_cancel" })
    }

    function forgetSelectedDevice() {
        var target = deviceAddress || prefs.lastAddress || ""
        if (!target) {
            errorMessage = "No Apple TV selected to forget"
            return
        }
        sendWorkerCommand({ cmd: "forget_device", address: target })
    }

    function resetPluginDefaults() {
        prefs.windowWidth = 820
        prefs.windowHeight = 640
        prefs.interfaceScalePercent = 100
        prefs.skipSeconds = 15
        prefs.savedHostsJson = "[]"
        prefs.lastAddress = ""
        prefs.autoConnectOnOpen = true
        expandedWidth = 820
        expandedHeight = 640
        deviceCategoryFilter = "all"
        keyboardRemoteMode = true
        padMode = "dpad"
        inputActionMode = "SingleTap"
        errorMessage = ""
        statusMessage = "OmaTVMote reset to factory defaults"
        if (connected) disconnectDevice()
        scanDevices()
        resizePalette.restart()
    }

    // ---- Window Lifecycle (matches moo.keychron / WebcamTuner pattern)
    function rememberExpandedSize() {
        if (collapsed || width <= 0 || height <= 0) return
        expandedWidth = width
        expandedHeight = height
        prefs.windowWidth = expandedWidth
        prefs.windowHeight = expandedHeight
    }

    function openPalette() {
        collapsed = false
        visible = true
        ensureWorkerRunning()
        scanDevices()
        if (!connected && !connecting && prefs.autoConnectOnOpen && prefs.lastAddress.length > 0) {
            connectToAddress(prefs.lastAddress)
        }
        Qt.callLater(refocusSurface)
    }

    function loadAboutInfo() {
        loadingAbout = true
        sendWorkerCommand({ cmd: "about" })
    }

    function loadReadmeInfo() {
        loadingReadme = true
        sendWorkerCommand({ cmd: "readme" })
    }

    function openSection(name) {
        if (name === "readme") {
            topTab = "readme"
            loadReadmeInfo()
        } else if (name === "about") {
            topTab = "about"
            loadAboutInfo()
        } else if (name === "config") {
            topTab = "config"
        } else if (name === "controls") {
            topTab = "controls"
        } else if (name === "remote" || name === "apps" || name === "stream" || name === "devices" || name === "info") {
            topTab = "controls"
            currentSection = name
            if (name === "stream") loadCastSources()
        }
        openPalette()
    }

    function selectTopTab(tabName) {
        if (tabName !== "controls" && tabName !== "config" && tabName !== "about" && tabName !== "readme") return
        topTab = tabName
        if (tabName === "about") loadAboutInfo()
        if (tabName === "readme") loadReadmeInfo()
        refocusSurface()
    }

    function selectSection(name) {
        if (name === "readme") {
            selectTopTab("readme")
            return
        }
        if (name === "about") {
            selectTopTab("about")
            return
        }
        if (name === "config") {
            selectTopTab("config")
            return
        }
        if (sectionOrder.indexOf(name) === -1) return
        topTab = "controls"
        currentSection = name
        if (name === "devices" && discoveredDevices.length === 0)
            scanDevices()
        if (name === "stream")
            loadCastSources()
        refocusSurface()
    }

    function stepSection(delta) {
        var curKey = (topTab === "readme") ? "readme" : ((topTab === "about") ? "about" : ((topTab === "config") ? "config" : currentSection))
        var idx = allNavOrder.indexOf(curKey)
        if (idx < 0) idx = 0
        var nextIdx = (idx + delta + allNavOrder.length) % allNavOrder.length
        selectSection(allNavOrder[nextIdx])
    }

    function refocusSurface() {
        if (keySink) keySink.forceActiveFocus()
        else if (navRoot) navRoot.forceActiveFocus()
    }

    function activeScrollFlickable() {
        var sv = null
        if (topTab === "readme") sv = readmePanel
        else if (topTab === "about") sv = aboutPanel
        else if (topTab === "config") sv = configPanel
        else if (currentSection === "remote") sv = remoteScroll
        else if (currentSection === "apps") sv = appsScroll
        else if (currentSection === "stream") sv = streamScroll
        else if (currentSection === "devices") sv = devicesScroll
        else if (currentSection === "info") sv = deviceInfoPanel
        return sv ? sv.contentItem : null
    }

    function scrollActiveTab(deltaY) {
        var fl = activeScrollFlickable()
        if (!fl || fl.contentHeight === undefined) return
        var maxY = Math.max(0, fl.contentHeight - fl.height)
        fl.contentY = Math.max(0, Math.min(maxY, fl.contentY + deltaY))
    }

    function scrollActiveTabEdge(toBottom) {
        var fl = activeScrollFlickable()
        if (!fl || fl.contentHeight === undefined) return
        var maxY = Math.max(0, fl.contentHeight - fl.height)
        fl.contentY = toBottom ? maxY : 0
    }

    function combinedAppsNavItems() {
        var items = []
        var apps = filteredApps(appFilterInput ? appFilterInput.text : "")
        for (var i = 0; i < apps.length; i++)
            items.push({ kind: "app", identifier: apps[i].identifier, name: apps[i].name })
        for (var j = 0; j < accountsList.length; j++)
            items.push({ kind: "account", identifier: accountsList[j].identifier, name: accountsList[j].name })
        return items
    }

    function combinedDeviceNavItems() {
        var items = []
        for (var i = 0; i < savedHosts.length; i++)
            items.push({ kind: "host", address: savedHosts[i], identifier: "" })
        var devs = visibleDiscoveredDevices
        for (var j = 0; j < devs.length; j++)
            items.push({ kind: "device", address: devs[j].address, identifier: devs[j].identifier })
        return items
    }

    function stepPairingProtocol(delta) {
        var idx = pairingProtocols.indexOf(pairingProtocol)
        if (idx < 0) idx = 0
        pairingProtocol = pairingProtocols[(idx + delta + pairingProtocols.length) % pairingProtocols.length]
    }

    function activateStreamRow(rowIdx) {
        if (rowIdx === 0) streamUrlInput.forceActiveFocus()
        else if (rowIdx === 1) streamPosInput.forceActiveFocus()
        else if (rowIdx === 2) streamFileInput.forceActiveFocus()
        else if (rowIdx === 3) closeStream()
    }

    function handleNavigationKey(event) {
        var key = event.key
        var mods = event.modifiers
        var ctrl = (mods & Qt.ControlModifier) !== 0
        var shift = (mods & Qt.ShiftModifier) !== 0

        // Always support zoom regardless of focus
        if (ctrl && (key === Qt.Key_Plus || key === Qt.Key_Equal)) {
            setInterfaceScale(interfaceScalePercent + scaleStep)
            event.accepted = true
            return
        }
        if (ctrl && key === Qt.Key_Minus) {
            setInterfaceScale(interfaceScalePercent - scaleStep)
            event.accepted = true
            return
        }

        // If typing in a text field, only Esc exits typing back to navigation surface
        if (isTypingInField()) {
            if (key === Qt.Key_Escape) {
                refocusSurface()
                event.accepted = true
            }
            return
        }

        // Global window close
        if (key === Qt.Key_Escape || (!ctrl && !shift && key === Qt.Key_Q)) {
            closePalette()
            event.accepted = true
            return
        }

        // Global direct tab switching (Alt+1/2/3/4, 1-8, Tab/Backtab, Shift+H/L, Ctrl+h/l/Left/Right)
        var alt = (mods & Qt.AltModifier) !== 0
        if (alt && key === Qt.Key_1) { selectTopTab("controls"); event.accepted = true; return }
        if (alt && key === Qt.Key_2) { selectTopTab("config"); event.accepted = true; return }
        if (alt && key === Qt.Key_3) { selectTopTab("about"); event.accepted = true; return }
        if (alt && key === Qt.Key_4) { selectTopTab("readme"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_1) { selectSection("remote"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_2) { selectSection("stream"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_3) { selectSection("devices"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_4) { selectSection("apps"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_5) { selectSection("info"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_6) { selectTopTab("config"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_7) { selectTopTab("about"); event.accepted = true; return }
        if (!ctrl && !alt && key === Qt.Key_8) { selectTopTab("readme"); event.accepted = true; return }
        if (key === Qt.Key_Tab && !shift) { stepSection(1); event.accepted = true; return }
        if (key === Qt.Key_Backtab || (key === Qt.Key_Tab && shift)) { stepSection(-1); event.accepted = true; return }
        if ((shift && key === Qt.Key_L) || (ctrl && (key === Qt.Key_L || key === Qt.Key_Right))) { stepSection(1); event.accepted = true; return }
        if ((shift && key === Qt.Key_H) || (ctrl && (key === Qt.Key_H || key === Qt.Key_Left))) { stepSection(-1); event.accepted = true; return }

        // Global scroll helpers (Ctrl+d/u, PageDown/PageUp, Home/End, Shift+G)
        if ((ctrl && key === Qt.Key_D) || key === Qt.Key_PageDown) { scrollActiveTab(180); event.accepted = true; return }
        if ((ctrl && key === Qt.Key_U) || key === Qt.Key_PageUp) { scrollActiveTab(-180); event.accepted = true; return }
        if (key === Qt.Key_Home) { scrollActiveTabEdge(false); event.accepted = true; return }
        if (key === Qt.Key_End || (shift && key === Qt.Key_G)) { scrollActiveTabEdge(true); event.accepted = true; return }

        // Global live keyboard passthrough toggle (Shift+T)
        if (!ctrl && shift && key === Qt.Key_T) {
            if (liveTypeOpen) closeLiveType()
            else openLiveType(false)
            event.accepted = true
            return
        }

        // Global media & volume controls across all tabs when connected
        if (!ctrl && (key === Qt.Key_Plus || key === Qt.Key_Equal)) { sendRemoteAction("volume_up"); event.accepted = true; return }
        if (!ctrl && key === Qt.Key_Minus) { sendRemoteAction("volume_down"); event.accepted = true; return }
        if (!ctrl && key === Qt.Key_Space) { sendRemoteAction("play_pause"); event.accepted = true; return }
        if (!ctrl && key === Qt.Key_BracketLeft) { sendSkip(-1); event.accepted = true; return }
        if (!ctrl && key === Qt.Key_BracketRight) { sendSkip(1); event.accepted = true; return }

        var isUp = (key === Qt.Key_Up) || (!ctrl && !shift && key === Qt.Key_K)
        var isDown = (key === Qt.Key_Down) || (!ctrl && !shift && key === Qt.Key_J)
        var isLeft = (key === Qt.Key_Left) || (!ctrl && !shift && key === Qt.Key_H)
        var isRight = (key === Qt.Key_Right) || (!ctrl && !shift && key === Qt.Key_L)
        var isEnter = (key === Qt.Key_Return || key === Qt.Key_Enter)

        // ---- TOP TAB: README
        if (topTab === "readme") {
            if (isDown) { scrollActiveTab(90); event.accepted = true; return }
            if (isUp) { scrollActiveTab(-90); event.accepted = true; return }
            if (isLeft) { stepSection(-1); event.accepted = true; return }
            if (isRight) { stepSection(1); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_R) { loadReadmeInfo(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_G) { scrollActiveTabEdge(false); event.accepted = true; return }
            return
        }

        // ---- TOP TAB: ABOUT
        if (topTab === "about") {
            if (isDown) { scrollActiveTab(90); event.accepted = true; return }
            if (isUp) { scrollActiveTab(-90); event.accepted = true; return }
            if (isLeft) { stepSection(-1); event.accepted = true; return }
            if (isRight) { stepSection(1); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_R) { loadAboutInfo(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_G) { scrollActiveTabEdge(false); event.accepted = true; return }
            return
        }

        // ---- TOP TAB: CONFIG (Apple ID Assistant & Specs)
        if (topTab === "config") {
            if (isDown) { scrollActiveTab(90); event.accepted = true; return }
            if (isUp) { scrollActiveTab(-90); event.accepted = true; return }
            if (isRight) { configPanel.cycleGuideMode(1); event.accepted = true; return }
            if (isLeft) { configPanel.cycleGuideMode(-1); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_I) { configPanel.focusPrimaryInput(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_G) { scrollActiveTabEdge(false); event.accepted = true; return }
            return
        }

        // ---- TAB 0: REMOTE
        if (currentSection === "remote") {
            if (keyboardRemoteMode) {
                if (isUp) { sendRemoteAction("up"); event.accepted = true; return }
                if (isDown) { sendRemoteAction("down"); event.accepted = true; return }
                if (isLeft) { sendRemoteAction("left"); event.accepted = true; return }
                if (isRight) { sendRemoteAction("right"); event.accepted = true; return }
                if (isEnter || (!ctrl && !shift && key === Qt.Key_O)) { sendRemoteAction("select"); event.accepted = true; return }
                if (key === Qt.Key_Backspace || (!ctrl && !shift && key === Qt.Key_U)) { sendRemoteAction("menu"); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_T) { sendRemoteAction("home"); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_M) { sendRemoteAction("top_menu"); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_C) { sendRemoteAction("control_center"); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_P) { padMode = (padMode === "dpad" ? "touchpad" : "dpad"); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_I) { quickTextField.forceActiveFocus(); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_S) {
                    prefs.skipSeconds = prefs.skipSeconds === 10 ? 15 : (prefs.skipSeconds === 15 ? 30 : 10)
                    event.accepted = true
                    return
                }
            } else {
                if (isDown) { scrollActiveTab(80); event.accepted = true; return }
                if (isUp) { scrollActiveTab(-80); event.accepted = true; return }
                if (isLeft) { stepSection(-1); event.accepted = true; return }
                if (isRight) { stepSection(1); event.accepted = true; return }
                if (!ctrl && !shift && key === Qt.Key_I) { quickTextField.forceActiveFocus(); event.accepted = true; return }
            }
            return
        }

        // ---- TAB 1: APPS & INPUT
        if (currentSection === "apps") {
            var appItems = combinedAppsNavItems()
            if (isDown || isRight) {
                if (appItems.length > 0) {
                    appsNavIndex = (appsNavIndex + 1) % appItems.length
                    if (isDown) scrollActiveTab(48)
                } else if (isDown) {
                    scrollActiveTab(80)
                } else {
                    stepSection(1)
                }
                event.accepted = true
                return
            }
            if (isUp || isLeft) {
                if (appItems.length > 0) {
                    appsNavIndex = (appsNavIndex - 1 + appItems.length) % appItems.length
                    if (isUp) scrollActiveTab(-48)
                } else if (isUp) {
                    scrollActiveTab(-80)
                } else {
                    stepSection(-1)
                }
                event.accepted = true
                return
            }
            if (isEnter && appItems.length > 0) {
                var picked = appItems[Math.max(0, Math.min(appItems.length - 1, appsNavIndex))]
                if (picked.kind === "app") launchApp(picked.identifier)
                else switchAccount(picked.identifier)
                event.accepted = true
                return
            }
            if (!ctrl && key === Qt.Key_Slash) {
                if (appsList.length > 0) appFilterInput.forceActiveFocus()
                else customAppInput.forceActiveFocus()
                event.accepted = true
                return
            }
            if (!ctrl && !shift && key === Qt.Key_I) { studioKbInput.forceActiveFocus(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_R) { loadApps(); loadAccounts(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_G) { scrollActiveTabEdge(false); event.accepted = true; return }
            return
        }

        // ---- TAB 2: AIRPLAY STREAM
        if (currentSection === "stream") {
            if (isDown) { streamNavIndex = (streamNavIndex + 1) % 4; event.accepted = true; return }
            if (isUp) { streamNavIndex = (streamNavIndex + 3) % 4; event.accepted = true; return }
            if (isLeft) { stepSection(-1); event.accepted = true; return }
            if (isRight) { stepSection(1); event.accepted = true; return }
            if (isEnter || (!ctrl && !shift && key === Qt.Key_I)) {
                activateStreamRow(streamNavIndex)
                event.accepted = true
                return
            }
            if (!ctrl && !shift && key === Qt.Key_G) { scrollActiveTabEdge(false); event.accepted = true; return }
            return
        }

        // ---- TAB 3: DEVICES & PAIR
        if (currentSection === "devices") {
            var devItems = combinedDeviceNavItems()
            if (isDown) {
                if (devItems.length > 0 && devicesNavIndex < devItems.length - 1) {
                    devicesNavIndex += 1
                    scrollActiveTab(36)
                } else {
                    scrollActiveTab(90)
                }
                event.accepted = true
                return
            }
            if (isUp) {
                if (devItems.length > 0 && devicesNavIndex > 0) {
                    devicesNavIndex -= 1
                    scrollActiveTab(-36)
                } else {
                    scrollActiveTab(-90)
                }
                event.accepted = true
                return
            }
            if (isRight) { stepPairingProtocol(1); event.accepted = true; return }
            if (isLeft) { stepPairingProtocol(-1); event.accepted = true; return }
            if (isEnter && devItems.length > 0) {
                var target = devItems[Math.max(0, Math.min(devItems.length - 1, devicesNavIndex))]
                connectToAddress(target.address, target.identifier)
                event.accepted = true
                return
            }
            if (!ctrl && !shift && key === Qt.Key_S) { scanDevices(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_I) { manualHostInput.forceActiveFocus(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_P) {
                if (pairingActive && pairingDeviceProvidesPin) pairPinInput.forceActiveFocus()
                else startPairing(deviceAddress || prefs.lastAddress, pairingProtocol)
                event.accepted = true
                return
            }
            if (!ctrl && !shift && key === Qt.Key_G) {
                devicesNavIndex = 0
                scrollActiveTabEdge(false)
                event.accepted = true
                return
            }
            return
        }

        // ---- TAB 4: DEVICE INFO
        if (currentSection === "info") {
            if (isDown) { scrollActiveTab(90); event.accepted = true; return }
            if (isUp) { scrollActiveTab(-90); event.accepted = true; return }
            if (isLeft) { stepSection(-1); event.accepted = true; return }
            if (isRight) { stepSection(1); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_R) { refreshDevice(); event.accepted = true; return }
            if (!ctrl && !shift && key === Qt.Key_G) { scrollActiveTabEdge(false); event.accepted = true; return }
            return
        }
    }

    function closePalette() {
        rememberExpandedSize()
        visible = false
        stopWorker()
    }

    function toggleCollapse() {
        if (collapsed) expandedWidth = Math.max(620, width)
        else rememberExpandedSize()
        collapsed = !collapsed
    }

    onClosed: closePalette()
    onCollapsedChanged: resizePalette.restart()
    onVisibleChanged: {
        if (visible) {
            floatWindow.restart()
            if (!isTypingInField()) Qt.callLater(refocusSurface)
        }
    }

    Timer {
        id: castThumbTimer
        interval: 3000
        repeat: true
        running: window.visible && window.castActive && window.castSnapshotUrl.length > 0 && window.topTab === "controls"
        onTriggered: window.castThumbTick += 1
    }

    Timer {
        id: resizePalette
        interval: 50
        onTriggered: {
            if (!window.visible) return
            var h = window.collapsed ? window.collapsedHeight : window.expandedHeight
            if (Quickshell.env("QT_QPA_PLATFORM").indexOf("offscreen") !== -1) return
            Hyprland.dispatch('(function() local w=hl.get_window("title:^OmaTVMote$"); if w then return hl.dsp.window.resize({x='
                + window.expandedWidth + ', y=' + h
                + ', relative=false, window=w}) end; return hl.dsp.no_op() end)()')
        }
    }

    Timer {
        id: floatWindow
        interval: 100
        onTriggered: {
            if (!window.visible || Quickshell.env("QT_QPA_PLATFORM").indexOf("offscreen") !== -1) return
            Hyprland.dispatch('(function() local w=hl.get_window("title:^OmaTVMote$"); if not w then return hl.dsp.no_op() end; '
                + 'local m=w.monitor; if not m then return hl.dsp.no_op() end; '
                + 'local width,height=m.width/m.scale,m.height/m.scale; '
                + 'if (m.transform or 0)%2==1 then width,height=height,width end; '
                + 'local r=m.reserved or {}; width=width-(r.left or 0)-(r.right or 0); '
                + 'height=height-(r.top or 0)-(r.bottom or 0); '
                + 'hl.dispatch(hl.dsp.window.float({action="on",window=w})); '
                + 'hl.dispatch(hl.dsp.window.resize({window=w,relative=false,x=math.max(620,math.min('
                + window.expandedWidth + ',math.floor(width*0.92))),y=math.max(480,math.min('
                + window.expandedHeight + ',math.floor(height*0.92)))})); '
                + 'return hl.dsp.window.center({window=w}) end)()')
        }
    }

    function buildUxStateJson() {
        var dev = activeDevice
        return JSON.stringify({
            capturedAt: new Date().toISOString(),
            plugin: "moo.omatvmote",
            pyatvVersion: pyatvVersion,
            ui: {
                opened: visible,
                collapsed: collapsed,
                topTab: topTab,
                section: currentSection,
                scalePercent: Math.round(interfaceScale * 100),
                keyboardRemoteMode: keyboardRemoteMode,
                liveTypeOpen: liveTypeOpen,
                statusMessage: statusMessage,
                errorMessage: errorMessage,
                lastActionFeedback: lastActionFeedback
            },
            connection: {
                workerReady: workerReady,
                connected: connected,
                connecting: connecting,
                scanning: scanning,
                refreshing: refreshing,
                companionPaired: companionPaired,
                airPlayPaired: airPlayPaired,
                activeDevice: dev ? {
                    name: dev.name || "",
                    address: dev.address || "",
                    identifier: dev.identifier || "",
                    model: dev.model || "",
                    model_str: dev.model_str || "",
                    raw_model: dev.raw_model || "",
                    os: dev.os || "",
                    version: dev.version || "",
                    generation: deviceGeneration,
                    specsSummary: deviceSpecsSummary,
                    services: dev.services || []
                } : null
            },
            remote: {
                remoteProfile: remoteProfile,
                padMode: padMode,
                inputActionMode: inputActionMode,
                deviceState: deviceState,
                nowPlaying: playingData || ({}),
                volumePercent: Math.round(volumePercent),
                volumeAvailable: volumeAvailable,
                powerState: powerState,
                keyboard: {
                    focus: keyboardFocus,
                    transport: keyboardTransport,
                    text: keyboardText
                }
            },
            airplayCast: {
                active: castActive,
                starting: castStarting,
                label: castLabel,
                sourceType: castSourceType,
                sourceName: castSourceName,
                appClass: castAppClass,
                monitor: castMonitor,
                workspace: castWorkspace,
                resolution: castResolution,
                fps: castFps,
                audio: castIncludeAudio,
                lanIp: castLanIp,
                port: castPort,
                streamUrl: castStreamUrl,
                previewUrl: castPreviewUrl,
                snapshotUrl: castSnapshotUrl,
                inlinePreviewOpen: castInlinePreviewOpen,
                inlinePreviewMuted: castInlinePreviewMuted,
                inlinePreviewState: inlineCastPreview ? inlineCastPreview.playerStateLabel : "Stopped",
                inlinePreviewError: inlineCastPreview ? inlineCastPreview.playerErrorText : "",
                httpHits: castHttpHits,
                sourcesCount: (castSources || []).length,
                firewall: {
                    ufwActive: fwUfwActive,
                    portOpen: fwPortOpen,
                    authorized: fwAuthorized,
                    busy: fwBusy,
                    subnet: fwSubnet,
                    pkexecAvailable: fwPkexecAvailable
                }
            },
            pairing: {
                active: pairingActive,
                protocol: pairingProtocol,
                targetAddress: pairingTargetAddress,
                deviceName: pairingDeviceName,
                deviceProvidesPin: pairingDeviceProvidesPin
            },
            discovery: {
                discoveredCount: (discoveredDevices || []).length,
                onlineAppleTvs: (onlineAppleTvs || []).map(function(d) {
                    return { name: d.name, address: d.address, short_gen: d.short_gen, raw_model: d.raw_model }
                }),
                onlineHomePods: (onlineHomePods || []).map(function(d) {
                    return { name: d.name, address: d.address, raw_model: d.raw_model }
                })
            }
        }, null, 2)
    }

    function isTypingInField() {
        var focused = titlebar ? titlebar.Window.activeFocusItem : null
        return (focused instanceof TextInput) || (focused instanceof TextEdit)
    }

    // ---- Main Scaled Container (Root FocusScope for universal Arrow + Vi navigation)
    FocusScope {
        id: navRoot
        anchors.fill: parent
        focus: true
        Keys.onPressed: function(event) { window.handleNavigationKey(event) }

        // Dedicated non-input focus sink inside FocusScope: calling keySink.forceActiveFocus()
        // explicitly clears focus from any sibling TextField (quickTextField, liveTypeInput, etc.)
        // instead of FocusScope handing focus right back to the last focused TextField.
        Item {
            id: keySink
            focus: true
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            onPressed: function(mouse) {
                window.refocusSurface()
                mouse.accepted = false
            }
        }

    Item {
        id: scaledRoot
        width: window.width / window.fittedInterfaceScale
        height: window.height / window.fittedInterfaceScale
        scale: window.fittedInterfaceScale
        transformOrigin: Item.TopLeft

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            WindowTitleBar {
                id: titlebar
                Layout.fillWidth: true
                titleText: window.t("app.title")
                badgeText: window.connected
                    ? (window.deviceName + " · " + window.deviceAddress + (window.deviceGeneration ? (" · " + window.deviceGeneration) : ""))
                    : (window.connecting ? window.t("status.connecting") : window.t("status.disconnected"))
                badgeColor: window.connected ? window.themeAccent : (window.connecting ? window.themeWarning : window.themeMuted)
                collapsed: window.collapsed
                surfaceColor: window.surfaceBase
                textColor: window.themeForeground
                mutedColor: window.themeMuted
                hoverColor: window.surfaceHover
                accentColor: window.themeAccent
                copyStateProvider: function() { return window.buildUxStateJson() }
                onStateCopied: window.refocusSurface()
                onMoveRequested: window.startSystemMove()
                onMinimizeRequested: window.toggleCollapse()
                onCloseRequested: window.closePalette()
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: window.surfaceBorder
            }

            // ---- Expanded Body
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !window.collapsed
                spacing: 0

                // 0) Primary Top-Level TabBar (WebcamTuner pattern: Controls | Config | About | Readme)
                TabBar {
                    id: mainTabs
                    objectName: "navigationTabs"
                    Layout.fillWidth: true
                    focusPolicy: Qt.NoFocus
                    currentIndex: window.topTab === "readme" ? 3 : (window.topTab === "about" ? 2 : (window.topTab === "config" ? 1 : 0))
                    background: Rectangle { color: window.themeBackground }

                    NavigationTab {
                        iconText: "󰻅"
                        text: window.t("tab.controls")
                        surfaceColor: window.themeBackground
                        hoverColor: window.surfaceBase
                        activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent
                        textColor: window.themeForeground
                        mutedColor: window.themeMuted
                        onClicked: window.selectTopTab("controls")
                    }

                    NavigationTab {
                        iconText: "󰒓"
                        text: window.t("tab.config")
                        surfaceColor: window.themeBackground
                        hoverColor: window.surfaceBase
                        activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent
                        textColor: window.themeForeground
                        mutedColor: window.themeMuted
                        onClicked: window.selectTopTab("config")
                    }

                    NavigationTab {
                        iconText: "󰋼"
                        text: window.t("tab.about")
                        surfaceColor: window.themeBackground
                        hoverColor: window.surfaceBase
                        activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent
                        textColor: window.themeForeground
                        mutedColor: window.themeMuted
                        onClicked: window.selectTopTab("about")
                    }

                    NavigationTab {
                        iconText: "󰈙"
                        text: window.t("tab.readme")
                        surfaceColor: window.themeBackground
                        hoverColor: window.surfaceBase
                        activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent
                        textColor: window.themeForeground
                        mutedColor: window.themeMuted
                        onClicked: window.selectTopTab("readme")
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: window.surfaceBorder }

                // 1) Selected Apple TV Specs + IP + Quick Action Strip
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: deviceBarCol.implicitHeight + 14
                    color: Qt.lighter(window.themeBackground, 1.08)

                    ColumnLayout {
                        id: deviceBarCol
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 7
                        anchors.bottomMargin: 7
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            // Connection status dot
                            Rectangle {
                                width: 9
                                height: 9
                                radius: 4.5
                                color: window.connected ? window.themeAccent : (window.connecting ? window.themeWarning : window.themeUrgent)
                            }

                            // Quick Apple TV selector dropdown
                            ComboBox {
                                id: deviceSelectorCombo
                                objectName: "deviceSelectorCombo"
                                focusPolicy: Qt.NoFocus
                                Layout.fillWidth: true
                                Layout.minimumWidth: 190
                                implicitHeight: 28
                                model: window.dropdownDevices
                                textRole: "label"
                                currentIndex: window.activeDropdownIndex
                                displayText: {
                                    if (window.connecting) return window.t("status.connecting")
                                    if (window.connected && window.deviceName) {
                                        var catIcon = window.deviceCategoryIcon(window.activeDevice ? window.activeDevice.category : "apple_tv")
                                        var counts = []
                                        if (window.onlineAppleTvs.length > 0)
                                            counts.push(window.onlineAppleTvs.length + " TV" + (window.onlineAppleTvs.length === 1 ? "" : "s"))
                                        if (window.onlineHomePods.length > 0)
                                            counts.push(window.onlineHomePods.length + " HomePod" + (window.onlineHomePods.length === 1 ? "" : "s"))
                                        return catIcon + "  " + window.deviceName + " · " + window.deviceAddress
                                            + (counts.length > 0 ? ("  (" + counts.join(", ") + ")") : "")
                                    }
                                    if (window.dropdownDevices.length > 0 && currentIndex >= 0 && currentIndex < window.dropdownDevices.length)
                                        return window.dropdownDevices[currentIndex].label
                                    return window.scanning ? window.t("status.scanning") : window.t("status.disconnected")
                                }

                                onActivated: function(idx) {
                                    if (idx < 0 || idx >= window.dropdownDevices.length) return
                                    var picked = window.dropdownDevices[idx]
                                    if (picked && picked.address)
                                        window.connectToAddress(picked.address, picked.identifier)
                                    window.refocusSurface()
                                }
                                Connections {
                                    target: deviceSelectorCombo.popup
                                    function onOpened() { if (!window.scanning) window.scanDevices() }
                                    function onClosed() { Qt.callLater(window.refocusSurface) }
                                }

                                contentItem: PlainText {
                                    leftPadding: 8
                                    rightPadding: 24
                                    verticalAlignment: Text.AlignVCenter
                                    text: deviceSelectorCombo.displayText
                                    color: window.themeForeground
                                    font.pixelSize: 12
                                    font.bold: window.connected
                                }

                                indicator: PlainText {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "▾"
                                    color: window.themeAccent
                                    font.pixelSize: 12
                                }

                                background: Rectangle {
                                    radius: 6
                                    color: deviceSelectorCombo.hovered ? window.surfaceHover : window.surfaceBase
                                    border.width: 1
                                    border.color: deviceSelectorCombo.popup.visible ? window.themeAccent : window.surfaceBorder
                                }

                                delegate: ItemDelegate {
                                    required property var modelData
                                    required property int index
                                    width: ListView.view ? ListView.view.width : 340
                                    implicitHeight: 34
                                    highlighted: deviceSelectorCombo.highlightedIndex === index

                                    contentItem: RowLayout {
                                        spacing: 8
                                        PlainText {
                                            text: window.deviceCategoryIcon(modelData.category)
                                            color: window.deviceCategoryColor(modelData.category)
                                            font.pixelSize: 14
                                        }
                                        Rectangle {
                                            radius: 4
                                            property color badgeCol: window.deviceCategoryColor(modelData.category)
                                            color: Qt.alpha(badgeCol, 0.18)
                                            border.color: Qt.alpha(badgeCol, 0.45)
                                            implicitWidth: ddTypeLbl.implicitWidth + 10
                                            implicitHeight: ddTypeLbl.implicitHeight + 4
                                            PlainText {
                                                id: ddTypeLbl
                                                anchors.centerIn: parent
                                                text: String(modelData.type_label || window.deviceCategoryLabel(modelData.category))
                                                color: parent.badgeCol
                                                font.pixelSize: 9
                                                font.bold: true
                                            }
                                        }
                                        PlainText {
                                            Layout.fillWidth: true
                                            text: String(modelData.label || "")
                                            color: (window.connected && window.deviceAddress === modelData.address) ? window.themeAccent : window.themeForeground
                                            font.pixelSize: 11
                                            font.bold: window.connected && window.deviceAddress === modelData.address
                                        }
                                    }

                                    background: Rectangle {
                                        color: highlighted ? window.surfaceHover : (index % 2 === 0 ? window.surfaceBase : window.surfaceRaised)
                                    }
                                }

                                popup: Popup {
                                    y: deviceSelectorCombo.height + 2
                                    width: Math.max(deviceSelectorCombo.width, 390)
                                    implicitHeight: Math.min(280, contentItem.implicitHeight + 4)
                                    padding: 2
                                    background: Rectangle {
                                        radius: 8
                                        color: window.surfaceBase
                                        border.width: 1
                                        border.color: window.themeAccent
                                    }
                                    contentItem: ListView {
                                        clip: true
                                        implicitHeight: contentHeight
                                        model: deviceSelectorCombo.popup.visible ? deviceSelectorCombo.delegateModel : null
                                        currentIndex: deviceSelectorCombo.highlightedIndex
                                    }
                                }
                            }

                            RemoteButton {
                                iconText: "󰍉"
                                implicitWidth: 28
                                implicitHeight: 26
                                iconSize: 12
                                fillColor: window.surfaceBase
                                hoverColor: window.surfaceHover
                                accentColor: window.themeAccent
                                textColor: window.themeForeground
                                borderColor: window.surfaceBorder
                                onTriggered: { window.scanDevices(); window.refocusSurface() }
                            }

                            RemoteButton {
                                iconText: "󰌌"
                                labelText: window.liveTypeOpen ? "Live Type ON" : "Type to TV"
                                active: window.liveTypeOpen || window.keyboardFocus === "Focused"
                                implicitHeight: 26
                                iconSize: 12
                                labelSize: 10
                                fillColor: window.surfaceBase
                                hoverColor: window.surfaceHover
                                accentColor: window.themeAccent
                                textColor: window.themeForeground
                                borderColor: window.surfaceBorder
                                onTriggered: {
                                    if (window.liveTypeOpen) window.closeLiveType()
                                    else window.openLiveType(false)
                                }
                            }

                            RemoteButton {
                                iconText: "󰌌"
                                labelText: window.keyboardRemoteMode ? window.t("action.keyboardOn") : window.t("action.keyboardOff")
                                active: window.keyboardRemoteMode
                                implicitHeight: 26
                                iconSize: 12
                                labelSize: 10
                                fillColor: window.surfaceBase
                                hoverColor: window.surfaceHover
                                accentColor: window.themeAccent
                                textColor: window.themeForeground
                                borderColor: window.surfaceBorder
                                onTriggered: { window.keyboardRemoteMode = !window.keyboardRemoteMode; window.refocusSurface() }
                            }

                            RemoteButton {
                                iconText: "󰐥"
                                labelText: window.powerState === "On" ? window.t("action.powerOff") : window.t("action.powerOn")
                                featureSupported: window.isFeatureSupported("TurnOn") || window.isFeatureSupported("TurnOff")
                                implicitHeight: 26
                                iconSize: 12
                                labelSize: 10
                                fillColor: window.surfaceBase
                                hoverColor: window.surfaceHover
                                accentColor: window.themeWarning
                                textColor: window.themeForeground
                                borderColor: window.surfaceBorder
                                onTriggered: window.sendPower(window.powerState === "On" ? "turn_off" : "turn_on")
                            }

                            RemoteButton {
                                iconText: "󰑐"
                                labelText: (window.refreshing || window.scanning) ? "Refreshing…" : window.t("action.refresh")
                                implicitHeight: 26
                                iconSize: 12
                                labelSize: 10
                                fillColor: window.surfaceBase
                                hoverColor: window.surfaceHover
                                accentColor: window.themeAccent
                                textColor: window.themeForeground
                                borderColor: window.surfaceBorder
                                onTriggered: window.refreshDevice()
                            }

                            RemoteButton {
                                labelText: window.connected ? window.t("action.disconnect") : window.t("action.connect")
                                emphasized: !window.connected
                                implicitHeight: 26
                                labelSize: 10
                                fillColor: window.surfaceBase
                                hoverColor: window.surfaceHover
                                accentColor: window.themeAccent
                                textColor: window.themeForeground
                                borderColor: window.surfaceBorder
                                onTriggered: {
                                    if (window.connected) window.disconnectDevice()
                                    else {
                                        var target = prefs.lastAddress
                                            || (window.dropdownDevices.length > 0 ? window.dropdownDevices[0].address : "")
                                        if (target) window.connectToAddress(target)
                                        else window.scanDevices()
                                    }
                                }
                            }

                            // Scale - / + controls
                            PlainText {
                                text: Commons.I18n.formatNumber(window.interfaceScalePercent) + "%"
                                color: window.themeMuted
                                font.pixelSize: 10
                            }
                            RemoteButton {
                                iconText: "󰍴"
                                implicitWidth: 24; implicitHeight: 24; iconSize: 11
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: { window.setInterfaceScale(window.interfaceScalePercent - window.scaleStep); window.refocusSurface() }
                            }
                            RemoteButton {
                                iconText: "󰐕"
                                implicitWidth: 24; implicitHeight: 24; iconSize: 11
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: { window.setInterfaceScale(window.interfaceScalePercent + window.scaleStep); window.refocusSurface() }
                            }
                        }

                        // Selected Apple TV Generation & Hardware Specs Subtitle + Click-to-Copy
                        RowLayout {
                            Layout.fillWidth: true
                            visible: window.connected && window.deviceSpecsSummary.length > 0
                            spacing: 6

                            CopyButton {
                                objectName: "copyDeviceSpecsButton"
                                textToCopy: (window.deviceName ? (window.deviceName + " · " + window.deviceAddress + " · ") : "") + window.deviceSpecsSummary
                                feedbackKey: window.deviceAddress
                                tooltipText: "Copy device summary"
                                iconSize: 13
                                fillColor: "transparent"
                                hoverColor: window.surfaceHover
                                accentColor: window.themeAccent
                                textColor: Qt.alpha(window.themeForeground, 0.72)
                                borderColor: "transparent"
                                onCopiedDone: window.refocusSurface()
                            }

                            PlainText {
                                Layout.fillWidth: true
                                text: window.deviceSpecsSummary + (window.lastActionFeedback ? ("  ·  " + window.lastActionFeedback) : "")
                                color: Qt.alpha(window.themeForeground, 0.72)
                                font.pixelSize: 11
                            }
                        }
                    }
                }

                // Live Keystroke Passthrough Bar (iPhone-style TV keyboard capture)
                Rectangle {
                    id: liveTypeBar
                    objectName: "liveTypeBar"
                    Layout.fillWidth: true
                    visible: window.liveTypeOpen
                    implicitHeight: liveTypeCol.implicitHeight + 16
                    color: Qt.alpha(window.themeAccent, 0.12)

                    ColumnLayout {
                        id: liveTypeCol
                        anchors.fill: parent
                        anchors.margins: 8
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            PlainText {
                                text: "󰌌"
                                color: window.themeAccent
                                font.pixelSize: 14
                            }
                            PlainText {
                                text: "Live Keyboard Passthrough"
                                color: window.themeForeground
                                font.pixelSize: 12; font.bold: true
                            }
                            Rectangle {
                                radius: 4
                                property color tCol: window.keyboardTransport === "companion"
                                    ? window.themeAccent
                                    : (window.keyboardTransport === "dacp_experimental" ? window.themeWarning : window.themeUrgent)
                                color: Qt.alpha(tCol, 0.18)
                                border.color: Qt.alpha(tCol, 0.45)
                                implicitWidth: ktBadge.implicitWidth + 10
                                implicitHeight: ktBadge.implicitHeight + 4
                                PlainText {
                                    id: ktBadge
                                    anchors.centerIn: parent
                                    text: window.keyboardTransport === "companion"
                                        ? ("Companion RTI · " + (window.keyboardFocus === "Focused" ? "TV Field Active" : "Ready"))
                                        : (window.keyboardTransport === "dacp_experimental"
                                            ? "Gen 3 DACP · Experimental"
                                            : "Pair Companion on tvOS")
                                    color: parent.tCol
                                    font.pixelSize: 9; font.bold: true
                                }
                            }
                            Item { Layout.fillWidth: true }

                            RemoteButton {
                                labelText: window.liveTypeStreamOnKeystroke ? "Live Sync: ON" : "Live Sync: OFF"
                                active: window.liveTypeStreamOnKeystroke
                                implicitHeight: 24; labelSize: 10
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: { window.liveTypeStreamOnKeystroke = !window.liveTypeStreamOnKeystroke; liveTypeInput.forceActiveFocus() }
                            }

                            RemoteButton {
                                labelText: window.liveTypeMaskInput ? "Hidden ●●●" : "Visible"
                                active: window.liveTypeMaskInput
                                implicitHeight: 24; labelSize: 10
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: { window.liveTypeMaskInput = !window.liveTypeMaskInput; liveTypeInput.forceActiveFocus() }
                            }

                            RemoteButton {
                                visible: window.keyboardTransport === "unavailable" && window.connected
                                iconText: "󰌷"; labelText: "Pair Companion"
                                implicitHeight: 24; iconSize: 11; labelSize: 10
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: { window.selectTopTab("config"); window.startPairing(window.deviceAddress, "Companion") }
                            }

                            RemoteButton {
                                iconText: "󰅖"
                                implicitWidth: 24; implicitHeight: 24; iconSize: 11
                                fillColor: "transparent"; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: "transparent"
                                onTriggered: window.closeLiveType()
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            TextField {
                                id: liveTypeInput
                                objectName: "liveTypeInput"
                                Layout.fillWidth: true
                                echoMode: window.liveTypeMaskInput ? TextInput.Password : TextInput.Normal
                                placeholderText: window.keyboardTransport === "companion"
                                    ? "Type or paste (Ctrl+V) here — keystrokes stream live to Apple TV · Enter = Submit · Esc = Exit"
                                    : (window.keyboardTransport === "dacp_experimental"
                                        ? "Type or paste here to send via Gen 3 DACP cmte (open a text box on TV first) · Enter = Submit · Esc = Exit"
                                        : "Connect & pair Companion protocol on Apple TV HD/4K to stream keystrokes live")
                                color: window.themeForeground
                                placeholderTextColor: Qt.alpha(window.themeForeground, 0.52)
                                font.pixelSize: 12
                                background: Rectangle {
                                    radius: 6
                                    color: window.surfaceRaised
                                    border.width: liveTypeInput.activeFocus ? 2 : 1
                                    border.color: liveTypeInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                }
                                onTextEdited: {
                                    if (window.liveTypeStreamOnKeystroke && window.connected && window.keyboardTransport !== "unavailable")
                                        liveTypeDebounce.restart()
                                }
                                Keys.onEscapePressed: function(event) {
                                    window.closeLiveType()
                                    event.accepted = true
                                }
                                onAccepted: {
                                    liveTypeDebounce.stop()
                                    window.sendKeyboardOp("submit", text)
                                }
                            }

                            RemoteButton {
                                labelText: "Send"
                                implicitHeight: 32; labelSize: 11
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: {
                                    liveTypeDebounce.stop()
                                    window.sendKeyboardOp("set", liveTypeInput.text)
                                    liveTypeInput.forceActiveFocus()
                                }
                            }

                            RemoteButton {
                                labelText: "Submit ↵"
                                emphasized: true
                                implicitHeight: 32; labelSize: 11
                                fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                onTriggered: {
                                    liveTypeDebounce.stop()
                                    window.sendKeyboardOp("submit", liveTypeInput.text)
                                    liveTypeInput.forceActiveFocus()
                                }
                            }

                            RemoteButton {
                                labelText: "Clear"
                                implicitHeight: 32; labelSize: 11
                                fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                onTriggered: {
                                    liveTypeDebounce.stop()
                                    liveTypeInput.text = ""
                                    window.sendKeyboardOp("clear", "")
                                    liveTypeInput.forceActiveFocus()
                                }
                            }
                        }
                    }
                }

                // Error Banner (only when errorMessage non-empty)
                Rectangle {
                    objectName: "errorBanner"
                    Layout.fillWidth: true
                    visible: window.errorMessage.length > 0
                    implicitHeight: errorRow.implicitHeight + 12
                    color: Qt.alpha(window.themeUrgent, 0.16)
                    clip: true

                    RowLayout {
                        id: errorRow
                        anchors.fill: parent
                        anchors.margins: 6
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        CopyButton {
                            objectName: "copyErrorButton"
                            Layout.alignment: Qt.AlignTop
                            textToCopy: window.errorMessage
                            tooltipText: "Copy error message to clipboard"
                            iconSize: 13
                            fillColor: "transparent"
                            hoverColor: Qt.alpha(window.themeUrgent, 0.25)
                            accentColor: window.themeUrgent
                            textColor: window.themeUrgent
                            onCopiedDone: window.refocusSurface()
                        }
                        PlainText {
                            Layout.fillWidth: true
                            text: window.errorMessage
                            color: window.themeUrgent
                            font.pixelSize: 12
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 6
                            elide: Text.ElideRight
                        }
                        RemoteButton {
                            Layout.alignment: Qt.AlignTop
                            iconText: "󰅖"
                            implicitWidth: 24
                            implicitHeight: 24
                            iconSize: 12
                            fillColor: "transparent"
                            hoverColor: Qt.alpha(window.themeUrgent, 0.25)
                            accentColor: window.themeUrgent
                            textColor: window.themeUrgent
                            borderColor: "transparent"
                            onTriggered: {
                                window.errorMessage = ""
                                window.refocusSurface()
                            }
                        }
                    }
                }

                // 2) Now Playing Strip (compact live card + seek bar — visible on Controls tab)
                Rectangle {
                    Layout.fillWidth: true
                    visible: window.topTab === "controls"
                    implicitHeight: 64
                    color: window.surfaceBase

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 12

                        // Artwork / Live AirPlay Cast thumbnail
                        Rectangle {
                            Layout.preferredWidth: 50
                            Layout.preferredHeight: 50
                            radius: 6
                            color: window.surfaceRaised
                            border.color: window.castActive ? Qt.alpha("#22c55e", 0.65) : window.surfaceBorder
                            border.width: 1
                            clip: true

                            Image {
                                anchors.fill: parent
                                visible: window.artworkPath.length > 0
                                source: window.artworkPath.length > 0 ? ("file://" + window.artworkPath) : ""
                                fillMode: Image.PreserveAspectCrop
                                cache: false
                            }

                            Image {
                                id: castThumbImg
                                anchors.fill: parent
                                visible: window.artworkPath.length === 0 && window.castActive && window.castSnapshotUrl.length > 0
                                source: visible ? (window.castSnapshotUrl + "?t=" + window.castThumbTick) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                retainWhileLoading: true
                                cache: false
                            }

                            PlainText {
                                anchors.centerIn: parent
                                visible: window.artworkPath.length === 0 && (!castThumbImg.visible || castThumbImg.status !== Image.Ready)
                                text: window.castActive ? "󰄘" : (window.deviceState === "Playing" ? "󰻏" : "󰔂")
                                font.pixelSize: 22
                                color: window.castActive ? "#22c55e" : (window.deviceState === "Playing" ? window.themeAccent : window.themeMuted)
                            }
                        }

                        // Metadata & Seek
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                PlainText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: {
                                        var p = window.playingData || {}
                                        if (p.title && p.title.length > 0) return p.title
                                        if (p.series_name && p.series_name.length > 0) return p.series_name
                                        if (window.castActive) {
                                            var cname = window.castSourceName || window.castLabel || "AirPlay Stream"
                                            return cname
                                        }
                                        return window.t("nowPlaying.nothing")
                                    }
                                    color: window.themeForeground
                                    font.pixelSize: 13
                                    font.bold: true
                                }

                                Rectangle {
                                    radius: 4
                                    color: window.castActive
                                        ? Qt.alpha("#22c55e", 0.22)
                                        : Qt.alpha(window.deviceState === "Playing" ? window.themeAccent : window.themeMuted, 0.2)
                                    border.width: window.castActive ? 1 : 0
                                    border.color: window.castActive ? Qt.alpha("#22c55e", 0.55) : "transparent"
                                    implicitWidth: stLbl.implicitWidth + 10
                                    implicitHeight: stLbl.implicitHeight + 4
                                    PlainText {
                                        id: stLbl
                                        anchors.centerIn: parent
                                        text: window.castActive
                                            ? "Casting · AirPlay"
                                            : (window.deviceState + (window.playingData && window.playingData.app_name ? (" · " + window.playingData.app_name) : ""))
                                        color: window.castActive
                                            ? "#22c55e"
                                            : (window.deviceState === "Playing" ? window.themeAccent : window.themeMuted)
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                }
                            }

                            PlainText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: {
                                    var p = window.playingData || {}
                                    var parts = []
                                    if (p.artist) parts.push(p.artist)
                                    if (p.album) parts.push(p.album)
                                    if (p.series_name && p.title && p.series_name !== p.title) parts.push(p.series_name)
                                    if (p.season_number && p.episode_number) parts.push("S" + p.season_number + "E" + p.episode_number)
                                    if (parts.length > 0) return parts.join(" · ")
                                    if (window.castActive) {
                                        var cparts = []
                                        if (window.castSourceType) cparts.push(window.castSourceType)
                                        if (window.castAppClass) cparts.push("[" + window.castAppClass + "]")
                                        if (window.castResolution) cparts.push(window.castResolution)
                                        cparts.push(window.castFps + " fps")
                                        cparts.push(window.castIncludeAudio ? "Audio ON" : "Audio OFF")
                                        if (window.castMonitor) cparts.push(window.castMonitor)
                                        if (window.castWorkspace) cparts.push("WS " + window.castWorkspace)
                                        cparts.push("H.264+AAC HLS")
                                        if (window.castLanIp) cparts.push(window.castLanIp + ":" + window.castPort)
                                        return cparts.join(" · ")
                                    }
                                    if (p.media_type && p.media_type !== "Unknown") parts.push(p.media_type)
                                    return parts.length > 0 ? parts.join(" · ") : (window.connected ? (window.deviceModel || window.deviceAddress) : window.t("status.idle"))
                                }
                                color: window.castActive ? Qt.alpha(window.themeForeground, 0.82) : window.themeMuted
                                font.pixelSize: 11
                            }

                            // Interactive Seek Bar
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: (window.playingData && window.playingData.total_time > 0)

                                PlainText {
                                    text: window.formatTime(window.playingData ? window.playingData.position : 0)
                                    color: window.themeMuted
                                    font.pixelSize: 10
                                }

                                Slider {
                                    id: seekSlider
                                    focusPolicy: Qt.NoFocus
                                    Layout.fillWidth: true
                                    implicitHeight: 16
                                    from: 0
                                    to: Math.max(1, window.playingData ? (window.playingData.total_time || 1) : 1)
                                    value: pressed ? value : (window.playingData ? (window.playingData.position || 0) : 0)
                                    onMoved: window.seekTo(value)
                                }

                                PlainText {
                                    text: window.formatTime(window.playingData ? window.playingData.total_time : 0)
                                    color: window.themeMuted
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: window.surfaceBorder; visible: window.topTab === "controls" }

                // 3) Controls Sub-Tab Bar (WebcamTuner secondary TabBar pattern)
                TabBar {
                    id: controlsSubTabs
                    objectName: "controlsSubTabs"
                    Layout.fillWidth: true
                    visible: window.topTab === "controls"
                    focusPolicy: Qt.NoFocus
                    currentIndex: {
                        if (window.currentSection === "stream") return 1
                        if (window.currentSection === "devices") return 2
                        if (window.currentSection === "apps") return 3
                        if (window.currentSection === "info") return 4
                        return 0
                    }
                    background: Rectangle { color: Qt.lighter(window.themeBackground, 1.04) }

                    NavigationTab {
                        iconText: "󰻅"; text: window.t("tab.remote"); fontSize: 11
                        surfaceColor: Qt.lighter(window.themeBackground, 1.04)
                        hoverColor: window.surfaceBase; activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent; textColor: window.themeForeground; mutedColor: window.themeMuted
                        onClicked: window.selectSection("remote")
                    }
                    NavigationTab {
                        iconText: "󰄘"; text: window.t("tab.stream"); fontSize: 11
                        surfaceColor: Qt.lighter(window.themeBackground, 1.04)
                        hoverColor: window.surfaceBase; activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent; textColor: window.themeForeground; mutedColor: window.themeMuted
                        onClicked: window.selectSection("stream")
                    }
                    NavigationTab {
                        iconText: "󰖩"; text: window.t("tab.devices"); fontSize: 11
                        surfaceColor: Qt.lighter(window.themeBackground, 1.04)
                        hoverColor: window.surfaceBase; activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent; textColor: window.themeForeground; mutedColor: window.themeMuted
                        onClicked: window.selectSection("devices")
                    }
                    NavigationTab {
                        iconText: "󰀻"; text: window.t("tab.apps"); fontSize: 11
                        surfaceColor: Qt.lighter(window.themeBackground, 1.04)
                        hoverColor: window.surfaceBase; activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent; textColor: window.themeForeground; mutedColor: window.themeMuted
                        onClicked: window.selectSection("apps")
                    }
                    NavigationTab {
                        iconText: "󰠹"; text: window.t("tab.info"); fontSize: 11
                        surfaceColor: Qt.lighter(window.themeBackground, 1.04)
                        hoverColor: window.surfaceBase; activeFillColor: window.surfaceRaised
                        accentColor: window.themeAccent; textColor: window.themeForeground; mutedColor: window.themeMuted
                        onClicked: window.selectSection("info")
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: window.surfaceBorder }

                // 4) Tab Content Area (0..4 = Controls sub-tabs, 5 = Config tab, 6 = About tab, 7 = Readme tab)
                StackLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: {
                        if (window.topTab === "readme") return 7
                        if (window.topTab === "about") return 6
                        if (window.topTab === "config") return 5
                        if (window.currentSection === "apps") return 1
                        if (window.currentSection === "stream") return 2
                        if (window.currentSection === "devices") return 3
                        if (window.currentSection === "info") return 4
                        return 0
                    }

                    // =====================================================
                    // TAB 0: REMOTE CONTROL SURFACE (GENERATION-ADAPTIVE)
                    // =====================================================
                    ScrollView {
                        id: remoteScroll
                        focusPolicy: Qt.NoFocus
                        clip: true
                        contentWidth: availableWidth

                        ColumnLayout {
                            width: parent.width - 28
                            x: 14
                            y: 10
                            spacing: 10

                            // Inline Companion Pairing Callout for Unpaired tvOS 4K / HD Apple TVs
                            Rectangle {
                                id: companionPairBanner
                                objectName: "companionPairBanner"
                                Layout.fillWidth: true
                                visible: window.needsCompanionPairing
                                implicitHeight: cpBannerCol.implicitHeight + 16
                                radius: 10
                                color: Qt.alpha(window.themeWarning, 0.14)
                                border.color: Qt.alpha(window.themeWarning, 0.55)

                                ColumnLayout {
                                    id: cpBannerCol
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        PlainText {
                                            text: "󰌷"
                                            color: window.themeWarning
                                            font.pixelSize: 15
                                        }
                                        PlainText {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            color: window.themeForeground
                                            font.pixelSize: 11
                                            text: "Companion pairing is required on " + (window.deviceName || "this Apple TV")
                                                + " (" + (window.deviceGeneration || "tvOS") + ") to unlock Siri Remote D-Pad, Touchpad, TV/Home, Control Center, Power, Apps & Live Keyboard."
                                        }
                                        RemoteButton {
                                            visible: !window.pairingActive
                                            iconText: "󰌷"
                                            labelText: "Pair Companion Now"
                                            emphasized: true
                                            implicitHeight: 28; iconSize: 12; labelSize: 11
                                            fillColor: window.themeWarning; hoverColor: window.surfaceHover
                                            accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.themeWarning
                                            onTriggered: window.startPairing(window.deviceAddress, "Companion")
                                        }
                                    }

                                    // Inline 4-digit PIN entry right on the Remote tab when pairing is active
                                    RowLayout {
                                        Layout.fillWidth: true
                                        visible: window.pairingActive
                                        spacing: 6

                                        PlainText {
                                            text: window.pairingDeviceProvidesPin
                                                ? "Enter 4-digit PIN on TV:"
                                                : ("Enter PIN " + window.pairingGeneratedPin + " on TV:")
                                            color: window.themeAccent
                                            font.pixelSize: 11; font.bold: true
                                        }
                                        TextField {
                                            id: remotePairPinInput
                                            Layout.preferredWidth: 140
                                            visible: window.pairingDeviceProvidesPin
                                            placeholderText: "4-digit PIN"
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: remotePairPinInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.finishPairing(text); text = ""; window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            iconText: "󰄬"; labelText: "Finish Pairing"
                                            emphasized: true
                                            implicitHeight: 28; iconSize: 12; labelSize: 11
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: { window.finishPairing(remotePairPinInput.text); remotePairPinInput.text = ""; window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: "Cancel"
                                            implicitHeight: 28; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeUrgent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { remotePairPinInput.text = ""; window.cancelPairing(); window.refocusSurface() }
                                        }
                                    }
                                }
                            }

                            // Compact AirPlay Pairing Callout (shown once Companion is paired but AirPlay isn't yet)
                            Rectangle {
                                id: remoteAirPlayBanner
                                objectName: "remoteAirPlayBanner"
                                Layout.fillWidth: true
                                visible: window.needsAirPlayPairing && !window.needsCompanionPairing
                                implicitHeight: remoteApCol.implicitHeight + 14
                                radius: 10
                                color: Qt.alpha(window.themeAccent, 0.10)
                                border.color: Qt.alpha(window.themeAccent, 0.45)

                                ColumnLayout {
                                    id: remoteApCol
                                    anchors.fill: parent
                                    anchors.margins: 7
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        PlainText {
                                            text: "󰄘"
                                            color: window.themeAccent
                                            font.pixelSize: 14
                                        }
                                        PlainText {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            color: window.themeForeground
                                            font.pixelSize: 11
                                            text: "Pair AirPlay on " + (window.deviceName || "this Apple TV")
                                                + " to unlock Now Playing, Artwork, Volume slider & Hyprland Window Casting."
                                        }
                                        RemoteButton {
                                            visible: !window.pairingActive
                                            iconText: "󰌷"
                                            labelText: "Pair AirPlay"
                                            emphasized: true
                                            implicitHeight: 26; iconSize: 12; labelSize: 10
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: window.startPairing(window.deviceAddress, "AirPlay")
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        visible: window.pairingActive && window.pairingProtocol === "AirPlay"
                                        spacing: 6

                                        PlainText {
                                            text: window.pairingDeviceProvidesPin
                                                ? "Enter 4-digit AirPlay PIN on TV:"
                                                : ("Enter PIN " + window.pairingGeneratedPin + " on TV:")
                                            color: window.themeAccent
                                            font.pixelSize: 11; font.bold: true
                                        }
                                        TextField {
                                            id: remoteApPinInput
                                            Layout.preferredWidth: 130
                                            visible: window.pairingDeviceProvidesPin
                                            placeholderText: "4-digit PIN"
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: remoteApPinInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.finishPairing(text); text = ""; window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            iconText: "󰄬"; labelText: "Finish Pairing"
                                            emphasized: true
                                            implicitHeight: 26; iconSize: 12; labelSize: 10
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: { window.finishPairing(remoteApPinInput.text); remoteApPinInput.text = ""; window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: "Cancel"
                                            implicitHeight: 26; labelSize: 10
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeUrgent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { remoteApPinInput.text = ""; window.cancelPairing(); window.refocusSurface() }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                // ---- Left Column: Generation-Aware Clickpad / Touchpad + System Buttons
                                ColumnLayout {
                                    visible: !window.isHomePodDevice
                                    Layout.preferredWidth: 290
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 10

                                    // Generation remote profile pill
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 26
                                        radius: 6
                                        color: window.surfaceBase
                                        border.color: window.surfaceBorder
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8; anchors.rightMargin: 8
                                            PlainText {
                                                text: window.remoteProfileTitle
                                                color: window.isModernTvOsDevice ? window.themeAccent : Qt.alpha(window.themeForeground, 0.82)
                                                font.pixelSize: 10; font.bold: true
                                            }
                                            Item { Layout.fillWidth: true }
                                            PlainText {
                                                visible: window.isModernTvOsDevice
                                                text: window.companionPaired ? "Paired ✓" : "Unpaired"
                                                color: window.companionPaired ? window.themeAccent : window.themeWarning
                                                font.pixelSize: 10; font.bold: true
                                            }
                                        }
                                    }

                                    // Pad mode toggle (D-Pad vs Touchpad — shown on modern tvOS Siri Remote)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        visible: !window.isLegacyAtvDevice
                                        spacing: 6

                                        RemoteButton {
                                            Layout.fillWidth: true
                                            iconText: "󰸶"
                                            labelText: window.t("remote.dpad")
                                            active: window.padMode === "dpad"
                                            implicitHeight: 28; iconSize: 14; labelSize: 11
                                            fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.padMode = "dpad"
                                        }
                                        RemoteButton {
                                            Layout.fillWidth: true
                                            iconText: "󰵶"
                                            labelText: window.t("remote.touchpad")
                                            active: window.padMode === "touchpad"
                                            featureSupported: window.isFeatureSupported("Swipe") || window.isFeatureSupported("Click")
                                            implicitHeight: 28; iconSize: 14; labelSize: 11
                                            fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.padMode = "touchpad"
                                        }
                                    }

                                // Siri Clickpad / Touchpad Deck
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 230
                                    radius: 22
                                    color: window.surfaceBase
                                    border.color: window.surfaceBorder
                                    border.width: 1

                                    // D-Pad Mode
                                    Item {
                                        anchors.fill: parent
                                        visible: window.padMode === "dpad"

                                        // Outer decorative ring
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 204
                                            height: 204
                                            radius: 102
                                            color: window.surfaceRaised
                                            border.color: Qt.alpha(window.themeForeground, 0.16)
                                            border.width: 1.5
                                        }

                                        // UP
                                        RemoteButton {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.top: parent.top
                                            anchors.topMargin: 20
                                            width: 66; height: 48
                                            labelText: window.isModernTvOsDevice ? "󰅃" : "▲"
                                            labelSize: window.isModernTvOsDevice ? 22 : 16
                                            highlighted: window.flashAction === "up"
                                            featureSupported: window.isFeatureSupported("Up")
                                            fillColor: "transparent"; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: "transparent"
                                            onTriggered: window.sendRemoteAction("up")
                                            onHeld: window.sendRemoteAction("up", "Hold")
                                        }

                                        // DOWN
                                        RemoteButton {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: 20
                                            width: 66; height: 48
                                            labelText: window.isModernTvOsDevice ? "󰅀" : "▼"
                                            labelSize: window.isModernTvOsDevice ? 22 : 16
                                            highlighted: window.flashAction === "down"
                                            featureSupported: window.isFeatureSupported("Down")
                                            fillColor: "transparent"; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: "transparent"
                                            onTriggered: window.sendRemoteAction("down")
                                            onHeld: window.sendRemoteAction("down", "Hold")
                                        }

                                        // LEFT
                                        RemoteButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left
                                            anchors.leftMargin: 46
                                            width: 48; height: 66
                                            labelText: window.isModernTvOsDevice ? "󰅁" : "◀"
                                            labelSize: window.isModernTvOsDevice ? 22 : 16
                                            highlighted: window.flashAction === "left"
                                            featureSupported: window.isFeatureSupported("Left")
                                            fillColor: "transparent"; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: "transparent"
                                            onTriggered: window.sendRemoteAction("left")
                                            onHeld: window.sendRemoteAction("left", "Hold")
                                        }

                                        // RIGHT
                                        RemoteButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.right: parent.right
                                            anchors.rightMargin: 46
                                            width: 48; height: 66
                                            labelText: window.isModernTvOsDevice ? "󰅂" : "▶"
                                            labelSize: window.isModernTvOsDevice ? 22 : 16
                                            highlighted: window.flashAction === "right"
                                            featureSupported: window.isFeatureSupported("Right")
                                            fillColor: "transparent"; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: "transparent"
                                            onTriggered: window.sendRemoteAction("right")
                                            onHeld: window.sendRemoteAction("right", "Hold")
                                        }

                                        // CENTER SELECT
                                        RemoteButton {
                                            anchors.centerIn: parent
                                            width: 82; height: 82
                                            circular: true
                                            emphasized: true
                                            highlighted: window.flashAction === "select"
                                            labelText: window.t("remote.select")
                                            labelSize: 14
                                            featureSupported: window.isFeatureSupported("Select")
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: window.sendRemoteAction("select")
                                            onHeld: window.sendRemoteAction("select", "Hold")
                                        }
                                    }

                                    // Interactive Touchpad Mode
                                    Item {
                                        anchors.fill: parent
                                        visible: window.padMode === "touchpad"

                                        PlainText {
                                            anchors.centerIn: parent
                                            width: parent.width - 28
                                            horizontalAlignment: Text.AlignHCenter
                                            wrapMode: Text.WordWrap
                                            text: window.t("remote.touchHint")
                                            color: window.themeMuted
                                            font.pixelSize: 11
                                        }

                                        MouseArea {
                                            id: touchPadArea
                                            anchors.fill: parent
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                            property real startX: 0
                                            property real startY: 0
                                            property double pressMs: 0

                                            onPressed: function(mouse) {
                                                if (mouse.button === Qt.RightButton) {
                                                    window.sendRemoteAction("menu")
                                                    return
                                                }
                                                startX = mouse.x
                                                startY = mouse.y
                                                pressMs = Date.now()
                                            }
                                            onReleased: function(mouse) {
                                                if (mouse.button !== Qt.LeftButton) return
                                                var dx = mouse.x - startX
                                                var dy = mouse.y - startY
                                                var dist = Math.sqrt(dx * dx + dy * dy)
                                                var dur = Math.max(40, Math.min(1200, Date.now() - pressMs))
                                                if (dist >= 18) {
                                                    var sx = Math.max(0, Math.min(1000, (startX / width) * 1000))
                                                    var sy = Math.max(0, Math.min(1000, (startY / height) * 1000))
                                                    var ex = Math.max(0, Math.min(1000, (mouse.x / width) * 1000))
                                                    var ey = Math.max(0, Math.min(1000, (mouse.y / height) * 1000))
                                                    if (window.isFeatureSupported("Swipe")) {
                                                        window.sendTouchSwipe(sx, sy, ex, ey, dur)
                                                    } else {
                                                        // Graceful fallback to D-Pad direction on Apple TV 3
                                                        if (Math.abs(dx) > Math.abs(dy))
                                                            window.sendRemoteAction(dx > 0 ? "right" : "left")
                                                        else
                                                            window.sendRemoteAction(dy > 0 ? "down" : "up")
                                                    }
                                                } else {
                                                    var clickMode = dur > 450 ? "Hold" : window.inputActionMode
                                                    if (window.isFeatureSupported("Click"))
                                                        window.sendTouchClick(clickMode)
                                                    else
                                                        window.sendRemoteAction("select", clickMode)
                                                }
                                            }
                                            onDoubleClicked: function(mouse) {
                                                if (mouse.button !== Qt.LeftButton) return
                                                if (window.isFeatureSupported("Click"))
                                                    window.sendTouchClick("DoubleTap")
                                                else
                                                    window.sendRemoteAction("select", "DoubleTap")
                                            }
                                        }
                                    }
                                }

                                // Input Action Mode selector (SingleTap / DoubleTap / Hold)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    PlainText {
                                        text: window.t("remote.tapMode")
                                        color: window.themeMuted
                                        font.pixelSize: 11
                                    }
                                    Item { Layout.fillWidth: true }
                                    Repeater {
                                        model: [
                                            { id: "SingleTap", label: window.t("remote.singleTap") },
                                            { id: "DoubleTap", label: window.t("remote.doubleTap") },
                                            { id: "Hold", label: window.t("remote.hold") }
                                        ]
                                        RemoteButton {
                                            required property var modelData
                                            labelText: modelData.label
                                            active: window.inputActionMode === modelData.id
                                            implicitHeight: 24; implicitWidth: 54; labelSize: 10
                                            fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.inputActionMode = modelData.id
                                        }
                                    }
                                }

                                // Legacy Apple TV (Gen 2 / 3) System Deck: clean Menu + Main Menu
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: window.isLegacyAtvDevice
                                    spacing: 8

                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󰍜"; labelText: window.t("remote.menu")
                                        highlighted: window.flashAction === "menu"
                                        featureSupported: window.isFeatureSupported("Menu")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("menu")
                                        onHeld: window.sendRemoteAction("top_menu")
                                    }
                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󰋜"; labelText: window.t("remote.topMenu")
                                        highlighted: window.flashAction === "top_menu"
                                        featureSupported: window.isFeatureSupported("TopMenu")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("top_menu")
                                    }
                                }

                                // Modern tvOS Siri Remote System Deck (Apple TV HD 4th Gen & 4K 1st–3rd Gen)
                                GridLayout {
                                    Layout.fillWidth: true
                                    visible: !window.isLegacyAtvDevice
                                    columns: 2
                                    columnSpacing: 8
                                    rowSpacing: 8

                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: window.isSiriRemoteGen1 ? "󰍜" : "󰅁"
                                        labelText: window.isSiriRemoteGen1 ? "Menu" : "Back / Menu"
                                        iconSize: window.isSiriRemoteGen1 ? 14 : 17
                                        highlighted: window.flashAction === "menu"
                                        featureSupported: window.isFeatureSupported("Menu")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("menu")
                                        onHeld: window.sendRemoteAction("top_menu")
                                    }
                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󰔂"; labelText: "TV / Home"
                                        iconSize: 15
                                        highlighted: window.flashAction === "home"
                                        featureSupported: window.isFeatureSupported("Home")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("home")
                                        onHeld: window.sendRemoteAction("home_hold")
                                    }
                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󱕂"; labelText: window.t("remote.controlCenter")
                                        iconSize: 15
                                        highlighted: window.flashAction === "control_center"
                                        featureSupported: window.isFeatureSupported("ControlCenter") || window.isFeatureSupported("HomeHold")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction(window.isFeatureSupported("ControlCenter") ? "control_center" : "home_hold")
                                    }
                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󰐥"
                                        iconSize: 15
                                        labelText: window.powerState === "On" ? "Sleep TV" : "Wake TV"
                                        featureSupported: window.isFeatureSupported("TurnOn") || window.isFeatureSupported("TurnOff")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendPower(window.powerState === "On" ? "turn_off" : "turn_on")
                                    }
                                }

                                // Modern tvOS Siri Remote Secondary Row (App Switcher, Guide, Screensaver)
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: !window.isLegacyAtvDevice
                                    spacing: 6

                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󱒆"; labelText: "Switcher"
                                        implicitHeight: 30; iconSize: 14; labelSize: 10
                                        featureSupported: window.isFeatureSupported("Home")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("home", "DoubleTap")
                                    }
                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󰔃"; labelText: window.t("remote.guide")
                                        implicitHeight: 30; iconSize: 14; labelSize: 10
                                        featureSupported: window.isFeatureSupported("Guide")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("guide")
                                    }
                                    RemoteButton {
                                        Layout.fillWidth: true
                                        iconText: "󰸉"; labelText: window.t("remote.screensaver")
                                        implicitHeight: 30; iconSize: 13; labelSize: 10
                                        featureSupported: window.isFeatureSupported("Screensaver")
                                        fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                        accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                        onTriggered: window.sendRemoteAction("screensaver")
                                    }
                                }
                            }

                            // ---- Right Column: Transport, Modes, Volume, Quick Text
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                spacing: 12

                                // HomePod mode badge when a HomePod audio device is selected
                                Rectangle {
                                    Layout.fillWidth: true
                                    visible: window.isHomePodDevice
                                    implicitHeight: hpBarRow.implicitHeight + 12
                                    radius: 8
                                    color: Qt.alpha(window.themeWarning, 0.14)
                                    border.color: Qt.alpha(window.themeWarning, 0.45)
                                    RowLayout {
                                        id: hpBarRow
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 8
                                        PlainText { text: "󰓃"; color: window.themeWarning; font.pixelSize: 14 }
                                        PlainText {
                                            Layout.fillWidth: true
                                            text: "HomePod Audio Mode · Playback, Volume & AirPlay Streaming"
                                            color: window.themeForeground; font.pixelSize: 11; font.bold: true
                                        }
                                    }
                                }

                                // Playback & Transport Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: transportCol.implicitHeight + 20
                                    radius: 10
                                    color: window.surfaceBase
                                    border.color: window.surfaceBorder
                                    border.width: 1

                                    ColumnLayout {
                                        id: transportCol
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            PlainText {
                                                text: window.t("remote.transport")
                                                color: window.themeMuted
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                            Item { Layout.fillWidth: true }
                                            PlainText {
                                                text: window.t("remote.skipSec") + ":"
                                                color: window.themeMuted
                                                font.pixelSize: 10
                                            }
                                            Repeater {
                                                model: [10, 15, 30]
                                                RemoteButton {
                                                    required property int modelData
                                                    labelText: modelData + "s"
                                                    active: prefs.skipSeconds === modelData
                                                    implicitWidth: 34; implicitHeight: 22; labelSize: 10
                                                    fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                    accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                    onTriggered: prefs.skipSeconds = modelData
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: "󰒮"
                                                featureSupported: window.isFeatureSupported("Previous")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("previous")
                                            }
                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: window.isLegacyAtvDevice
                                                    ? "󰑟"
                                                    : (prefs.skipSeconds === 10 ? "󰴪" : (prefs.skipSeconds === 15 ? "󱥆" : "󰶖"))
                                                iconSize: window.isLegacyAtvDevice ? 14 : 16
                                                labelText: "-" + prefs.skipSeconds
                                                highlighted: window.flashAction === "skip_backward"
                                                featureSupported: window.isFeatureSupported("SkipBackward")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendSkip(-1)
                                            }
                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: "󰐎"
                                                iconSize: 17
                                                emphasized: true
                                                highlighted: window.flashAction === "play_pause"
                                                featureSupported: window.isFeatureSupported("PlayPause")
                                                fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                                onTriggered: window.sendRemoteAction("play_pause")
                                            }
                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: window.isLegacyAtvDevice
                                                    ? "󰈑"
                                                    : (prefs.skipSeconds === 10 ? "󰵱" : (prefs.skipSeconds === 15 ? "󱤺" : "󰴆"))
                                                iconSize: window.isLegacyAtvDevice ? 14 : 16
                                                labelText: "+" + prefs.skipSeconds
                                                highlighted: window.flashAction === "skip_forward"
                                                featureSupported: window.isFeatureSupported("SkipForward")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendSkip(1)
                                            }
                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: "󰒭"
                                                featureSupported: window.isFeatureSupported("Next")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("next")
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: "󰐊"; labelText: "Play"
                                                implicitHeight: 30; iconSize: 13; labelSize: 11
                                                featureSupported: window.isFeatureSupported("Play")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("play")
                                            }
                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: "󰏤"; labelText: "Pause"
                                                implicitHeight: 30; iconSize: 13; labelSize: 11
                                                featureSupported: window.isFeatureSupported("Pause")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("pause")
                                            }
                                            RemoteButton {
                                                Layout.fillWidth: true
                                                iconText: "󰓛"; labelText: "Stop"
                                                implicitHeight: 30; iconSize: 13; labelSize: 11
                                                featureSupported: window.isFeatureSupported("Stop")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("stop")
                                            }
                                        }
                                    }
                                }

                                // Audio & Volume Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: audioCol.implicitHeight + 20
                                    radius: 10
                                    color: window.surfaceBase
                                    border.color: window.surfaceBorder
                                    border.width: 1

                                    ColumnLayout {
                                        id: audioCol
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            PlainText {
                                                text: window.t("remote.volume")
                                                color: window.themeMuted
                                                font.pixelSize: 11
                                                font.bold: true
                                            }
                                            Item { Layout.fillWidth: true }
                                            PlainText {
                                                text: window.volumeAvailable ? (Commons.I18n.formatNumber(Math.round(window.volumePercent)) + "%") : "—"
                                                color: window.themeAccent
                                                font.pixelSize: 12
                                                font.bold: true
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RemoteButton {
                                                iconText: "󰸈"
                                                iconSize: 15
                                                implicitWidth: 38; implicitHeight: 32
                                                featureSupported: window.isFeatureSupported("SetVolume")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.setVolumeLevel(0)
                                            }
                                            RemoteButton {
                                                iconText: "󰝞"
                                                implicitWidth: 40; implicitHeight: 32
                                                highlighted: window.flashAction === "volume_down"
                                                featureSupported: window.isFeatureSupported("VolumeDown") || window.isFeatureSupported("SetVolume")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: { window.refocusSurface(); window.triggerFlash("volume_down"); window.sendAudioOp("volume_down") }
                                            }

                                            Slider {
                                                id: volumeSlider
                                                focusPolicy: Qt.NoFocus
                                                Layout.fillWidth: true
                                                from: 0
                                                to: 100
                                                stepSize: 1
                                                enabled: window.connected && window.isFeatureSupported("SetVolume")
                                                value: pressed ? value : window.volumePercent
                                                onMoved: window.setVolumeLevel(value)
                                            }

                                            RemoteButton {
                                                iconText: "󰝝"
                                                implicitWidth: 40; implicitHeight: 32
                                                highlighted: window.flashAction === "volume_up"
                                                featureSupported: window.isFeatureSupported("VolumeUp") || window.isFeatureSupported("SetVolume")
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: { window.refocusSurface(); window.triggerFlash("volume_up"); window.sendAudioOp("volume_up") }
                                            }
                                        }

                                        // Active Output Devices (multi-room AirPlay)
                                        RowLayout {
                                            Layout.fillWidth: true
                                            visible: window.outputDevices.length > 0
                                            spacing: 6

                                            PlainText {
                                                text: window.t("remote.outputs") + ":"
                                                color: window.themeMuted
                                                font.pixelSize: 10
                                            }
                                            Repeater {
                                                model: window.outputDevices
                                                Rectangle {
                                                    required property var modelData
                                                    radius: 4
                                                    color: Qt.alpha(window.themeAccent, 0.16)
                                                    border.color: Qt.alpha(window.themeAccent, 0.35)
                                                    implicitWidth: outLbl.implicitWidth + 10
                                                    implicitHeight: outLbl.implicitHeight + 4
                                                    PlainText {
                                                        id: outLbl
                                                        anchors.centerIn: parent
                                                        text: String(modelData.name || modelData.identifier || "")
                                                        color: window.themeAccent
                                                        font.pixelSize: 10
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Modes & Channels Card (Repeat, Shuffle, Ch+/Ch-)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: modesCol.implicitHeight + 20
                                    radius: 10
                                    color: window.surfaceBase
                                    border.color: window.surfaceBorder
                                    border.width: 1

                                    ColumnLayout {
                                        id: modesCol
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        spacing: 8

                                        PlainText {
                                            text: window.t("remote.modes")
                                            color: window.themeMuted
                                            font.pixelSize: 11
                                            font.bold: true
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            PlainText { text: window.t("remote.repeat"); color: window.themeMuted; font.pixelSize: 11 }
                                            Repeater {
                                                model: ["Off", "Track", "All"]
                                                RemoteButton {
                                                    required property string modelData
                                                    labelText: modelData
                                                    active: window.playingData && window.playingData.repeat === modelData
                                                    featureSupported: window.isFeatureSupported("SetRepeat")
                                                    implicitWidth: 48; implicitHeight: 26; labelSize: 10
                                                    fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                    accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                    onTriggered: window.setRepeatMode(modelData)
                                                }
                                            }

                                            Item { Layout.fillWidth: true }

                                            RemoteButton {
                                                visible: !window.isLegacyAtvDevice && !window.isHomePodDevice
                                                labelText: window.t("remote.channelDown")
                                                featureSupported: window.isFeatureSupported("ChannelDown")
                                                implicitWidth: 46; implicitHeight: 26; labelSize: 10
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("channel_down")
                                            }
                                            RemoteButton {
                                                visible: !window.isLegacyAtvDevice && !window.isHomePodDevice
                                                labelText: window.t("remote.channelUp")
                                                featureSupported: window.isFeatureSupported("ChannelUp")
                                                implicitWidth: 46; implicitHeight: 26; labelSize: 10
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.sendRemoteAction("channel_up")
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            PlainText { text: window.t("remote.shuffle"); color: window.themeMuted; font.pixelSize: 11 }
                                            Repeater {
                                                model: ["Off", "Albums", "Songs"]
                                                RemoteButton {
                                                    required property string modelData
                                                    labelText: modelData
                                                    active: window.playingData && window.playingData.shuffle === modelData
                                                    featureSupported: window.isFeatureSupported("SetShuffle")
                                                    implicitWidth: 56; implicitHeight: 26; labelSize: 10
                                                    fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                    accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                    onTriggered: window.setShuffleMode(modelData)
                                                }
                                            }
                                        }
                                    }
                                }

                                // Virtual Keyboard Card (full Append / Set / Read / Clear right on Remote tab)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: remoteKbCol.implicitHeight + 18
                                    radius: 10
                                    color: window.surfaceBase
                                    border.color: window.keyboardFocus === "Focused" ? window.themeAccent : window.surfaceBorder
                                    border.width: 1

                                    ColumnLayout {
                                        id: remoteKbCol
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        spacing: 6

                                        RowLayout {
                                            Layout.fillWidth: true
                                            PlainText {
                                                text: window.t("keyboard.title")
                                                color: window.themeForeground
                                                font.pixelSize: 11; font.bold: true
                                            }
                                            Item { Layout.fillWidth: true }
                                            PlainText {
                                                text: window.t("keyboard.focus").arg(window.keyboardFocus)
                                                color: window.keyboardFocus === "Focused" ? window.themeAccent : window.themeMuted
                                                font.pixelSize: 10
                                            }
                                        }

                                        PlainText {
                                            Layout.fillWidth: true
                                            visible: window.keyboardText.length > 0
                                            text: "TV Field: " + window.keyboardText
                                            color: window.themeAccent
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }

                                        TextField {
                                            id: quickTextField
                                            Layout.fillWidth: true
                                            placeholderText: window.t("keyboard.placeholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6
                                                color: window.surfaceRaised
                                                border.color: quickTextField.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) {
                                                window.refocusSurface()
                                                event.accepted = true
                                            }
                                            onAccepted: {
                                                if (text.length > 0) {
                                                    window.sendKeyboardOp("append", text)
                                                    text = ""
                                                }
                                                window.refocusSurface()
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RemoteButton {
                                                Layout.fillWidth: true
                                                labelText: window.t("keyboard.append")
                                                featureSupported: window.isFeatureSupported("TextAppend")
                                                implicitHeight: 28; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: {
                                                    window.sendKeyboardOp("append", quickTextField.text)
                                                    quickTextField.text = ""
                                                    window.refocusSurface()
                                                }
                                            }

                                            RemoteButton {
                                                Layout.fillWidth: true
                                                labelText: window.t("keyboard.set")
                                                featureSupported: window.isFeatureSupported("TextSet")
                                                implicitHeight: 28; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: {
                                                    window.sendKeyboardOp("set", quickTextField.text)
                                                    window.refocusSurface()
                                                }
                                            }

                                            RemoteButton {
                                                Layout.fillWidth: true
                                                labelText: window.t("keyboard.read")
                                                featureSupported: window.isFeatureSupported("TextGet")
                                                implicitHeight: 28; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: {
                                                    window.sendKeyboardOp("get", "")
                                                    window.refocusSurface()
                                                }
                                            }

                                            RemoteButton {
                                                Layout.fillWidth: true
                                                labelText: window.t("keyboard.clear")
                                                featureSupported: window.isFeatureSupported("TextClear")
                                                implicitHeight: 28; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: {
                                                    window.sendKeyboardOp("clear", "")
                                                    window.refocusSurface()
                                                }
                                            }
                                        }
                                    }
                                }

                                // Keyboard shortcut hint
                                PlainText {
                                    Layout.fillWidth: true
                                    visible: window.keyboardRemoteMode
                                    text: window.t("remote.keyHint")
                                    color: Qt.alpha(window.themeForeground, 0.62)
                                    font.pixelSize: 10
                                    wrapMode: Text.WordWrap
                                }
                            }
                            }

                            Item { height: 10 }
                        }
                    }

                    // =====================================================
                    // TAB 1: APPS, VIRTUAL KEYBOARD & USER ACCOUNTS
                    // =====================================================
                    ScrollView {
                        id: appsScroll
                        focusPolicy: Qt.NoFocus
                        clip: true
                        contentWidth: availableWidth

                        ColumnLayout {
                            width: parent.width - 28
                            x: 14
                            y: 14
                            spacing: 12

                            PlainText {
                                Layout.fillWidth: true
                                text: window.t("nav.appsHint")
                                color: Qt.alpha(window.themeForeground, 0.62)
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }

                            // Virtual Keyboard Studio
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: kbStudioCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.surfaceBorder

                                ColumnLayout {
                                    id: kbStudioCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        PlainText {
                                            text: window.t("keyboard.title")
                                            color: window.themeForeground
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        PlainText {
                                            text: window.t("keyboard.focus").arg(window.keyboardFocus)
                                            color: window.keyboardFocus === "Focused" ? window.themeAccent : window.themeMuted
                                            font.pixelSize: 11
                                        }
                                    }

                                    PlainText {
                                        Layout.fillWidth: true
                                        visible: window.keyboardText.length > 0
                                        text: "TV Field: " + window.keyboardText
                                        color: window.themeAccent
                                        font.pixelSize: 11
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TextField {
                                            id: studioKbInput
                                            Layout.fillWidth: true
                                            placeholderText: window.t("keyboard.placeholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: studioKbInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.sendKeyboardOp("append", text); window.refocusSurface() }
                                        }

                                        RemoteButton {
                                            labelText: window.t("keyboard.append")
                                            featureSupported: window.isFeatureSupported("TextAppend")
                                            implicitHeight: 32; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.sendKeyboardOp("append", studioKbInput.text); window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: window.t("keyboard.set")
                                            featureSupported: window.isFeatureSupported("TextSet")
                                            implicitHeight: 32; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.sendKeyboardOp("set", studioKbInput.text); window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: window.t("keyboard.read")
                                            featureSupported: window.isFeatureSupported("TextGet")
                                            implicitHeight: 32; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.sendKeyboardOp("get", ""); window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: window.t("keyboard.clear")
                                            featureSupported: window.isFeatureSupported("TextClear")
                                            implicitHeight: 32; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.sendKeyboardOp("clear", ""); window.refocusSurface() }
                                        }
                                    }
                                }
                            }

                            // Apps Launcher Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: appsCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.surfaceBorder

                                ColumnLayout {
                                    id: appsCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        PlainText {
                                            text: window.t("apps.title")
                                            color: window.themeForeground
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        RemoteButton {
                                            iconText: "󰑐"; labelText: window.t("apps.load")
                                            featureSupported: window.isFeatureSupported("AppList")
                                            implicitHeight: 28; iconSize: 13; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.loadApps()
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TextField {
                                            id: customAppInput
                                            Layout.fillWidth: true
                                            placeholderText: window.t("apps.customPlaceholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: customAppInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.launchApp(text); window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: window.t("apps.launch")
                                            featureSupported: window.isFeatureSupported("LaunchApp")
                                            implicitHeight: 32; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.launchApp(customAppInput.text)
                                        }
                                    }

                                        TextField {
                                            id: appFilterInput
                                            Layout.fillWidth: true
                                            visible: window.appsList.length > 0
                                            placeholderText: window.t("apps.searchPlaceholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: appFilterInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: window.refocusSurface()
                                        }

                                    PlainText {
                                        Layout.fillWidth: true
                                        visible: window.appsList.length === 0
                                        text: window.t("apps.empty")
                                        color: window.themeMuted
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        visible: window.appsList.length > 0

                                        Repeater {
                                            model: window.filteredApps(appFilterInput.text)
                                            RemoteButton {
                                                required property var modelData
                                                required property int index
                                                iconText: "󰀻"
                                                labelText: String(modelData.name || modelData.identifier || "")
                                                highlighted: window.currentSection === "apps" && window.appsNavIndex === index
                                                implicitHeight: 30; iconSize: 13; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: { window.appsNavIndex = index; window.launchApp(modelData.identifier); window.refocusSurface() }
                                            }
                                        }
                                    }
                                }
                            }

                            // User Accounts Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: acctCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.surfaceBorder

                                ColumnLayout {
                                    id: acctCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        PlainText {
                                            text: window.t("accounts.title")
                                            color: window.themeForeground
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        RemoteButton {
                                            iconText: "󰀄"; labelText: window.t("accounts.load")
                                            featureSupported: window.isFeatureSupported("AccountList")
                                            implicitHeight: 28; iconSize: 13; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.loadAccounts()
                                        }
                                    }

                                    PlainText {
                                        Layout.fillWidth: true
                                        visible: window.accountsList.length === 0
                                        text: window.t("accounts.empty")
                                        color: window.themeMuted
                                        font.pixelSize: 11
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        visible: window.accountsList.length > 0
                                        Repeater {
                                            model: window.accountsList
                                            RemoteButton {
                                                required property var modelData
                                                required property int index
                                                readonly property int navOffset: window.filteredApps(appFilterInput.text).length + index
                                                iconText: "󰀄"
                                                labelText: String(modelData.name || modelData.identifier || "")
                                                highlighted: window.currentSection === "apps" && window.appsNavIndex === navOffset
                                                implicitHeight: 30; iconSize: 13; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: { window.appsNavIndex = navOffset; window.switchAccount(modelData.identifier); window.refocusSurface() }
                                            }
                                        }
                                    }
                                }
                            }

                            Item { height: 12 }
                        }
                    }

                    // =====================================================
                    // TAB 2: AIRPLAY URL & FILE STREAMING
                    // =====================================================
                    ScrollView {
                        id: streamScroll
                        focusPolicy: Qt.NoFocus
                        clip: true
                        contentWidth: availableWidth

                        ColumnLayout {
                            width: parent.width - 28
                            x: 14
                            y: 14
                            spacing: 12

                            PlainText {
                                Layout.fillWidth: true
                                text: window.t("nav.streamHint")
                                color: Qt.alpha(window.themeForeground, 0.62)
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }

                            // Inline AirPlay Pairing Banner on AirPlay tab when AirPlay is mandatory & unpaired
                            Rectangle {
                                id: streamAirPlayPairBanner
                                objectName: "streamAirPlayPairBanner"
                                Layout.fillWidth: true
                                visible: window.needsAirPlayPairing
                                implicitHeight: streamApCol.implicitHeight + 16
                                radius: 10
                                color: Qt.alpha(window.themeWarning, 0.14)
                                border.color: Qt.alpha(window.themeWarning, 0.55)

                                ColumnLayout {
                                    id: streamApCol
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        PlainText { text: "󰌷"; color: window.themeWarning; font.pixelSize: 15 }
                                        PlainText {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            color: window.themeForeground
                                            font.pixelSize: 11
                                            text: "AirPlay pairing is mandatory on " + (window.deviceName || "this Apple TV")
                                                + " before casting Hyprland windows, URLs, or local files (also unlocks Now Playing, Artwork & Volume)."
                                        }
                                        RemoteButton {
                                            visible: !window.pairingActive
                                            iconText: "󰌷"; labelText: "Pair AirPlay Now"
                                            emphasized: true
                                            implicitHeight: 28; iconSize: 12; labelSize: 11
                                            fillColor: window.themeWarning; hoverColor: window.surfaceHover
                                            accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.themeWarning
                                            onTriggered: window.startPairing(window.deviceAddress, "AirPlay")
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        visible: window.pairingActive
                                        spacing: 6
                                        PlainText {
                                            text: window.pairingDeviceProvidesPin
                                                ? "Enter 4-digit PIN on TV:"
                                                : ("Enter PIN " + window.pairingGeneratedPin + " on TV:")
                                            color: window.themeAccent; font.pixelSize: 11; font.bold: true
                                        }
                                        TextField {
                                            id: streamApPinInput
                                            Layout.preferredWidth: 130
                                            visible: window.pairingDeviceProvidesPin
                                            placeholderText: "4-digit PIN"
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: streamApPinInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.finishPairing(text); text = ""; window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            iconText: "󰄬"; labelText: "Finish Pairing"
                                            emphasized: true
                                            implicitHeight: 28; iconSize: 12; labelSize: 11
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: { window.finishPairing(streamApPinInput.text); streamApPinInput.text = ""; window.refocusSurface() }
                                        }
                                        RemoteButton {
                                            labelText: "Cancel"
                                            implicitHeight: 28; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeUrgent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { streamApPinInput.text = ""; window.cancelPairing(); window.refocusSurface() }
                                        }
                                    }
                                }
                            }

                            // Cast Hyprland Window / Monitor via AirPlay HLS
                            Rectangle {
                                id: castWindowCard
                                objectName: "castWindowCard"
                                Layout.fillWidth: true
                                implicitHeight: castCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.castActive ? window.themeAccent : window.surfaceBorder
                                border.width: window.castActive ? 1.5 : 1

                                ColumnLayout {
                                    id: castCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        PlainText {
                                            text: "󰍹  Cast Hyprland Window / Monitor (AirPlay HLS)"
                                            color: window.themeForeground
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            implicitWidth: castStatusLbl.implicitWidth + 12
                                            implicitHeight: 20; radius: 6
                                            color: window.castActive ? Qt.alpha("#22c55e", 0.20) : window.surfaceRaised
                                            border.color: window.castActive ? "#22c55e" : window.surfaceBorder
                                            PlainText {
                                                id: castStatusLbl
                                                anchors.centerIn: parent
                                                text: window.castActive
                                                    ? "● LIVE"
                                                    : (window.castStarting ? "Starting…" : ((window.castLanIp || "LAN") + ":" + window.castPort))
                                                color: window.castActive ? "#22c55e" : window.themeMuted
                                                font.pixelSize: 10; font.bold: true
                                            }
                                        }
                                    }

                                    // Primary Crosshair Region + Portal Window Picker + Stop Cast row
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        RemoteButton {
                                            objectName: "castRegionButton"
                                            Layout.fillWidth: true
                                            iconText: "󰩭"
                                            labelText: window.castStarting ? "Selecting…" : "Click Window / Drag Region"
                                            emphasized: !window.castActive
                                            featureSupported: window.connected && window.castGsrAvailable && window.castFfmpegAvailable
                                            implicitHeight: 34; iconSize: 14; labelSize: 11
                                            fillColor: window.castActive ? window.surfaceRaised : window.themeAccent
                                            hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: window.startCast("slurp", "Selected Window / Region")
                                        }

                                        RemoteButton {
                                            objectName: "castPortalButton"
                                            Layout.fillWidth: true
                                            iconText: "󰍹"
                                            labelText: "Pick Window (Portal)"
                                            featureSupported: window.connected && window.castGsrAvailable && window.castFfmpegAvailable
                                            implicitHeight: 34; iconSize: 14; labelSize: 11
                                            fillColor: window.surfaceRaised
                                            hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.startCast("portal", "Hyprland Window (Portal)")
                                        }

                                        RemoteButton {
                                            objectName: "stopCastButton"
                                            visible: window.castActive || window.castStarting
                                            iconText: "󰓛"; labelText: "Stop Cast"
                                            emphasized: true
                                            implicitHeight: 34; iconSize: 14; labelSize: 11
                                            fillColor: window.themeUrgent; hoverColor: window.surfaceHover
                                            accentColor: window.themeUrgent; textColor: window.themeForeground; borderColor: window.themeUrgent
                                            onTriggered: window.stopCast()
                                        }
                                    }

                                    // Quick-Pick Hyprland Window / Monitor Dropdown + Cast Selected
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        ComboBox {
                                            id: castSourceCombo
                                            objectName: "castSourceCombo"
                                            focusPolicy: Qt.NoFocus
                                            Layout.fillWidth: true
                                            implicitHeight: 30
                                            model: window.castSources
                                            textRole: "label"
                                            displayText: (currentIndex >= 0 && currentIndex < window.castSources.length)
                                                ? String(window.castSources[currentIndex].label || "")
                                                : "Click Refresh to list Hyprland windows & monitors…"
                                            Connections {
                                                target: castSourceCombo.popup
                                                function onOpened() { window.loadCastSources() }
                                                function onClosed() { Qt.callLater(window.refocusSurface) }
                                            }
                                            contentItem: PlainText {
                                                leftPadding: 8; rightPadding: 22
                                                verticalAlignment: Text.AlignVCenter
                                                text: castSourceCombo.displayText
                                                color: window.themeForeground
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                            indicator: PlainText {
                                                anchors.right: parent.right; anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "▾"; color: window.themeAccent; font.pixelSize: 11
                                            }
                                            background: Rectangle {
                                                radius: 6
                                                color: castSourceCombo.hovered ? window.surfaceHover : window.surfaceRaised
                                                border.color: castSourceCombo.popup.visible ? window.themeAccent : window.surfaceBorder
                                            }
                                        }

                                        RemoteButton {
                                            iconText: "󰑐"
                                            implicitWidth: 32; implicitHeight: 30; iconSize: 13
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.loadCastSources(); window.refocusSurface() }
                                        }

                                        RemoteButton {
                                            iconText: "󰄘"; labelText: "Cast Selected"
                                            featureSupported: window.connected && window.castSources.length > 0 && window.castGsrAvailable && window.castFfmpegAvailable
                                            implicitHeight: 30; iconSize: 13; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: {
                                                var idx = castSourceCombo.currentIndex
                                                if (idx < 0 || idx >= window.castSources.length) idx = 0
                                                var src = window.castSources[idx]
                                                if (src) window.startCast(src.target, src.label, src)
                                            }
                                        }
                                    }

                                    // Selected Source System Indicator Strip (Type · Name · App · Resolution · Monitor · WS)
                                    Rectangle {
                                        id: selMetaRect
                                        objectName: "selectedCastSourceMeta"
                                        Layout.fillWidth: true
                                        readonly property var selSrc: (castSourceCombo.currentIndex >= 0 && castSourceCombo.currentIndex < window.castSources.length)
                                            ? window.castSources[castSourceCombo.currentIndex]
                                            : null
                                        visible: !window.castActive && selSrc !== null
                                        implicitHeight: selSrcRow.implicitHeight + 10
                                        radius: 6
                                        color: window.surfaceRaised
                                        border.color: Qt.alpha(window.surfaceBorder, 0.7)

                                        RowLayout {
                                            id: selSrcRow
                                            anchors.fill: parent
                                            anchors.leftMargin: 8; anchors.rightMargin: 8
                                            anchors.topMargin: 5; anchors.bottomMargin: 5
                                            spacing: 6

                                            Rectangle {
                                                implicitWidth: selTypeLbl.implicitWidth + 10
                                                implicitHeight: 18; radius: 4
                                                color: Qt.alpha(window.themeAccent, 0.18)
                                                border.color: Qt.alpha(window.themeAccent, 0.45)
                                                PlainText {
                                                    id: selTypeLbl
                                                    anchors.centerIn: parent
                                                    text: selMetaRect.selSrc ? String(selMetaRect.selSrc.source_type || "Source") : ""
                                                    color: window.themeAccent
                                                    font.pixelSize: 9; font.bold: true
                                                }
                                            }
                                            PlainText {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                color: window.themeForeground
                                                font.pixelSize: 10
                                                text: {
                                                    var s = selMetaRect.selSrc
                                                    if (!s) return ""
                                                    var parts = []
                                                    if (s.source_name) parts.push(String(s.source_name))
                                                    if (s.app_class && s.app_class !== s.source_name && s.app_class !== "display")
                                                        parts.push("[" + String(s.app_class) + "]")
                                                    if (s.resolution) parts.push(String(s.resolution))
                                                    if (s.monitor) parts.push(String(s.monitor))
                                                    if (s.workspace) parts.push("WS " + String(s.workspace))
                                                    return parts.join(" · ")
                                                }
                                            }
                                        }
                                    }

                                    // Stream options: Audio + FPS
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        RemoteButton {
                                            iconText: window.castIncludeAudio ? "󰕾" : "󰸈"
                                            labelText: window.castIncludeAudio ? "Desktop Audio: ON" : "Desktop Audio: OFF"
                                            active: window.castIncludeAudio
                                            implicitHeight: 26; iconSize: 12; labelSize: 10
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.castIncludeAudio = !window.castIncludeAudio; window.refocusSurface() }
                                        }

                                        Item { Layout.fillWidth: true }

                                        PlainText { text: "FPS:"; color: window.themeMuted; font.pixelSize: 10 }
                                        Repeater {
                                            model: [24, 30, 60]
                                            RemoteButton {
                                                required property int modelData
                                                labelText: modelData + ""
                                                active: window.castFps === modelData
                                                implicitWidth: 34; implicitHeight: 24; labelSize: 10
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: { window.castFps = modelData; window.refocusSurface() }
                                            }
                                        }
                                    }

                                    // Active Cast System Indicator Banner (Type · Window/Tile Name · Resolution · Monitor · FPS · URL)
                                    Rectangle {
                                        objectName: "activeCastMetaCard"
                                        Layout.fillWidth: true
                                        visible: window.castActive && window.castStreamUrl.length > 0
                                        implicitHeight: activeCastCol.implicitHeight + 14
                                        radius: 8
                                        color: Qt.alpha("#22c55e", 0.10)
                                        border.color: Qt.alpha("#22c55e", 0.50)

                                        ColumnLayout {
                                            id: activeCastCol
                                            anchors.fill: parent
                                            anchors.margins: 7
                                            spacing: 4

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6

                                                Rectangle {
                                                    implicitWidth: liveTypeBadge.implicitWidth + 10
                                                    implicitHeight: 18; radius: 4
                                                    color: Qt.alpha("#22c55e", 0.22)
                                                    border.color: "#22c55e"
                                                    PlainText {
                                                        id: liveTypeBadge
                                                        anchors.centerIn: parent
                                                        text: window.castSourceType || "Live"
                                                        color: "#22c55e"
                                                        font.pixelSize: 9; font.bold: true
                                                    }
                                                }
                                                PlainText {
                                                    Layout.fillWidth: true
                                                    text: window.castSourceName || window.castLabel
                                                    color: window.themeForeground
                                                    font.pixelSize: 11; font.bold: true
                                                    elide: Text.ElideRight
                                                }
                                                PlainText {
                                                    text: [
                                                        window.castResolution,
                                                        window.castFps + " fps",
                                                        window.castIncludeAudio ? "Audio ON" : "Audio OFF",
                                                        window.castMonitor,
                                                        window.castWorkspace ? ("WS " + window.castWorkspace) : ""
                                                    ].filter(function(x) { return x && x.length > 0 }).join(" · ")
                                                    color: window.themeAccent
                                                    font.pixelSize: 10
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6

                                                CopyButton {
                                                    textToCopy: window.castStreamUrl
                                                    tooltipText: "Copy HLS stream URL (or open /preview in browser)"
                                                    iconSize: 12
                                                    fillColor: "transparent"; hoverColor: window.surfaceHover
                                                    accentColor: window.themeAccent; textColor: window.themeAccent
                                                    onCopiedDone: window.refocusSurface()
                                                }
                                                PlainText {
                                                    Layout.fillWidth: true
                                                    text: (window.castAppClass ? ("[" + window.castAppClass + "] · ") : "")
                                                        + "H.264+AAC HLS → " + window.castStreamUrl
                                                    color: window.themeForeground
                                                    font.pixelSize: 11
                                                    elide: Text.ElideMiddle
                                                }
                                                PlainText {
                                                    visible: window.castPreviewUrl.length > 0
                                                    text: "Preview:"
                                                    color: Qt.alpha(window.themeForeground, 0.85)
                                                    font.pixelSize: 10
                                                    font.bold: true
                                                }
                                                // Split Preview button: left half opens Chromium tab, right half toggles inline UX preview
                                                Rectangle {
                                                    objectName: "splitPreviewControl"
                                                    visible: window.castPreviewUrl.length > 0
                                                    implicitHeight: 24
                                                    implicitWidth: splitPreviewRow.implicitWidth + 2
                                                    radius: 6
                                                    color: window.surfaceRaised
                                                    border.width: 1
                                                    border.color: window.castInlinePreviewOpen ? window.themeAccent : window.surfaceBorder
                                                    clip: true

                                                    RowLayout {
                                                        id: splitPreviewRow
                                                        anchors.fill: parent
                                                        anchors.margins: 1
                                                        spacing: 0

                                                        Rectangle {
                                                            id: browserHalf
                                                            objectName: "openBrowserPreviewButton"
                                                            implicitHeight: 22
                                                            implicitWidth: browserHalfRow.implicitWidth + 14
                                                            radius: 5
                                                            color: browserHalfMa.pressed
                                                                ? Qt.lighter(window.surfaceHover, 1.1)
                                                                : (browserHalfMa.containsMouse ? window.surfaceHover : "transparent")

                                                            Row {
                                                                id: browserHalfRow
                                                                anchors.centerIn: parent
                                                                spacing: 4
                                                                PlainText { text: "󰖟"; color: window.themeAccent; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                                                                PlainText { text: "Tab"; color: window.themeForeground; font.pixelSize: 10; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                                                            }

                                                            MouseArea {
                                                                id: browserHalfMa
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    Qt.openUrlExternally(window.castPreviewUrl)
                                                                    window.refocusSurface()
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            Layout.fillHeight: true
                                                            Layout.topMargin: 3
                                                            Layout.bottomMargin: 3
                                                            implicitWidth: 1
                                                            color: window.surfaceBorder
                                                        }

                                                        Rectangle {
                                                            id: inlineHalf
                                                            objectName: "toggleInlinePreviewButton"
                                                            implicitHeight: 22
                                                            implicitWidth: inlineHalfRow.implicitWidth + 14
                                                            radius: 5
                                                            color: window.castInlinePreviewOpen
                                                                ? Qt.alpha(window.themeAccent, 0.24)
                                                                : (inlineHalfMa.pressed
                                                                    ? Qt.lighter(window.surfaceHover, 1.1)
                                                                    : (inlineHalfMa.containsMouse ? window.surfaceHover : "transparent"))

                                                            Row {
                                                                id: inlineHalfRow
                                                                anchors.centerIn: parent
                                                                spacing: 4
                                                                PlainText {
                                                                    text: "󰹑"
                                                                    color: window.castInlinePreviewOpen ? window.themeAccent : window.themeForeground
                                                                    font.pixelSize: 12
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                }
                                                                PlainText {
                                                                    text: "Inline"
                                                                    color: window.castInlinePreviewOpen ? window.themeAccent : window.themeForeground
                                                                    font.pixelSize: 10
                                                                    font.bold: true
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: inlineHalfMa
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    window.castInlinePreviewOpen = !window.castInlinePreviewOpen
                                                                    window.refocusSurface()
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Two-step UFW LAN Firewall Authorization & Open Port Bar
                                    Rectangle {
                                        id: fwAuthCard
                                        objectName: "fwAuthCard"
                                        Layout.fillWidth: true
                                        implicitHeight: fwCol.implicitHeight + 14
                                        radius: 8
                                        color: window.fwPortOpen
                                            ? Qt.alpha("#22c55e", 0.10)
                                            : (window.fwAuthorized ? Qt.alpha(window.themeAccent, 0.14) : Qt.alpha(window.themeWarning, 0.10))
                                        border.color: window.fwPortOpen
                                            ? Qt.alpha("#22c55e", 0.45)
                                            : (window.fwAuthorized ? Qt.alpha("#22c55e", 0.65) : Qt.alpha(window.themeWarning, 0.45))

                                        ColumnLayout {
                                            id: fwCol
                                            anchors.fill: parent
                                            anchors.margins: 7
                                            spacing: 6

                                            // Already open state
                                            RowLayout {
                                                Layout.fillWidth: true
                                                visible: window.fwPortOpen
                                                spacing: 6
                                                PlainText { text: "󰄬"; color: "#22c55e"; font.pixelSize: 13; font.bold: true }
                                                PlainText {
                                                    Layout.fillWidth: true
                                                    text: "LAN Firewall Ready — TCP+UDP " + window.castPort + " open for " + window.fwSubnet + " (~1.5–3s low-latency HLS)"
                                                    color: window.themeForeground
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            // Closed state: 2-step Authorize (Fingerprint/Password) -> Open Firewall Port
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                visible: !window.fwPortOpen
                                                spacing: 6

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    PlainText {
                                                        text: window.fwAuthorized ? "󰄬" : "󰒄"
                                                        color: window.fwAuthorized ? "#22c55e" : window.themeWarning
                                                        font.pixelSize: 13
                                                    }
                                                    PlainText {
                                                        Layout.fillWidth: true
                                                        wrapMode: Text.WordWrap
                                                        color: window.themeForeground
                                                        font.pixelSize: 10
                                                        text: window.fwAuthorized
                                                            ? ("Auth granted (60s) — click Step 2 to open LAN TCP+UDP port " + window.castPort + " for " + window.fwSubnet + ".")
                                                            : ("UFW needs LAN TCP+UDP port " + window.castPort + " (HLS + AirPlay clock sync). Authorize, then open:")
                                                    }
                                                    CopyButton {
                                                        objectName: "copyCastUfwButton"
                                                        textToCopy: window.castUfwCommand
                                                        tooltipText: "Copy manual sudo ufw command"
                                                        iconSize: 12
                                                        fillColor: "transparent"; hoverColor: window.surfaceHover
                                                        accentColor: window.themeAccent; textColor: window.themeMuted
                                                        onCopiedDone: window.refocusSurface()
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    RemoteButton {
                                                        objectName: "fwAuthButton"
                                                        Layout.fillWidth: true
                                                        iconText: window.fwAuthorized ? "󰄬" : "󰈷"
                                                        labelText: window.fwBusy && !window.fwAuthorized
                                                            ? "Authorizing…"
                                                            : (window.fwAuthorized ? "1. Authorized" : "1. Authorize (Fingerprint / Password)")
                                                        active: window.fwAuthorized
                                                        emphasized: !window.fwAuthorized && !window.fwBusy
                                                        featureSupported: window.fwPkexecAvailable && !window.fwBusy
                                                        implicitHeight: 30; iconSize: 13; labelSize: 11
                                                        fillColor: window.fwAuthorized ? Qt.alpha("#22c55e", 0.22) : window.themeWarning
                                                        hoverColor: window.surfaceHover
                                                        accentColor: window.fwAuthorized ? "#22c55e" : window.themeWarning
                                                        textColor: window.themeForeground
                                                        borderColor: window.fwAuthorized ? "#22c55e" : window.themeWarning
                                                        onTriggered: {
                                                            if (!window.fwBusy && !window.fwAuthorized)
                                                                window.authorizeFirewall()
                                                        }
                                                    }

                                                    RemoteButton {
                                                        objectName: "fwOpenPortButton"
                                                        Layout.fillWidth: true
                                                        iconText: window.fwAuthorized ? "󰒃" : "󰌾"
                                                        labelText: (window.fwBusy && window.fwAuthorized)
                                                            ? "Opening Port…"
                                                            : ("2. Open LAN Port " + window.castPort)
                                                        emphasized: window.fwAuthorized && !window.fwBusy
                                                        featureSupported: window.fwAuthorized && !window.fwBusy
                                                        implicitHeight: 30; iconSize: 13; labelSize: 11
                                                        fillColor: window.fwAuthorized ? "#22c55e" : window.surfaceRaised
                                                        hoverColor: window.surfaceHover
                                                        accentColor: window.fwAuthorized ? "#22c55e" : window.surfaceBorder
                                                        textColor: window.themeForeground
                                                        borderColor: window.fwAuthorized ? "#22c55e" : window.surfaceBorder
                                                        onTriggered: {
                                                            if (window.fwAuthorized && !window.fwBusy)
                                                                window.openFirewallPort()
                                                        }
                                                    }

                                                    RemoteButton {
                                                        visible: window.fwAuthorized && !window.fwBusy
                                                        labelText: "Cancel"
                                                        implicitHeight: 30; labelSize: 10
                                                        fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                        accentColor: window.themeUrgent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                        onTriggered: window.cancelFirewallAuth()
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Inline Live Stream Preview Container (toggled by the Inline half of the Preview button)
                                    InlineCastPreview {
                                        id: inlineCastPreview
                                        Layout.fillWidth: true
                                        visible: window.castActive && window.castInlinePreviewOpen && window.castStreamUrl.length > 0
                                        active: window.castActive && window.castInlinePreviewOpen && window.visible && window.topTab === "controls" && window.currentSection === "stream"
                                        streamUrl: window.castStreamUrl
                                        snapshotUrl: window.castSnapshotUrl
                                        sourceLabel: window.castSourceName || window.castLabel
                                        resolution: window.castResolution
                                        fps: window.castFps
                                        muted: window.castInlinePreviewMuted
                                        themeForeground: window.themeForeground
                                        themeAccent: window.themeAccent
                                        themeWarning: window.themeWarning
                                        themeMuted: window.themeMuted
                                        surfaceBase: window.surfaceBase
                                        surfaceRaised: window.surfaceRaised
                                        surfaceHover: window.surfaceHover
                                        surfaceBorder: window.surfaceBorder
                                        onMutedChanged: window.castInlinePreviewMuted = muted
                                        onCloseRequested: window.castInlinePreviewOpen = false
                                        onInteractionDone: window.refocusSurface()
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: urlCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: (window.currentSection === "stream" && (window.streamNavIndex === 0 || window.streamNavIndex === 1)) ? window.themeAccent : window.surfaceBorder

                                ColumnLayout {
                                    id: urlCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    PlainText {
                                        text: window.t("stream.urlTitle")
                                        color: window.themeForeground
                                        font.pixelSize: 13; font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TextField {
                                            id: streamUrlInput
                                            Layout.fillWidth: true
                                            placeholderText: window.t("stream.urlPlaceholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: (streamUrlInput.activeFocus || (window.currentSection === "stream" && window.streamNavIndex === 0)) ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.streamUrl(text, Number(streamPosInput.text) || 0); window.refocusSurface() }
                                        }

                                        TextField {
                                            id: streamPosInput
                                            Layout.preferredWidth: 96
                                            placeholderText: window.t("stream.positionPlaceholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: (streamPosInput.activeFocus || (window.currentSection === "stream" && window.streamNavIndex === 1)) ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.streamUrl(streamUrlInput.text, Number(text) || 0); window.refocusSurface() }
                                        }

                                        RemoteButton {
                                            iconText: "󰄘"; labelText: window.t("stream.playUrl")
                                            emphasized: true
                                            featureSupported: window.isFeatureSupported("PlayUrl")
                                            implicitHeight: 34; iconSize: 14; labelSize: 11
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: window.streamUrl(streamUrlInput.text, Number(streamPosInput.text) || 0)
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: fileCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: (window.currentSection === "stream" && (window.streamNavIndex === 2 || window.streamNavIndex === 3)) ? window.themeAccent : window.surfaceBorder

                                ColumnLayout {
                                    id: fileCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    PlainText {
                                        text: window.t("stream.fileTitle")
                                        color: window.themeForeground
                                        font.pixelSize: 13; font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TextField {
                                            id: streamFileInput
                                            Layout.fillWidth: true
                                            placeholderText: window.t("stream.filePlaceholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: (streamFileInput.activeFocus || (window.currentSection === "stream" && window.streamNavIndex === 2)) ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: { window.streamLocalFile(text); window.refocusSurface() }
                                        }

                                        RemoteButton {
                                            iconText: "󰐊"; labelText: window.t("stream.streamFile")
                                            featureSupported: window.isFeatureSupported("StreamFile")
                                            implicitHeight: 34; iconSize: 14; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.streamLocalFile(streamFileInput.text); window.refocusSurface() }
                                        }

                                        RemoteButton {
                                            iconText: "󰓛"; labelText: window.t("stream.close")
                                            highlighted: window.currentSection === "stream" && window.streamNavIndex === 3
                                            implicitHeight: 34; iconSize: 14; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeWarning; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: { window.closeStream(); window.refocusSurface() }
                                        }
                                    }
                                }
                            }

                            Item { height: 12 }
                        }
                    }

                    // =====================================================
                    // TAB 3: DEVICES, PAIRING WIZARD & FEATURE MATRIX
                    // =====================================================
                    ScrollView {
                        id: devicesScroll
                        focusPolicy: Qt.NoFocus
                        clip: true
                        contentWidth: availableWidth

                        ColumnLayout {
                            width: parent.width - 28
                            x: 14
                            y: 14
                            spacing: 12

                            PlainText {
                                Layout.fillWidth: true
                                text: window.t("nav.devicesHint")
                                color: Qt.alpha(window.themeForeground, 0.62)
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }

                            // Saved & Manual Hosts
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: hostsCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.surfaceBorder

                                ColumnLayout {
                                    id: hostsCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        PlainText {
                                            text: window.t("devices.manualTitle")
                                            color: window.themeForeground
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        RemoteButton {
                                            iconText: "󰍉"
                                            labelText: window.scanning ? window.t("status.scanning") : window.t("action.scan")
                                            implicitHeight: 28; iconSize: 13; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.scanDevices()
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        TextField {
                                            id: manualHostInput
                                            Layout.fillWidth: true
                                            placeholderText: window.t("devices.hostPlaceholder")
                                            color: window.themeForeground
                                            placeholderTextColor: window.themeMuted
                                            font.pixelSize: 12
                                            background: Rectangle {
                                                radius: 6; color: window.surfaceRaised
                                                border.color: manualHostInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                            }
                                            Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                            onAccepted: {
                                                window.connectToAddress(text)
                                                text = ""
                                                window.refocusSurface()
                                            }
                                        }

                                        RemoteButton {
                                            labelText: window.t("devices.addConnect")
                                            emphasized: true
                                            implicitHeight: 32; labelSize: 11
                                            fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                            onTriggered: {
                                                window.connectToAddress(manualHostInput.text)
                                                manualHostInput.text = ""
                                            }
                                        }
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Repeater {
                                            model: window.savedHosts
                                            Rectangle {
                                                required property string modelData
                                                required property int index
                                                readonly property bool navSelected: window.currentSection === "devices" && window.devicesNavIndex === index
                                                radius: 6
                                                color: (window.deviceAddress === modelData || navSelected) ? Qt.alpha(window.themeAccent, navSelected ? 0.30 : 0.22) : window.surfaceRaised
                                                border.width: navSelected ? 2 : 1
                                                border.color: (window.deviceAddress === modelData || navSelected) ? window.themeAccent : window.surfaceBorder
                                                implicitWidth: chipRow.implicitWidth + 14
                                                implicitHeight: 26

                                                Row {
                                                    id: chipRow
                                                    anchors.centerIn: parent
                                                    spacing: 6

                                                    PlainText {
                                                        text: modelData
                                                        color: window.deviceAddress === modelData ? window.themeAccent : window.themeForeground
                                                        font.pixelSize: 11
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: window.connectToAddress(modelData)
                                                        }
                                                    }

                                                    PlainText {
                                                        text: "×"
                                                        color: window.themeMuted
                                                        font.pixelSize: 12
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: window.removeSavedHost(modelData)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Discovered Devices List
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: discCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.surfaceBorder

                                ColumnLayout {
                                    id: discCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        PlainText {
                                            text: "Discovered Devices"
                                            color: window.themeForeground
                                            font.pixelSize: 13; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        Repeater {
                                            model: [
                                                { id: "all", label: "All (" + window.discoveredDevices.length + ")" },
                                                { id: "apple_tv", label: "󰠹 Apple TV (" + window.onlineAppleTvs.length + ")" },
                                                { id: "homepod", label: "󰓃 HomePod (" + window.onlineHomePods.length + ")" },
                                                { id: "other", label: "󰌢 Other (" + window.onlineOtherAirPlay.length + ")" }
                                            ]
                                            RemoteButton {
                                                required property var modelData
                                                labelText: modelData.label
                                                active: window.deviceCategoryFilter === modelData.id
                                                implicitHeight: 24; labelSize: 10
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: { window.deviceCategoryFilter = modelData.id; window.devicesNavIndex = 0; window.refocusSurface() }
                                            }
                                        }
                                    }

                                    PlainText {
                                        Layout.fillWidth: true
                                        visible: window.visibleDiscoveredDevices.length === 0
                                        text: window.t("devices.empty")
                                        color: window.themeMuted
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                    }

                                    Repeater {
                                        model: window.visibleDiscoveredDevices
                                        Rectangle {
                                            required property var modelData
                                            required property int index
                                            readonly property int navOffset: window.savedHosts.length + index
                                            readonly property bool navSelected: window.currentSection === "devices" && window.devicesNavIndex === navOffset
                                            readonly property color catColor: window.deviceCategoryColor(modelData.category)
                                            Layout.fillWidth: true
                                            implicitHeight: devCardRow.implicitHeight + 14
                                            radius: 8
                                            color: navSelected ? Qt.alpha(window.themeAccent, 0.16) : window.surfaceRaised
                                            border.width: navSelected ? 2 : 1
                                            border.color: (navSelected || (window.connected && window.deviceAddress === modelData.address)) ? window.themeAccent : window.surfaceBorder

                                            RowLayout {
                                                id: devCardRow
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 10

                                                // Distinct Device-Type Icon Tile
                                                Rectangle {
                                                    Layout.preferredWidth: 36
                                                    Layout.preferredHeight: 36
                                                    radius: 8
                                                    color: Qt.alpha(catColor, 0.16)
                                                    border.color: Qt.alpha(catColor, 0.45)
                                                    border.width: 1
                                                    PlainText {
                                                        anchors.centerIn: parent
                                                        text: window.deviceCategoryIcon(modelData.category)
                                                        color: catColor
                                                        font.pixelSize: 18
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 3

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 6

                                                        PlainText {
                                                            text: String(modelData.name || "Apple TV") + "  ·  " + String(modelData.address || "")
                                                            color: window.themeForeground
                                                            font.pixelSize: 12; font.bold: true
                                                        }

                                                        Rectangle {
                                                            radius: 4
                                                            color: Qt.alpha(catColor, 0.18)
                                                            border.color: Qt.alpha(catColor, 0.5)
                                                            implicitWidth: cardTypeLbl.implicitWidth + 10
                                                            implicitHeight: cardTypeLbl.implicitHeight + 4
                                                            PlainText {
                                                                id: cardTypeLbl
                                                                anchors.centerIn: parent
                                                                text: String(modelData.type_label || window.deviceCategoryLabel(modelData.category))
                                                                    + (modelData.short_gen && modelData.short_gen !== modelData.type_label ? (" · " + String(modelData.short_gen)) : "")
                                                                color: catColor
                                                                font.pixelSize: 9; font.bold: true
                                                            }
                                                        }
                                                    }
                                                    PlainText {
                                                        Layout.fillWidth: true
                                                        text: (modelData.specs && modelData.specs.summary ? modelData.specs.summary : (modelData.model_str || modelData.model || ""))
                                                            + (modelData.mac ? (" · " + modelData.mac) : "")
                                                        color: Qt.alpha(window.themeForeground, 0.72)
                                                        font.pixelSize: 10
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 4
                                                        Repeater {
                                                            model: modelData.services || []
                                                            Rectangle {
                                                                required property var modelData
                                                                radius: 3
                                                                color: Qt.alpha(modelData.paired ? window.themeAccent : window.themeMuted, 0.18)
                                                                implicitWidth: svcLbl.implicitWidth + 8
                                                                implicitHeight: svcLbl.implicitHeight + 3
                                                                PlainText {
                                                                    id: svcLbl
                                                                    anchors.centerIn: parent
                                                                    text: String(modelData.protocol || "") + (modelData.paired ? " ✓" : "")
                                                                    color: modelData.paired ? window.themeAccent : window.themeMuted
                                                                    font.pixelSize: 9
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                RemoteButton {
                                                    labelText: (window.connected && window.deviceAddress === modelData.address)
                                                        ? window.t("status.connected") : window.t("action.connect")
                                                    active: window.connected && window.deviceAddress === modelData.address
                                                    implicitHeight: 30; labelSize: 11
                                                    fillColor: window.surfaceBase; hoverColor: window.surfaceHover
                                                    accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                    onTriggered: window.connectToAddress(modelData.address, modelData.identifier)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Interactive Pairing Wizard
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: pairCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.pairingActive ? window.themeAccent : window.surfaceBorder

                                ColumnLayout {
                                    id: pairCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    PlainText {
                                        text: window.t("devices.pairTitle")
                                        color: window.themeForeground
                                        font.pixelSize: 13; font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        PlainText { text: window.t("devices.pairProtocol") + ":"; color: window.themeMuted; font.pixelSize: 11 }
                                        Repeater {
                                            model: ["Companion", "AirPlay", "DMAP", "MRP", "RAOP"]
                                            RemoteButton {
                                                required property string modelData
                                                labelText: modelData
                                                active: window.pairingProtocol === modelData
                                                implicitHeight: 26; labelSize: 10
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: window.pairingProtocol = modelData
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        RemoteButton {
                                            visible: !window.pairingActive
                                            iconText: "󰌷"; labelText: window.t("devices.pairStart")
                                            implicitHeight: 28; iconSize: 13; labelSize: 11
                                            fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                            accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                            onTriggered: window.startPairing(window.deviceAddress || prefs.lastAddress, window.pairingProtocol)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        visible: window.pairingActive
                                        spacing: 8

                                        PlainText {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            text: window.pairingDeviceProvidesPin
                                                ? window.t("devices.pairDevicePinPrompt").arg(window.pairingDeviceName).arg(window.pairingProtocol)
                                                : window.t("devices.pairHostPinPrompt").arg(window.pairingDeviceName).arg(window.pairingGeneratedPin)
                                            color: window.themeAccent
                                            font.pixelSize: 12
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            TextField {
                                                id: pairPinInput
                                                Layout.preferredWidth: 160
                                                visible: window.pairingDeviceProvidesPin
                                                placeholderText: window.t("devices.pairPinPlaceholder")
                                                color: window.themeForeground
                                                placeholderTextColor: window.themeMuted
                                                font.pixelSize: 13
                                                background: Rectangle {
                                                    radius: 6; color: window.surfaceRaised
                                                    border.color: pairPinInput.activeFocus ? window.themeAccent : window.surfaceBorder
                                                }
                                                Keys.onEscapePressed: function(event) { window.refocusSurface(); event.accepted = true }
                                                onAccepted: {
                                                    window.finishPairing(text)
                                                    text = ""
                                                    window.refocusSurface()
                                                }
                                            }

                                            RemoteButton {
                                                iconText: "󰄬"; labelText: window.t("devices.pairFinish")
                                                emphasized: true
                                                implicitHeight: 32; iconSize: 13; labelSize: 11
                                                fillColor: window.themeAccent; hoverColor: window.surfaceHover
                                                accentColor: window.themeAccent; textColor: window.themeForeground; borderColor: window.themeAccent
                                                onTriggered: {
                                                    window.finishPairing(pairPinInput.text)
                                                    pairPinInput.text = ""
                                                }
                                            }

                                            RemoteButton {
                                                iconText: "󰅖"; labelText: window.t("devices.pairCancel")
                                                implicitHeight: 32; iconSize: 13; labelSize: 11
                                                fillColor: window.surfaceRaised; hoverColor: window.surfaceHover
                                                accentColor: window.themeUrgent; textColor: window.themeForeground; borderColor: window.surfaceBorder
                                                onTriggered: {
                                                    pairPinInput.text = ""
                                                    window.cancelPairing()
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Device Info & Feature Matrix
                            Rectangle {
                                Layout.fillWidth: true
                                visible: window.connected && window.activeDevice !== null
                                implicitHeight: infoCol.implicitHeight + 20
                                radius: 10
                                color: window.surfaceBase
                                border.color: window.surfaceBorder

                                ColumnLayout {
                                    id: infoCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    PlainText {
                                        text: window.t("devices.infoTitle")
                                        color: window.themeForeground
                                        font.pixelSize: 13; font.bold: true
                                    }

                                    PlainText {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: {
                                            var d = window.activeDevice || {}
                                            return (d.name || "") + " · " + (d.model_str || d.model || "")
                                                + (d.raw_model ? (" (" + d.raw_model + ")") : "")
                                                + " · " + (d.os || "") + " " + (d.version || "")
                                                + (d.mac ? (" · MAC " + d.mac) : "")
                                                + (window.pyatvVersion ? (" · pyatv " + window.pyatvVersion) : "")
                                        }
                                        color: window.themeMuted
                                        font.pixelSize: 11
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Repeater {
                                            model: window.featureEntries()
                                            Rectangle {
                                                required property var modelData
                                                radius: 4
                                                property color chipColor: {
                                                    if (modelData.state === "Available") return window.themeAccent
                                                    if (modelData.state === "Unknown") return window.themeWarning
                                                    if (modelData.state === "Unavailable") return window.themeMuted
                                                    return Qt.alpha(window.themeMuted, 0.5)
                                                }
                                                color: Qt.alpha(chipColor, 0.14)
                                                border.color: Qt.alpha(chipColor, 0.35)
                                                implicitWidth: featLbl.implicitWidth + 10
                                                implicitHeight: featLbl.implicitHeight + 4
                                                opacity: modelData.state === "Unsupported" ? 0.5 : 1.0

                                                PlainText {
                                                    id: featLbl
                                                    anchors.centerIn: parent
                                                    text: modelData.name + ": " + modelData.state
                                                    color: parent.chipColor
                                                    font.pixelSize: 9
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Item { height: 12 }
                        }
                    }

                    // =====================================================
                    // TAB 4: DEVICE INFO (FULL HARDWARE / SOFTWARE / NETWORK)
                    // =====================================================
                    DeviceInfoPanel {
                        id: deviceInfoPanel
                        activeDevice: window.activeDevice
                        connected: window.connected
                        pyatvVersion: window.pyatvVersion
                        featuresMap: window.featuresMap
                        themeBackground: window.themeBackground
                        themeForeground: window.themeForeground
                        themeAccent: window.themeAccent
                        themeWarning: window.themeWarning
                        themeUrgent: window.themeUrgent
                        themeMuted: window.themeMuted
                        surfaceBase: window.surfaceBase
                        surfaceRaised: window.surfaceRaised
                        surfaceHover: window.surfaceHover
                        surfaceBorder: window.surfaceBorder
                        onRefreshRequested: window.refreshDevice()
                        onOpenDevicesRequested: window.selectSection("devices")
                        onRefocusRequested: window.refocusSurface()
                    }

                    // =====================================================
                    // TAB 5: CONFIG (APPLE ID ASSISTANT & DEVICE SPECS)
                    // =====================================================
                    ConfigPanel {
                        id: configPanel
                        activeDevice: window.activeDevice
                        connected: window.connected
                        pyatvVersion: window.pyatvVersion
                        keyboardFocus: window.keyboardFocus
                        accountsList: window.accountsList
                        featuresMap: window.featuresMap
                        pairingActive: window.pairingActive
                        pairingProtocol: window.pairingProtocol
                        pairingDeviceName: window.pairingDeviceName
                        pairingDeviceProvidesPin: window.pairingDeviceProvidesPin
                        pairingGeneratedPin: window.pairingGeneratedPin
                        themeBackground: window.themeBackground
                        themeForeground: window.themeForeground
                        themeAccent: window.themeAccent
                        themeWarning: window.themeWarning
                        themeUrgent: window.themeUrgent
                        themeMuted: window.themeMuted
                        surfaceBase: window.surfaceBase
                        surfaceRaised: window.surfaceRaised
                        surfaceHover: window.surfaceHover
                        surfaceBorder: window.surfaceBorder
                        onSendRemoteRequested: function(action) { window.sendRemoteAction(action, "SingleTap") }
                        onSendKeyboardRequested: function(op, text) { window.sendKeyboardOp(op, text) }
                        onLaunchAppRequested: function(target) { window.launchApp(target) }
                        onLoadAccountsRequested: window.loadAccounts()
                        onSwitchAccountRequested: function(accountId) { window.switchAccount(accountId) }
                        onStartPairingRequested: function(protocol) { window.startPairing(window.deviceAddress || prefs.lastAddress, protocol) }
                        onFinishPairingRequested: function(pin) { window.finishPairing(pin) }
                        onCancelPairingRequested: window.cancelPairing()
                        onOpenControlsRequested: function(subTab) { window.selectSection(subTab) }
                        onForgetDeviceRequested: window.forgetSelectedDevice()
                        onResetPluginDefaultsRequested: window.resetPluginDefaults()
                        onRefocusRequested: window.refocusSurface()
                    }

                    // =====================================================
                    // TAB 6: ABOUT (REPO, AUTHOR, DEPENDENCIES, COMMITS)
                    // =====================================================
                    AboutPanel {
                        id: aboutPanel
                        aboutData: window.aboutData
                        loadingAbout: window.loadingAbout
                        themeBackground: window.themeBackground
                        themeForeground: window.themeForeground
                        themeAccent: window.themeAccent
                        themeWarning: window.themeWarning
                        themeUrgent: window.themeUrgent
                        themeMuted: window.themeMuted
                        surfaceBase: window.surfaceBase
                        surfaceRaised: window.surfaceRaised
                        surfaceHover: window.surfaceHover
                        surfaceBorder: window.surfaceBorder
                        onRefreshRequested: window.loadAboutInfo()
                    }

                    // =====================================================
                    // TAB 7: README (LIVE RENDERED DOCUMENTATION)
                    // =====================================================
                    ReadmePanel {
                        id: readmePanel
                        readmeData: window.readmeData
                        loadingReadme: window.loadingReadme
                        themeBackground: window.themeBackground
                        themeForeground: window.themeForeground
                        themeAccent: window.themeAccent
                        themeWarning: window.themeWarning
                        themeUrgent: window.themeUrgent
                        themeMuted: window.themeMuted
                        surfaceBase: window.surfaceBase
                        surfaceRaised: window.surfaceRaised
                        surfaceHover: window.surfaceHover
                        surfaceBorder: window.surfaceBorder
                        onRefreshRequested: window.loadReadmeInfo()
                        onRefocusRequested: window.refocusSurface()
                    }
                }
            }
        }
    }
    }
}

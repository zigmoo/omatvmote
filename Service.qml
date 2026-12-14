import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "ui" as TvMoteUi
import "BarServiceBridge.js" as BarServiceBridge

Scope {
    id: root
    property var shell: null
    readonly property bool opened: panel.visible
    readonly property bool connected: panel.connected
    readonly property string deviceName: panel.deviceName
    readonly property string deviceState: panel.deviceState
    readonly property string nowPlayingTitle: panel.nowPlayingTitle

    function open() { panel.openPalette() }
    function close() { panel.closePalette() }
    function toggle() { opened ? close() : open() }
    function openTab(tabName) { panel.openSection(tabName) }
    function sendRemote(action) { panel.sendRemoteAction(action, "SingleTap") }

    property var bridgePublication: null
    Component.onCompleted: bridgePublication = BarServiceBridge.publish(widgetControls)
    Component.onDestruction: BarServiceBridge.clear(bridgePublication)

    QtObject {
        id: widgetControls
        readonly property bool opened: root.opened
        readonly property bool connected: root.connected
        readonly property string deviceName: root.deviceName
        readonly property string deviceState: root.deviceState
        readonly property string nowPlayingTitle: root.nowPlayingTitle
        function open() { root.open() }
        function close() { root.close() }
        function toggle() { root.toggle() }
        function openTab(tabName) { root.openTab(tabName) }
        function sendRemote(action) { root.sendRemote(action) }
    }

    IpcHandler {
        target: "moo.omatvmote"
        function open(): void { root.open() }
        function close(): void { root.close() }
        function toggle(): void { root.toggle() }
        function tab(name: string): void { root.openTab(name) }
        function connect(host: string): void { panel.connectToAddress(host) }
        function disconnect(): void { panel.disconnectDevice() }
        function refresh(): void { panel.refreshDevice() }
        function scan(): void { panel.scanDevices() }
        function send(action: string): void { panel.sendRemoteAction(action, "SingleTap") }
        function sendAction(action: string, mode: string): void {
            panel.sendRemoteAction(action, mode && mode.length > 0 ? mode : "SingleTap")
        }
        function volume(level: string): void { panel.setVolumeLevel(Number(level)) }
        function power(op: string): void { panel.sendPower(op) }
        function typeText(text: string): void { panel.sendKeyboardOp("set", text) }
        function submitText(text: string): void { panel.sendKeyboardOp("submit", text) }
        function clearText(): void { panel.sendKeyboardOp("clear", "") }
        function launchApp(target: string): void { panel.launchApp(target) }
        function playUrl(url: string): void { panel.streamUrl(url, 0) }
        function streamFile(path: string): void { panel.streamLocalFile(path) }
        function closeStream(): void { panel.closeStream() }
        function castPortal(): void { panel.startCast("portal", "Hyprland Window (Portal)") }
        function castTarget(target: string, label: string): void { panel.startCast(target, label || target) }
        function stopCast(): void { panel.stopCast() }
        function toggleInlinePreview(): void {
            if (panel.castActive) panel.castInlinePreviewOpen = !panel.castInlinePreviewOpen
        }
        function setInlinePreview(mode: string): void {
            var m = String(mode || "").trim().toLowerCase()
            panel.castInlinePreviewOpen = (m === "1" || m === "true" || m === "on" || m === "open") && panel.castActive
        }
        function uxState(): string { return panel.buildUxStateJson() }
        function castSources(): string {
            return JSON.stringify({
                lanIp: panel.castLanIp,
                port: panel.castPort,
                ufwCommand: panel.castUfwCommand,
                active: panel.castActive,
                sourceType: panel.castSourceType,
                sourceName: panel.castSourceName,
                resolution: panel.castResolution,
                streamUrl: panel.castStreamUrl,
                previewUrl: panel.castPreviewUrl,
                snapshotUrl: panel.castSnapshotUrl,
                inlinePreviewOpen: panel.castInlinePreviewOpen,
                httpHits: panel.castHttpHits,
                sources: panel.castSources
            })
        }

        function help(): string {
            return JSON.stringify({
                plugin: "moo.omatvmote",
                ipcPrefix: "omarchy-shell moo.omatvmote",
                commands: [
                    { name: "help", args: [], returns: "json", summary: "List all IPC commands and schemas" },
                    { name: "status", args: [], returns: "json", summary: "Live window, connection, remote profile, pairing, playback, and keyboard status" },
                    { name: "uxState", args: [], returns: "json", summary: "Complete diagnostic UX state JSON snapshot (matching the titlebar State copy button)" },
                    { name: "devices", args: [], returns: "json", summary: "List discovered LAN Apple TV, HomePod, Mac, and AirPlay devices" },
                    { name: "deviceInfo", args: [], returns: "json", summary: "Full hardware/software telemetry and feature matrix for the active device" },
                    { name: "open", args: [], returns: "void", summary: "Show the floating OmaTVMote remote window" },
                    { name: "close", args: [], returns: "void", summary: "Hide the floating window" },
                    { name: "toggle", args: [], returns: "void", summary: "Toggle window visibility" },
                    { name: "tab", args: ["remote|apps|stream|devices|info|config|about|readme"], returns: "void", summary: "Open and switch to a tab/subtab" },
                    { name: "scan", args: [], returns: "void", summary: "Trigger Avahi + pyatv LAN discovery" },
                    { name: "refresh", args: [], returns: "void", summary: "Full refresh of the active connected device (name, telemetry, state, apps/accounts) and LAN device list" },
                    { name: "connect", args: ["<ip-or-host>"], returns: "void", summary: "Connect to an Apple TV or AirPlay device" },
                    { name: "disconnect", args: [], returns: "void", summary: "Disconnect from the current device" },
                    { name: "send", args: ["<action>"], returns: "void", summary: "Send SingleTap remote action (up, down, left, right, select, menu, top_menu, home, home_hold, control_center, play_pause, play, pause, stop, next, previous, skip_backward, skip_forward, guide, screensaver, channel_up, channel_down)" },
                    { name: "sendAction", args: ["<action>", "SingleTap|DoubleTap|Hold"], returns: "void", summary: "Send remote action with explicit press mode" },
                    { name: "volume", args: ["<0-100>"], returns: "void", summary: "Set absolute volume percentage (0 = mute)" },
                    { name: "power", args: ["turn_on|turn_off"], returns: "void", summary: "Wake or sleep the Apple TV (requires tvOS Companion pairing)" },
                    { name: "typeText", args: ["<text>"], returns: "void", summary: "Set text in the active Apple TV text field (Companion RTI or Gen 3 experimental DMAP)" },
                    { name: "submitText", args: ["<text>"], returns: "void", summary: "Set text and submit (Enter/Select) on the Apple TV" },
                    { name: "clearText", args: [], returns: "void", summary: "Clear the active Apple TV text field" },
                    { name: "launchApp", args: ["<bundle-id-or-url>"], returns: "void", summary: "Launch a tvOS app (e.g. com.google.ios.youtube) or deep-link URL" },
                    { name: "playUrl", args: ["<http(s)-url>"], returns: "void", summary: "Stream an HTTP/HTTPS media URL via AirPlay" },
                    { name: "streamFile", args: ["<local-path>"], returns: "void", summary: "Stream a local audio/video file via AirPlay" },
                    { name: "closeStream", args: [], returns: "void", summary: "Close the active AirPlay stream" },
                    { name: "castSources", args: [], returns: "json", summary: "List Hyprland windows/monitors and local HLS cast state" },
                    { name: "castPortal", args: [], returns: "void", summary: "Cast a Hyprland window via native portal picker (AirPlay HLS)" },
                    { name: "castTarget", args: ["<portal|monitor|WxH+X+Y>", "[label]"], returns: "void", summary: "Cast a specific Hyprland monitor or window region via AirPlay HLS" },
                    { name: "toggleInlinePreview", args: [], returns: "void", summary: "Toggle the inline AirPlay HLS preview panel inside the Cast section" },
                    { name: "setInlinePreview", args: ["on|off"], returns: "void", summary: "Explicitly show or hide the inline AirPlay HLS preview panel" },
                    { name: "stopCast", args: [], returns: "void", summary: "Stop active Hyprland AirPlay HLS cast and clean up segments" }
                ],
                headlessFallback: "$HOME/dil/plugins/omatvmote/bin/omatvmote_python.sh --once '{\"cmd\":\"scan\"}'"
            })
        }

        function devices(): string {
            var list = (panel.discoveredDevices || []).map(function(d) {
                var protos = []
                var pairedProtos = []
                if (d && d.services) {
                    for (var i = 0; i < d.services.length; i++) {
                        var s = d.services[i]
                        if (s && s.protocol) {
                            protos.push(String(s.protocol))
                            if (s.paired) pairedProtos.push(String(s.protocol))
                        }
                    }
                }
                return {
                    name: d.name || "",
                    address: d.address || "",
                    category: d.category || "airplay",
                    typeLabel: d.type_label || "",
                    generation: d.short_gen || d.model_str || "",
                    rawModel: d.raw_model || "",
                    os: d.specs ? (d.specs.os_label || "") : (d.os || ""),
                    mac: d.mac || "",
                    protocols: protos,
                    pairedProtocols: pairedProtos
                }
            })
            return JSON.stringify({
                count: list.length,
                activeAddress: panel.deviceAddress,
                devices: list
            })
        }

        function deviceInfo(): string {
            return JSON.stringify({
                capturedAt: new Date().toISOString(),
                pyatvVersion: panel.pyatvVersion,
                connected: panel.connected,
                remoteProfile: panel.remoteProfile,
                companionPaired: panel.companionPaired,
                airPlayPaired: panel.airPlayPaired,
                castActive: panel.castActive,
                castStreamUrl: panel.castStreamUrl,
                device: panel.activeDevice,
                features: panel.featuresMap
            })
        }

        function status(): string {
            return JSON.stringify({
                plugin: "moo.omatvmote",
                opened: root.opened,
                collapsed: panel.collapsed,
                topTab: panel.topTab,
                section: panel.currentSection,
                connected: panel.connected,
                connecting: panel.connecting,
                deviceName: panel.deviceName,
                deviceAddress: panel.deviceAddress,
                deviceModel: panel.deviceModel,
                deviceGeneration: panel.deviceGeneration,
                deviceSpecs: panel.deviceSpecsSummary,
                remoteProfile: panel.remoteProfile,
                companionPaired: panel.companionPaired,
                airPlayPaired: panel.airPlayPaired,
                castActive: panel.castActive,
                castStreamUrl: panel.castStreamUrl,
                onlineAppleTvs: panel.onlineAppleTvs.map(function(d) {
                    return { name: d.name, address: d.address, generation: d.short_gen, os: d.specs ? d.specs.os_label : "" }
                }),
                discoveredCount: panel.discoveredDevices.length,
                deviceState: panel.deviceState,
                nowPlayingTitle: panel.nowPlayingTitle,
                volume: panel.volumePercent,
                powerState: panel.powerState,
                keyboardFocus: panel.keyboardFocus,
                keyboardTransport: panel.keyboardTransport,
                liveTypeOpen: panel.liveTypeOpen,
                pyatvVersion: panel.pyatvVersion,
                error: panel.errorMessage
            })
        }
    }

    TvMoteUi.OmaTvMoteWindow {
        id: panel
        themeBackground: Commons.Color.background
        themeForeground: Commons.Color.foreground
        themeAccent: Commons.Color.accent
        themeWarning: Commons.Color.warning
        themeUrgent: Commons.Color.urgent
        themeMuted: Commons.Color.muted
    }
}

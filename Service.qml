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
        function scan(): void { panel.scanDevices() }
        function send(action: string): void { panel.sendRemoteAction(action, "SingleTap") }
        function volume(level: string): void { panel.setVolumeLevel(Number(level)) }
        function power(op: string): void { panel.sendPower(op) }
        function playUrl(url: string): void { panel.streamUrl(url, 0) }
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

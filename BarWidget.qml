import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BarServiceBridge.js" as BarServiceBridge

BarWidget {
    id: root
    moduleName: "moo.omatvmote"
    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    property var bridgeController: null
    property var unsubscribeBridge: null

    // Preview override properties for `omarchy agent look plugin --set ...`
    property bool previewConnected: false
    property string previewDevice: ""
    property string previewState: ""
    property string previewTitle: ""

    readonly property var controller: {
        var api = bar ? bar.shell : null
        var direct = api && typeof api.serviceFor === "function" ? api.serviceFor(moduleName) : null
        return direct || bridgeController
    }
    readonly property bool opened: controller ? controller.opened : false
    readonly property bool connected: previewConnected || (controller ? controller.connected : false)
    readonly property string deviceName: previewDevice.length > 0 ? previewDevice : (controller ? controller.deviceName : "")
    readonly property string deviceState: previewState.length > 0 ? previewState : (controller ? controller.deviceState : "Idle")
    readonly property string nowPlayingTitle: previewTitle.length > 0 ? previewTitle : (controller ? controller.nowPlayingTitle : "")

    Commons.Translations {
        id: strings
        directory: Qt.resolvedUrl("i18n")
    }

    function plain(value) {
        return String(value === undefined || value === null ? "" : value).replace(/[<>&]/g, "")
    }

    function open() { if (controller) controller.open() }
    function close() { if (controller) controller.close() }
    function toggle() { if (controller) controller.toggle() }
    function closeForPopoutSwitch() {}

    readonly property string iconGlyph: {
        if (!connected) return "󰻅"
        if (deviceState === "Playing") return "󰻏"
        if (deviceState === "Paused") return "󰾉"
        return "󰻅"
    }

    readonly property string computedTooltip: {
        if (!controller && !previewConnected && previewDevice.length === 0)
            return plain(strings.t("tooltip.ready"))
        if (!connected)
            return plain(strings.t("tooltip.disconnected"))
        var dev = plain(deviceName || strings.t("device.defaultName"))
        var title = plain(nowPlayingTitle)
        if (title.length > 0)
            return plain(strings.t("tooltip.playing").arg(dev).arg(title))
        return plain(strings.t("tooltip.connected").arg(dev).arg(plain(deviceState)))
    }

    Component.onCompleted: unsubscribeBridge = BarServiceBridge.subscribe(function(api) {
        root.bridgeController = api
    })
    Component.onDestruction: {
        if (unsubscribeBridge) unsubscribeBridge()
    }

    BarIconButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        text: root.iconGlyph
        active: root.opened || (root.connected && root.deviceState === "Playing")
        tooltipText: root.computedTooltip
        onPressed: function(mouseButton) {
            if (mouseButton === Qt.RightButton) {
                if (root.controller) {
                    if (root.connected) root.controller.sendRemote("play_pause")
                    else root.controller.open()
                }
            } else {
                root.toggle()
            }
        }
    }
}

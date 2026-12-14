import QtQuick
import Quickshell

Scope {
    id: root
    property var shell: null
    property var service: null
    property bool openRequested: false
    property string pendingTab: ""
    readonly property var controller: service || (shell && typeof shell.serviceFor === "function" ? shell.serviceFor("moo.omatvmote") : null)
    readonly property bool opened: controller ? controller.opened : false

    function open(payloadJson) {
        var tab = ""
        if (typeof payloadJson === "string" && payloadJson.length > 0) {
            try {
                var parsed = JSON.parse(payloadJson)
                if (parsed && typeof parsed.tab === "string") tab = parsed.tab
            } catch (e) {}
        } else if (payloadJson && typeof payloadJson === "object" && typeof payloadJson.tab === "string") {
            tab = payloadJson.tab
        }
        pendingTab = tab
        openRequested = true
        openWhenReady()
    }

    function openWhenReady() {
        if (!openRequested || !controller) return
        var tab = pendingTab
        openRequested = false
        pendingTab = ""
        if (tab) controller.openTab(tab)
        else controller.open()
    }

    function close() {
        openRequested = false
        pendingTab = ""
        if (controller) controller.close()
    }

    function toggle() {
        if (opened) close()
        else open("{}")
    }

    onControllerChanged: openWhenReady()
}

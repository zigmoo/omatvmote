import QtQuick
import Quickshell
import qs.Commons
import qs.Ui as Ui

// Standardized click-to-copy button matching Revelator's CopyButton / useCopy(1500)
// and Omarchy plugins' Quickshell.clipboardText + PanelToolTip conventions.
Rectangle {
    id: btn

    property string textToCopy: ""
    property var textProvider: null
    property string labelText: ""
    property string copiedLabelText: "Copied!"
    property string failedLabelText: "Copy failed"
    property string tooltipText: "Copy"
    property var feedbackKey: ""
    property string copyState: "idle" // "idle" | "copied" | "failed"
    readonly property bool copied: copyState === "copied"
    readonly property bool failed: copyState === "failed"
    property int resetMs: 1500

    property color fillColor: "transparent"
    property color hoverColor: "#313b4d"
    property color accentColor: "#93c5aa"
    property color successColor: "#22c55e"
    property color failedColor: "#dc2626"
    property color textColor: "#9ca3af"
    property color borderColor: "transparent"
    property int iconSize: 13
    property int labelSize: 11

    signal copiedDone()
    signal copyFailed(string reason)

    readonly property bool hasPayload: (typeof textProvider === "function") || String(textToCopy || "").length > 0
    readonly property string effectiveTooltip: {
        if (copyState === "copied") return btn.copiedLabelText
        if (copyState === "failed") return btn.failedLabelText
        return btn.tooltipText
    }

    Accessible.role: Accessible.Button
    Accessible.name: {
        if (copyState === "copied") return "Copied: " + btn.tooltipText
        if (copyState === "failed") return "Could not copy: " + btn.tooltipText
        return btn.tooltipText
    }

    implicitHeight: labelText.length > 0 ? 30 : 22
    implicitWidth: labelText.length > 0 ? Math.max(76, contentRow.implicitWidth + 16) : 22
    radius: labelText.length > 0 ? 8 : Style.cornerRadius
    opacity: hasPayload ? 1.0 : 0.45

    color: {
        if (btn.copied) return Qt.alpha(btn.successColor, 0.16)
        if (btn.failed) return Qt.alpha(btn.failedColor, 0.16)
        if (mouseArea.pressed && btn.hasPayload) return Qt.lighter(btn.hoverColor, 1.12)
        if (mouseArea.containsMouse && btn.hasPayload) return btn.hoverColor
        return btn.fillColor
    }
    border.width: (btn.copied || btn.failed || btn.borderColor !== "transparent" || (mouseArea.containsMouse && btn.hasPayload)) ? 1 : 0
    border.color: {
        if (btn.copied) return btn.successColor
        if (btn.failed) return btn.failedColor
        if (mouseArea.containsMouse && btn.hasPayload) return Qt.alpha(btn.accentColor, 0.55)
        return btn.borderColor
    }

    Behavior on color {
        ColorAnimation { duration: Style.duration(120) }
    }

    onFeedbackKeyChanged: resetState()
    onTextToCopyChanged: resetState()

    function resetState() {
        resetTimer.stop()
        btn.copyState = "idle"
    }

    function triggerCopy() {
        var payload = ""
        try {
            payload = (typeof btn.textProvider === "function")
                ? String(btn.textProvider() || "")
                : String(btn.textToCopy || "")
        } catch (err) {
            btn.copyState = "failed"
            resetTimer.restart()
            btn.copyFailed(String(err || "Payload provider failed"))
            return
        }
        if (payload.length === 0) return
        try {
            Quickshell.clipboardText = payload
            btn.copyState = "copied"
            confirmAnim.restart()
            resetTimer.restart()
            btn.copiedDone()
        } catch (err) {
            btn.copyState = "failed"
            resetTimer.restart()
            btn.copyFailed(String(err || "Clipboard copy failed"))
        }
    }

    Timer {
        id: resetTimer
        interval: btn.resetMs
        onTriggered: btn.copyState = "idle"
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: (btn.labelText.length > 0) ? 6 : 0

        PlainText {
            id: glyphText
            text: btn.copied ? "󰄬" : (btn.failed ? "󰀪" : "󰆏")
            font.pixelSize: btn.iconSize
            color: {
                if (btn.copied) return btn.successColor
                if (btn.failed) return btn.failedColor
                if (mouseArea.containsMouse && btn.hasPayload) return btn.accentColor
                return btn.textColor
            }
            anchors.verticalCenter: parent.verticalCenter
            transformOrigin: Item.Center

            ParallelAnimation {
                id: confirmAnim
                NumberAnimation {
                    target: glyphText
                    property: "scale"
                    from: 0.7
                    to: 1.0
                    duration: Style.duration(150)
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: glyphText
                    property: "opacity"
                    from: 0.3
                    to: 1.0
                    duration: Style.duration(150)
                    easing.type: Easing.OutCubic
                }
            }
        }

        PlainText {
            visible: btn.labelText.length > 0
            text: btn.copied ? btn.copiedLabelText : (btn.failed ? btn.failedLabelText : btn.labelText)
            font.pixelSize: btn.labelSize
            font.bold: btn.copied || btn.failed
            color: btn.copied ? btn.successColor : (btn.failed ? btn.failedColor : btn.textColor)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        enabled: btn.hasPayload
        cursorShape: btn.hasPayload ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: btn.triggerCopy()
    }

    Ui.PanelToolTip {
        visible: mouseArea.containsMouse && btn.effectiveTooltip.length > 0
        text: btn.effectiveTooltip
    }
}

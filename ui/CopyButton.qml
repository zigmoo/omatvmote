import QtQuick
import Quickshell.Io
import qs.Commons

Rectangle {
    id: btn

    property string textToCopy: ""
    property string labelText: ""
    property string copiedLabelText: "Copied"
    property bool copied: false
    property color fillColor: "transparent"
    property color hoverColor: "#313b4d"
    property color accentColor: "#93c5aa"
    property color successColor: "#50fa7b"
    property color textColor: "#e9ecef"
    property color borderColor: "transparent"
    property int iconSize: 13
    property int labelSize: 11

    signal copiedDone()

    implicitHeight: labelText.length > 0 ? 30 : 22
    implicitWidth: labelText.length > 0 ? Math.max(76, contentRow.implicitWidth + 16) : 22
    radius: labelText.length > 0 ? 8 : 5

    color: {
        if (copied) return Qt.alpha(successColor, 0.20)
        if (mouseArea.pressed) return Qt.lighter(hoverColor, 1.12)
        if (mouseArea.containsMouse) return hoverColor
        return fillColor
    }
    border.width: (copied || borderColor !== "transparent" || mouseArea.containsMouse) ? 1 : 0
    border.color: copied ? successColor : (mouseArea.containsMouse ? Qt.alpha(accentColor, 0.55) : borderColor)

    scale: mouseArea.pressed ? 0.94 : 1.0
    Behavior on scale {
        NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
    }
    Behavior on color {
        ColorAnimation { duration: Style.duration(120) }
    }

    function triggerCopy() {
        var payload = String(btn.textToCopy || "")
        if (payload.length === 0) return
        copyProc.pendingText = payload
        if (copyProc.running) copyProc.running = false
        copyProc.stdinEnabled = true
        copyProc.running = true
    }

    Process {
        id: copyProc
        property string pendingText: ""
        command: ["wl-copy"]
        stdinEnabled: true
        onStarted: {
            write(pendingText)
            stdinEnabled = false
        }
        onExited: function(code) {
            if (code === 0) {
                btn.copied = true
                resetTimer.restart()
                btn.copiedDone()
            }
        }
    }

    Timer {
        id: resetTimer
        interval: 1600
        onTriggered: btn.copied = false
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: (btn.labelText.length > 0) ? 6 : 0

        PlainText {
            text: btn.copied ? "󰄬" : "󰆏"
            font.pixelSize: btn.iconSize
            color: btn.copied ? btn.successColor : (mouseArea.containsMouse ? btn.accentColor : btn.textColor)
            anchors.verticalCenter: parent.verticalCenter
        }

        PlainText {
            visible: btn.labelText.length > 0
            text: btn.copied ? btn.copiedLabelText : btn.labelText
            font.pixelSize: btn.labelSize
            font.bold: btn.copied
            color: btn.copied ? btn.successColor : btn.textColor
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.triggerCopy()
    }
}

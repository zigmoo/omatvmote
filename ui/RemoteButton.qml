import QtQuick
import qs.Commons

Rectangle {
    id: btn

    property string iconText: ""
    property string labelText: ""
    property bool active: false
    property bool highlighted: false
    property bool emphasized: false
    property bool featureSupported: true
    property color fillColor: "#242b38"
    property color hoverColor: "#313b4d"
    property color accentColor: "#93c5aa"
    property color textColor: "#e9ecef"
    property color mutedColor: "#8d99ae"
    property color borderColor: "#3a4559"
    property int iconSize: 16
    property int labelSize: 11
    property bool circular: false

    signal triggered()
    signal held()

    implicitHeight: 36
    implicitWidth: Math.max(44, contentRow.implicitWidth + 18)
    radius: circular ? Math.min(width, height) / 2 : 8
    opacity: featureSupported ? 1.0 : 0.45

    color: {
        if (highlighted) return Qt.alpha(accentColor, 0.34)
        if (active) return Qt.alpha(accentColor, 0.24)
        if (emphasized) return mouseArea.containsMouse ? Qt.lighter(accentColor, 1.08) : accentColor
        if (mouseArea.pressed) return Qt.lighter(hoverColor, 1.12)
        if (mouseArea.containsMouse) return hoverColor
        return fillColor
    }
    border.width: highlighted ? 2 : 1
    border.color: (highlighted || active || emphasized) ? accentColor : (mouseArea.containsMouse ? Qt.alpha(accentColor, 0.55) : borderColor)

    scale: (mouseArea.pressed || highlighted) ? 0.96 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: Style.duration(90)
            easing.type: Easing.OutCubic
        }
    }
    Behavior on color {
        ColorAnimation {
            duration: Style.duration(120)
        }
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: (btn.iconText.length > 0 && btn.labelText.length > 0) ? 6 : 0

        PlainText {
            visible: btn.iconText.length > 0
            text: btn.iconText
            font.pixelSize: btn.iconSize
            color: btn.emphasized ? "#11161d" : (btn.active ? btn.accentColor : btn.textColor)
            anchors.verticalCenter: parent.verticalCenter
        }

        PlainText {
            visible: btn.labelText.length > 0
            text: btn.labelText
            font.pixelSize: btn.labelSize
            font.bold: btn.active || btn.emphasized
            color: btn.emphasized ? "#11161d" : (btn.active ? btn.accentColor : btn.textColor)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.triggered()
        onPressAndHold: btn.held()
    }
}

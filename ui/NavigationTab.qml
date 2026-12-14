import QtQuick
import QtQuick.Controls

TabButton {
    id: tab

    property string iconText: ""
    property color surfaceColor: "#171c24"
    property color hoverColor: "#262f3e"
    property color activeFillColor: "#2b3648"
    property color accentColor: "#93c5aa"
    property color textColor: "#e9ecef"
    property color mutedColor: "#8d99ae"
    property int fontSize: 12

    focusPolicy: Qt.NoFocus
    leftPadding: 12
    rightPadding: 12
    topPadding: 7
    bottomPadding: 9
    font.pixelSize: fontSize
    font.bold: checked
    hoverEnabled: true

    contentItem: Row {
        spacing: (tab.iconText.length > 0 && tab.text.length > 0) ? 6 : 0
        anchors.centerIn: parent

        Text {
            visible: tab.iconText.length > 0
            text: tab.iconText
            textFormat: Text.PlainText
            font.pixelSize: tab.fontSize + 1
            color: tab.checked ? tab.accentColor : tab.mutedColor
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: tab.text
            textFormat: Text.PlainText
            font: tab.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            color: tab.checked ? tab.textColor : Qt.alpha(tab.textColor, 0.72)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    background: Rectangle {
        color: tab.checked ? tab.activeFillColor : (tab.hovered ? tab.hoverColor : tab.surfaceColor)

        Rectangle {
            objectName: "activeTabIndicator"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 3
            color: tab.accentColor
            visible: tab.checked
        }
    }
}

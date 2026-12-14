import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    implicitHeight: 42
    color: root.surfaceColor

    property string titleText: "OmaTVMote"
    property string badgeText: ""
    property color badgeColor: root.accentColor
    property bool collapsed: false
    property color surfaceColor: "#202632"
    property color textColor: "#e9ecef"
    property color mutedColor: "#9aa5b4"
    property color hoverColor: "#323b4c"
    property color accentColor: "#93c5aa"
    property var copyStateProvider: null

    signal moveRequested()
    signal minimizeRequested()
    signal closeRequested()
    signal stateCopied()

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 6
        spacing: 6

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                id: grip
                width: 10
                height: 16
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: 6
                    Rectangle {
                        required property int index
                        x: (index % 2) * 6
                        y: Math.floor(index / 2) * 6
                        width: 3
                        height: 3
                        radius: 1.5
                        color: root.mutedColor
                    }
                }
            }

            Row {
                anchors.left: grip.right
                anchors.leftMargin: 10
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Text {
                    text: "󰻅"
                    textFormat: Text.PlainText
                    color: root.accentColor
                    font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: root.titleText
                    textFormat: Text.PlainText
                    color: root.textColor
                    font.pixelSize: 14
                    font.bold: true
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    visible: root.badgeText.length > 0
                    radius: 4
                    color: Qt.alpha(root.badgeColor, 0.18)
                    border.color: Qt.alpha(root.badgeColor, 0.45)
                    border.width: 1
                    implicitWidth: badgeLabel.implicitWidth + 10
                    implicitHeight: badgeLabel.implicitHeight + 4
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        id: badgeLabel
                        anchors.centerIn: parent
                        text: root.badgeText
                        textFormat: Text.PlainText
                        color: root.badgeColor
                        font.pixelSize: 11
                        font.bold: true
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: root.moveRequested()
                onDoubleClicked: root.minimizeRequested()
            }
        }

        CopyButton {
            objectName: "copyUxStateButton"
            visible: typeof root.copyStateProvider === "function"
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: 26
            textProvider: root.copyStateProvider
            labelText: "State"
            copiedLabelText: "Copied JSON"
            tooltipText: "Copy full UX state JSON snapshot (errors, active tab, device, cast, firewall)"
            iconSize: 12
            labelSize: 10
            fillColor: Qt.alpha(root.hoverColor, 0.45)
            hoverColor: root.hoverColor
            borderColor: Qt.alpha(root.mutedColor, 0.30)
            accentColor: root.accentColor
            textColor: root.textColor
            onCopiedDone: root.stateCopied()
        }

        ToolButton {
            id: minimizeButton
            focusPolicy: Qt.NoFocus
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            Layout.alignment: Qt.AlignVCenter
            padding: 0
            text: root.collapsed ? "⌄" : "−"
            contentItem: Item {
                Rectangle {
                    visible: !root.collapsed
                    anchors.centerIn: parent
                    width: 11
                    height: 2
                    color: root.textColor
                }
                Item {
                    visible: root.collapsed
                    anchors.centerIn: parent
                    width: 12
                    height: 12
                    Rectangle {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: -2.2
                        width: 7
                        height: 2
                        rotation: 45
                        color: root.textColor
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 2.2
                        width: 7
                        height: 2
                        rotation: -45
                        color: root.textColor
                    }
                }
            }
            background: Rectangle {
                radius: 4
                color: minimizeButton.hovered ? root.hoverColor : "transparent"
            }
            onClicked: root.minimizeRequested()
        }

        ToolButton {
            id: closeButton
            focusPolicy: Qt.NoFocus
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            Layout.alignment: Qt.AlignVCenter
            padding: 0
            text: "×"
            contentItem: Item {
                Rectangle {
                    anchors.centerIn: parent
                    width: 12
                    height: 2
                    rotation: 45
                    color: root.textColor
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 12
                    height: 2
                    rotation: -45
                    color: root.textColor
                }
            }
            background: Rectangle {
                radius: 4
                color: closeButton.hovered ? root.hoverColor : "transparent"
            }
            onClicked: root.closeRequested()
        }
    }
}

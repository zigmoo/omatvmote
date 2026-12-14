import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: readmeScroll
    focusPolicy: Qt.NoFocus
    clip: true
    contentWidth: availableWidth

    property var readmeData: null
    property bool loadingReadme: false

    property color themeBackground: "#171c24"
    property color themeForeground: "#e9ecef"
    property color themeAccent: "#93c5aa"
    property color themeWarning: "#edb17a"
    property color themeUrgent: "#e06c75"
    property color themeMuted: "#8d99ae"
    property color surfaceBase: "#202632"
    property color surfaceRaised: "#283040"
    property color surfaceHover: "#323b4c"
    property color surfaceBorder: "#3a4559"

    signal refreshRequested()
    signal refocusRequested()

    readonly property var blocks: readmeData && readmeData.blocks ? readmeData.blocks : []
    readonly property string rawMarkdown: readmeData && readmeData.markdown ? String(readmeData.markdown) : ""
    readonly property string readmePath: readmeData && readmeData.path ? String(readmeData.path) : "README.md"
    readonly property int lineCount: readmeData && readmeData.lines ? Number(readmeData.lines) : 0

    ColumnLayout {
        width: Math.max(280, readmeScroll.availableWidth - 20)
        x: 10
        y: 8
        spacing: 10

        PlainText {
            Layout.fillWidth: true
            text: "Nav: ↑↓ / jk = Scroll · Ctrl+d/u / PgDn/PgUp = Page · g / Shift+G = Top/Bottom · r = Reload · ←→ / hl = Tabs"
            color: readmeScroll.themeMuted
            font.pixelSize: 10
            elide: Text.ElideRight
        }

        // Top Header Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: hdrRow.implicitHeight + 20
            radius: 10
            color: readmeScroll.surfaceBase
            border.color: Qt.alpha(readmeScroll.themeAccent, 0.5)

            RowLayout {
                id: hdrRow
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                Rectangle {
                    width: 40; height: 40; radius: 10
                    color: Qt.alpha(readmeScroll.themeAccent, 0.16)
                    border.color: Qt.alpha(readmeScroll.themeAccent, 0.55)
                    PlainText {
                        anchors.centerIn: parent
                        text: "󰈙"
                        color: readmeScroll.themeAccent
                        font.pixelSize: 20
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        PlainText {
                            text: "OmaTVMote Documentation (README.md)"
                            color: readmeScroll.themeForeground
                            font.pixelSize: 14; font.bold: true
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            visible: readmeScroll.lineCount > 0
                            implicitWidth: lnBadge.implicitWidth + 10
                            implicitHeight: 18; radius: 6
                            color: Qt.alpha(readmeScroll.themeAccent, 0.16)
                            border.color: Qt.alpha(readmeScroll.themeAccent, 0.5)
                            PlainText {
                                id: lnBadge
                                anchors.centerIn: parent
                                text: readmeScroll.lineCount + " lines"
                                color: readmeScroll.themeAccent
                                font.pixelSize: 10; font.bold: true
                            }
                        }
                    }

                    PlainText {
                        Layout.fillWidth: true
                        text: readmeScroll.readmePath
                        color: readmeScroll.themeMuted
                        font.pixelSize: 10
                        elide: Text.ElideMiddle
                    }
                }

                CopyButton {
                    objectName: "copyReadmeMarkdownButton"
                    labelText: "Copy MD"
                    copiedLabelText: "Copied!"
                    tooltipText: "Copy full README.md Markdown"
                    feedbackKey: readmeScroll.readmePath + ":" + readmeScroll.lineCount
                    textToCopy: readmeScroll.rawMarkdown
                    fillColor: readmeScroll.surfaceRaised
                    hoverColor: readmeScroll.surfaceHover
                    accentColor: readmeScroll.themeAccent
                    textColor: readmeScroll.themeForeground
                    borderColor: readmeScroll.surfaceBorder
                    onCopiedDone: readmeScroll.refocusRequested()
                }

                RemoteButton {
                    iconText: "󰑐"
                    labelText: readmeScroll.loadingReadme ? "Loading..." : "Refresh"
                    implicitHeight: 30; iconSize: 13; labelSize: 11
                    fillColor: readmeScroll.surfaceRaised; hoverColor: readmeScroll.surfaceHover
                    accentColor: readmeScroll.themeAccent; textColor: readmeScroll.themeForeground; borderColor: readmeScroll.surfaceBorder
                    onTriggered: readmeScroll.refreshRequested()
                }
            }
        }

        // Loading / Empty fallback
        Rectangle {
            Layout.fillWidth: true
            visible: readmeScroll.blocks.length === 0
            implicitHeight: 64
            radius: 10
            color: readmeScroll.surfaceBase
            border.color: readmeScroll.surfaceBorder
            PlainText {
                anchors.centerIn: parent
                text: readmeScroll.loadingReadme
                    ? "Loading README.md..."
                    : (readmeScroll.readmeData && readmeScroll.readmeData.error
                        ? ("Unable to read README.md: " + readmeScroll.readmeData.error)
                        : "README.md not loaded yet — click Refresh.")
                color: readmeScroll.themeMuted
                font.pixelSize: 11
            }
        }

        // Rendered Markdown Body Card
        Rectangle {
            Layout.fillWidth: true
            visible: readmeScroll.blocks.length > 0
            implicitHeight: bodyCol.implicitHeight + 24
            radius: 10
            color: readmeScroll.surfaceBase
            border.color: readmeScroll.surfaceBorder

            ColumnLayout {
                id: bodyCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Repeater {
                    model: readmeScroll.blocks

                    Item {
                        id: blockItem
                        required property var modelData
                        required property int index
                        readonly property string kind: String(modelData.kind || "p")
                        Layout.fillWidth: true
                        implicitHeight: {
                            if (kind === "hr") return 10
                            if (kind === "code") return codeBox.implicitHeight + 4
                            if (kind === "quote") return quoteBox.implicitHeight + 4
                            if (kind === "table") return tableBox.implicitHeight + 4
                            if (kind === "bullet") return bulletRow.implicitHeight
                            return textBlock.implicitHeight + (kind === "h1" || kind === "h2" ? 6 : 0)
                        }

                        // Divider
                        Rectangle {
                            visible: blockItem.kind === "hr"
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 1
                            color: Qt.alpha(readmeScroll.surfaceBorder, 0.75)
                        }

                        // Headings (h1-h4) & Paragraphs
                        PlainText {
                            id: textBlock
                            visible: blockItem.kind === "h1" || blockItem.kind === "h2" || blockItem.kind === "h3" || blockItem.kind === "h4" || blockItem.kind === "p"
                            width: parent.width
                            y: (blockItem.kind === "h2" || blockItem.kind === "h3") ? 4 : 0
                            text: String(blockItem.modelData.text || "")
                            wrapMode: Text.WordWrap
                            font.pixelSize: {
                                if (blockItem.kind === "h1") return 16
                                if (blockItem.kind === "h2") return 13
                                if (blockItem.kind === "h3") return 12
                                if (blockItem.kind === "h4") return 11
                                return 11
                            }
                            font.bold: blockItem.kind !== "p"
                            color: {
                                if (blockItem.kind === "h1") return readmeScroll.themeForeground
                                if (blockItem.kind === "h2") return readmeScroll.themeAccent
                                if (blockItem.kind === "h3" || blockItem.kind === "h4") return Qt.alpha(readmeScroll.themeForeground, 0.92)
                                return Qt.alpha(readmeScroll.themeForeground, 0.84)
                            }
                        }

                        // Bullet items
                        RowLayout {
                            id: bulletRow
                            visible: blockItem.kind === "bullet"
                            x: Math.min(24, Number(blockItem.modelData.indent || 0) * 14)
                            width: Math.max(120, parent.width - x)
                            spacing: 6

                            PlainText {
                                Layout.alignment: Qt.AlignTop
                                text: Number(blockItem.modelData.indent || 0) > 0 ? "◦" : "•"
                                color: readmeScroll.themeAccent
                                font.pixelSize: 11
                                font.bold: true
                            }
                            PlainText {
                                Layout.fillWidth: true
                                text: String(blockItem.modelData.text || "")
                                color: Qt.alpha(readmeScroll.themeForeground, 0.86)
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }

                        // Blockquote / Callout
                        Rectangle {
                            id: quoteBox
                            visible: blockItem.kind === "quote"
                            width: parent.width
                            implicitHeight: quoteText.implicitHeight + 14
                            radius: 6
                            color: Qt.alpha(readmeScroll.themeWarning, 0.10)
                            border.color: Qt.alpha(readmeScroll.themeWarning, 0.40)

                            PlainText {
                                id: quoteText
                                anchors.fill: parent
                                anchors.margins: 7
                                text: String(blockItem.modelData.text || "")
                                color: Qt.alpha(readmeScroll.themeForeground, 0.90)
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }
                        }

                        // Code Block with Click-to-Copy
                        Rectangle {
                            id: codeBox
                            visible: blockItem.kind === "code"
                            width: parent.width
                            implicitHeight: codeCol.implicitHeight + 14
                            radius: 8
                            color: readmeScroll.themeBackground
                            border.color: readmeScroll.surfaceBorder

                            ColumnLayout {
                                id: codeCol
                                anchors.fill: parent
                                anchors.margins: 7
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    PlainText {
                                        text: blockItem.modelData.lang ? String(blockItem.modelData.lang).toUpperCase() : "CODE"
                                        color: readmeScroll.themeMuted
                                        font.pixelSize: 9
                                        font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    CopyButton {
                                        textToCopy: String(blockItem.modelData.text || "")
                                        tooltipText: "Copy snippet"
                                        iconSize: 12
                                        fillColor: "transparent"
                                        hoverColor: readmeScroll.surfaceHover
                                        accentColor: readmeScroll.themeAccent
                                        textColor: readmeScroll.themeMuted
                                        onCopiedDone: readmeScroll.refocusRequested()
                                    }
                                }

                                PlainText {
                                    Layout.fillWidth: true
                                    text: String(blockItem.modelData.text || "")
                                    color: Qt.alpha(readmeScroll.themeForeground, 0.90)
                                    font.pixelSize: 10
                                    wrapMode: Text.WrapAnywhere
                                }
                            }
                        }

                        // Table Block (clean stacked card rows so narrow floating widths never clip)
                        Rectangle {
                            id: tableBox
                            visible: blockItem.kind === "table"
                            width: parent.width
                            implicitHeight: tableCol.implicitHeight + 12
                            radius: 8
                            color: readmeScroll.surfaceRaised
                            border.color: readmeScroll.surfaceBorder

                            ColumnLayout {
                                id: tableCol
                                anchors.fill: parent
                                anchors.margins: 6
                                spacing: 5

                                Repeater {
                                    model: blockItem.modelData.rows || []

                                    Rectangle {
                                        id: rowCard
                                        required property var modelData
                                        required property int index
                                        readonly property var headers: blockItem.modelData.headers || []
                                        Layout.fillWidth: true
                                        implicitHeight: rowCardCol.implicitHeight + 10
                                        radius: 6
                                        color: index % 2 === 0 ? readmeScroll.surfaceBase : Qt.alpha(readmeScroll.surfaceBase, 0.55)
                                        border.color: Qt.alpha(readmeScroll.surfaceBorder, 0.6)

                                        ColumnLayout {
                                            id: rowCardCol
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 3

                                            // Primary row title (first column + optional second column)
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                PlainText {
                                                    text: rowCard.modelData.length > 0 ? String(rowCard.modelData[0]) : ""
                                                    color: readmeScroll.themeAccent
                                                    font.pixelSize: 11; font.bold: true
                                                    wrapMode: Text.WordWrap
                                                    Layout.fillWidth: rowCard.modelData.length <= 1
                                                }
                                                PlainText {
                                                    visible: rowCard.modelData.length > 1
                                                    Layout.fillWidth: true
                                                    text: rowCard.modelData.length > 1 ? String(rowCard.modelData[1]) : ""
                                                    color: readmeScroll.themeForeground
                                                    font.pixelSize: 10; font.bold: true
                                                    wrapMode: Text.WordWrap
                                                }
                                            }

                                            // Remaining columns as labeled key: value pairs
                                            Repeater {
                                                model: Math.max(0, (rowCard.modelData ? rowCard.modelData.length : 0) - 2)
                                                RowLayout {
                                                    required property int index
                                                    readonly property int colIdx: index + 2
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    PlainText {
                                                        Layout.alignment: Qt.AlignTop
                                                        text: (colIdx < rowCard.headers.length ? String(rowCard.headers[colIdx]) : ("Col " + colIdx)) + ":"
                                                        color: readmeScroll.themeMuted
                                                        font.pixelSize: 10; font.bold: true
                                                    }
                                                    PlainText {
                                                        Layout.fillWidth: true
                                                        text: String(rowCard.modelData[colIdx] || "")
                                                        color: Qt.alpha(readmeScroll.themeForeground, 0.84)
                                                        font.pixelSize: 10
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Item { Layout.preferredHeight: 8 }
    }
}

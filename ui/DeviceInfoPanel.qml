import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: infoScroll
    focusPolicy: Qt.NoFocus
    clip: true
    contentWidth: availableWidth

    property var activeDevice: null
    property bool connected: false
    property string pyatvVersion: ""
    property var featuresMap: ({})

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
    signal openDevicesRequested()
    signal refocusRequested()

    readonly property var specs: activeDevice && activeDevice.specs ? activeDevice.specs : ({})
    readonly property var details: activeDevice && activeDevice.details ? activeDevice.details : ({})
    readonly property string cat: activeDevice && activeDevice.category ? String(activeDevice.category) : "apple_tv"
    readonly property color catColor: cat === "apple_tv" ? themeAccent : (cat === "homepod" ? themeWarning : Qt.alpha(themeForeground, 0.72))
    readonly property string catIcon: cat === "apple_tv" ? "󰠹" : (cat === "homepod" ? "󰓃" : (cat === "mac" ? "󰌢" : "󰄘"))

    function val(v, fallback) {
        var s = (v === undefined || v === null) ? "" : String(v).trim()
        return s.length > 0 ? s : (fallback !== undefined ? fallback : "—")
    }

    function hardwareRows() {
        if (!activeDevice) return []
        var sn = details && details.serial_number ? String(details.serial_number) : ""
        var videoStr = val(specs.video, "")
        if (details && details.display_resolution)
            videoStr = videoStr ? (videoStr + " (" + details.display_resolution + ")") : details.display_resolution
        return [
            { k: "Device Name", v: val(activeDevice.name) },
            { k: "Device Type", v: val(activeDevice.type_label || specs.type_label, "AirPlay") },
            { k: "Generation / Model", v: val(specs.generation || activeDevice.model_str || activeDevice.model) },
            { k: "Model Identifier", v: val(activeDevice.raw_model || specs.raw_model) },
            { k: "Model Number", v: val(details.model_number || specs.model_number) },
            { k: "Serial Number (S/N)", v: sn.length > 0 ? sn : "Not broadcast over LAN (check TV Settings → General → About)" },
            { k: "Release Year", v: val(specs.year) },
            { k: "Chip / SoC", v: val(specs.chip) },
            { k: "Video / Display", v: val(videoStr) },
            { k: "Memory (RAM)", v: val(specs.memory) },
            { k: "Storage", v: val(specs.storage) }
        ]
    }

    function softwareRows() {
        if (!activeDevice) return []
        var rows = [
            { k: "Operating System", v: val(activeDevice.os) },
            { k: "Software Version", v: val(activeDevice.version) },
            { k: "OS Build Number", v: val(activeDevice.build_number || details.build_number) },
            { k: "AirPlay Source Version", v: val(details.source_version) },
            { k: "AirPlay Protocol / vv", v: (details.protocol_version || details.airplay_vv)
                ? [details.protocol_version ? ("v" + details.protocol_version) : "", details.airplay_vv ? ("vv=" + details.airplay_vv) : ""].filter(Boolean).join(" · ")
                : "—" }
        ]
        if (details.rapport_version) rows.push({ k: "Rapport / Companion", v: String(details.rapport_version) })
        if (details.dmap_server_version || details.dmap_protocol_version) {
            rows.push({
                k: "DMAP Server / Proto",
                v: [details.dmap_server_version ? ("atsv=" + details.dmap_server_version) : "", details.dmap_protocol_version ? ("prvs=" + details.dmap_protocol_version) : ""].filter(Boolean).join(" · ")
            })
        }
        rows.push({ k: "pyatv Engine", v: val(pyatvVersion) })
        return rows
    }

    function networkRows() {
        if (!activeDevice) return []
        var rows = [
            { k: "IP Address", v: val(activeDevice.address) },
            { k: "MAC Address", v: val(activeDevice.mac) },
            { k: "Bluetooth Address", v: val(details.bluetooth_mac) },
            { k: "Deep Sleep", v: activeDevice.deep_sleep ? "Yes" : "No" },
            { k: "Status Flags", v: val(details.status_flags) },
            { k: "AirPlay Features Mask", v: val(details.airplay_features) },
            { k: "Output / Pairing ID (pi)", v: val(activeDevice.output_device_id || details.pairing_id) }
        ]
        if (details.group_id) rows.push({ k: "AirPlay Group ID (gid)", v: String(details.group_id) })
        if (details.dmap_dbid) rows.push({ k: "DMAP Database ID", v: String(details.dmap_dbid) })
        if (activeDevice.all_identifiers && activeDevice.all_identifiers.length > 0)
            rows.push({ k: "All Identifiers", v: activeDevice.all_identifiers.join(", ") })
        return rows
    }

    function formatProps(propsObj) {
        if (!propsObj) return ""
        var keys = Object.keys(propsObj).sort()
        var parts = []
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i]
            if (k === "pk") continue // omit bulky public key hex from summary line
            parts.push(k + "=" + String(propsObj[k]))
        }
        return parts.join("  ·  ")
    }

    function deviceInfoJson() {
        if (!activeDevice) return ""
        return JSON.stringify({
            capturedAt: new Date().toISOString(),
            pyatvVersion: pyatvVersion,
            connected: connected,
            device: activeDevice,
            features: featuresMap
        }, null, 2)
    }

    function featureEntries() {
        var out = []
        if (!featuresMap) return out
        var keys = Object.keys(featuresMap).sort()
        for (var i = 0; i < keys.length; i++)
            out.push({ name: keys[i], state: String(featuresMap[keys[i]]) })
        return out
    }

    function featureCountsSummary() {
        var list = featureEntries()
        var avail = 0, unk = 0, unavail = 0, unsup = 0
        for (var i = 0; i < list.length; i++) {
            var st = list[i].state
            if (st === "Available") avail++
            else if (st === "Unknown") unk++
            else if (st === "Unavailable") unavail++
            else unsup++
        }
        return avail + " Available · " + unk + " Unknown · " + unavail + " Unavailable · " + unsup + " Unsupported"
    }

    component InfoKeyValueTable: ColumnLayout {
        property var rows: []
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: rows
            Rectangle {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: kvRow.implicitHeight + 10
                radius: 6
                color: index % 2 === 0 ? infoScroll.surfaceRaised : "transparent"

                RowLayout {
                    id: kvRow
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    anchors.topMargin: 5
                    anchors.bottomMargin: 5
                    spacing: 12

                    PlainText {
                        Layout.preferredWidth: 165
                        text: String(modelData.k || "")
                        color: Qt.alpha(infoScroll.themeForeground, 0.68)
                        font.pixelSize: 11
                        font.bold: true
                    }
                    PlainText {
                        Layout.fillWidth: true
                        text: String(modelData.v || "—")
                        color: infoScroll.themeForeground
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

    ColumnLayout {
        width: parent.width - 28
        x: 14
        y: 12
        spacing: 12

        PlainText {
            Layout.fillWidth: true
            text: "Nav: ↑↓ / jk = Scroll · Ctrl+d/u / PgDn/PgUp = Page · g / Shift+G = Top/Bottom · r = Refresh Telemetry · 1-6 / Tab / Shift+H/L = Tabs"
            color: Qt.alpha(infoScroll.themeForeground, 0.62)
            font.pixelSize: 10
            wrapMode: Text.WordWrap
        }

        // Empty state when no device connected
        Rectangle {
            Layout.fillWidth: true
            visible: !infoScroll.activeDevice
            implicitHeight: emptyCol.implicitHeight + 24
            radius: 10
            color: infoScroll.surfaceBase
            border.color: infoScroll.surfaceBorder

            ColumnLayout {
                id: emptyCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                PlainText {
                    text: "No Device Connected"
                    color: infoScroll.themeForeground
                    font.pixelSize: 13; font.bold: true
                }
                PlainText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Select an Apple TV or AirPlay device from the top dropdown (or Controls → Devices & Pair) to inspect its hardware specs, serial/build telemetry, network identifiers, services, and feature matrix."
                    color: Qt.alpha(infoScroll.themeForeground, 0.72)
                    font.pixelSize: 11
                }
                RemoteButton {
                    labelText: "Go to Devices & Pair"
                    emphasized: true
                    implicitHeight: 30; labelSize: 11
                    fillColor: infoScroll.themeAccent; hoverColor: infoScroll.surfaceHover
                    accentColor: infoScroll.themeAccent; textColor: infoScroll.themeForeground; borderColor: infoScroll.themeAccent
                    onTriggered: infoScroll.openDevicesRequested()
                }
            }
        }

        // Device Summary Header Card
        Rectangle {
            Layout.fillWidth: true
            visible: infoScroll.activeDevice !== null
            implicitHeight: hdrRow.implicitHeight + 20
            radius: 10
            color: infoScroll.surfaceBase
            border.color: Qt.alpha(infoScroll.catColor, 0.5)

            RowLayout {
                id: hdrRow
                anchors.fill: parent
                anchors.margins: 10
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    radius: 10
                    color: Qt.alpha(infoScroll.catColor, 0.16)
                    border.color: Qt.alpha(infoScroll.catColor, 0.5)
                    PlainText {
                        anchors.centerIn: parent
                        text: infoScroll.catIcon
                        color: infoScroll.catColor
                        font.pixelSize: 22
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        PlainText {
                            text: infoScroll.activeDevice ? String(infoScroll.activeDevice.name || "Apple TV") : ""
                            color: infoScroll.themeForeground
                            font.pixelSize: 14; font.bold: true
                        }
                        Rectangle {
                            radius: 4
                            color: Qt.alpha(infoScroll.catColor, 0.18)
                            border.color: Qt.alpha(infoScroll.catColor, 0.5)
                            implicitWidth: hdrBadge.implicitWidth + 10
                            implicitHeight: hdrBadge.implicitHeight + 4
                            PlainText {
                                id: hdrBadge
                                anchors.centerIn: parent
                                text: infoScroll.activeDevice
                                    ? (String(infoScroll.activeDevice.type_label || "Apple TV")
                                        + (infoScroll.activeDevice.short_gen && infoScroll.activeDevice.short_gen !== infoScroll.activeDevice.type_label
                                            ? (" · " + String(infoScroll.activeDevice.short_gen)) : ""))
                                    : ""
                                color: infoScroll.catColor
                                font.pixelSize: 10; font.bold: true
                            }
                        }
                    }

                    PlainText {
                        Layout.fillWidth: true
                        text: infoScroll.specs && infoScroll.specs.summary ? String(infoScroll.specs.summary) : ""
                        color: Qt.alpha(infoScroll.themeForeground, 0.78)
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }
                }

                CopyButton {
                    objectName: "copyDeviceInfoJsonButton"
                    labelText: "Copy JSON"
                    copiedLabelText: "Copied!"
                    tooltipText: "Copy Device Info as JSON"
                    feedbackKey: infoScroll.activeDevice ? String(infoScroll.activeDevice.address || "") : ""
                    textToCopy: infoScroll.deviceInfoJson()
                    fillColor: infoScroll.surfaceRaised
                    hoverColor: infoScroll.surfaceHover
                    accentColor: infoScroll.themeAccent
                    textColor: infoScroll.themeForeground
                    borderColor: infoScroll.surfaceBorder
                    onCopiedDone: infoScroll.refocusRequested()
                }

                RemoteButton {
                    iconText: "󰑐"; labelText: "Refresh"
                    implicitHeight: 30; iconSize: 13; labelSize: 11
                    fillColor: infoScroll.surfaceRaised; hoverColor: infoScroll.surfaceHover
                    accentColor: infoScroll.themeAccent; textColor: infoScroll.themeForeground; borderColor: infoScroll.surfaceBorder
                    onTriggered: infoScroll.refreshRequested()
                }
            }
        }

        // 1) Hardware & Model Specifications Card
        Rectangle {
            Layout.fillWidth: true
            visible: infoScroll.activeDevice !== null
            implicitHeight: hwCol.implicitHeight + 20
            radius: 10
            color: infoScroll.surfaceBase
            border.color: infoScroll.surfaceBorder

            ColumnLayout {
                id: hwCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                PlainText {
                    text: "Hardware & Model Specifications"
                    color: infoScroll.themeAccent
                    font.pixelSize: 12; font.bold: true
                }
                InfoKeyValueTable { rows: infoScroll.hardwareRows() }
            }
        }

        // 2) Software & Firmware Card
        Rectangle {
            Layout.fillWidth: true
            visible: infoScroll.activeDevice !== null
            implicitHeight: swCol.implicitHeight + 20
            radius: 10
            color: infoScroll.surfaceBase
            border.color: infoScroll.surfaceBorder

            ColumnLayout {
                id: swCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                PlainText {
                    text: "Software & Firmware"
                    color: infoScroll.themeAccent
                    font.pixelSize: 12; font.bold: true
                }
                InfoKeyValueTable { rows: infoScroll.softwareRows() }
            }
        }

        // 3) Network, Radio & Identifiers Card
        Rectangle {
            Layout.fillWidth: true
            visible: infoScroll.activeDevice !== null
            implicitHeight: netCol.implicitHeight + 20
            radius: 10
            color: infoScroll.surfaceBase
            border.color: infoScroll.surfaceBorder

            ColumnLayout {
                id: netCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                PlainText {
                    text: "Network, Radio & Identifiers"
                    color: infoScroll.themeAccent
                    font.pixelSize: 12; font.bold: true
                }
                InfoKeyValueTable { rows: infoScroll.networkRows() }
            }
        }

        // 4) Advertised Services & Raw TXT Telemetry Card
        Rectangle {
            Layout.fillWidth: true
            visible: infoScroll.activeDevice !== null && (infoScroll.activeDevice.services || []).length > 0
            implicitHeight: svcCol.implicitHeight + 20
            radius: 10
            color: infoScroll.surfaceBase
            border.color: infoScroll.surfaceBorder

            ColumnLayout {
                id: svcCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                PlainText {
                    text: "Advertised Services & Protocol Properties"
                    color: infoScroll.themeAccent
                    font.pixelSize: 12; font.bold: true
                }

                Repeater {
                    model: infoScroll.activeDevice ? (infoScroll.activeDevice.services || []) : []
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: oneSvcCol.implicitHeight + 14
                        radius: 8
                        color: infoScroll.surfaceRaised
                        border.color: modelData.paired ? Qt.alpha(infoScroll.themeAccent, 0.45) : infoScroll.surfaceBorder

                        ColumnLayout {
                            id: oneSvcCol
                            anchors.fill: parent
                            anchors.margins: 7
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                PlainText {
                                    text: String(modelData.protocol || "") + "  ·  Port " + String(modelData.port || "")
                                    color: infoScroll.themeForeground
                                    font.pixelSize: 11; font.bold: true
                                }
                                PlainText {
                                    text: (modelData.paired ? "Paired ✓" : ("Pairing: " + String(modelData.pairing || "None")))
                                        + (modelData.requires_password ? " · Password Required" : "")
                                    color: modelData.paired ? infoScroll.themeAccent : Qt.alpha(infoScroll.themeForeground, 0.72)
                                    font.pixelSize: 10
                                }
                            }

                            PlainText {
                                Layout.fillWidth: true
                                visible: infoScroll.formatProps(modelData.properties).length > 0
                                text: infoScroll.formatProps(modelData.properties)
                                color: Qt.alpha(infoScroll.themeForeground, 0.68)
                                font.pixelSize: 10
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }
        }

        // 5) Live pyatv Feature Matrix Card
        Rectangle {
            Layout.fillWidth: true
            visible: infoScroll.activeDevice !== null && infoScroll.featureEntries().length > 0
            implicitHeight: featCol.implicitHeight + 20
            radius: 10
            color: infoScroll.surfaceBase
            border.color: infoScroll.surfaceBorder

            ColumnLayout {
                id: featCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    PlainText {
                        text: "pyatv Capabilities Matrix"
                        color: infoScroll.themeAccent
                        font.pixelSize: 12; font.bold: true
                    }
                    Item { Layout.fillWidth: true }
                    PlainText {
                        text: infoScroll.featureCountsSummary()
                        color: Qt.alpha(infoScroll.themeForeground, 0.72)
                        font.pixelSize: 10
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: infoScroll.featureEntries()
                        Rectangle {
                            required property var modelData
                            radius: 4
                            property color chipColor: {
                                if (modelData.state === "Available") return infoScroll.themeAccent
                                if (modelData.state === "Unknown") return infoScroll.themeWarning
                                if (modelData.state === "Unavailable") return Qt.alpha(infoScroll.themeForeground, 0.72)
                                return Qt.alpha(infoScroll.themeForeground, 0.42)
                            }
                            color: Qt.alpha(chipColor, 0.14)
                            border.color: Qt.alpha(chipColor, 0.35)
                            implicitWidth: fLbl.implicitWidth + 10
                            implicitHeight: fLbl.implicitHeight + 4

                            PlainText {
                                id: fLbl
                                anchors.centerIn: parent
                                text: modelData.name + ": " + modelData.state
                                color: parent.chipColor
                                font.pixelSize: 9
                            }
                        }
                    }
                }
            }
        }

        Item { height: 12 }
    }
}

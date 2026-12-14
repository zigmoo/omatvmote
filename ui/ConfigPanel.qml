import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: configScroll
    focusPolicy: Qt.NoFocus
    clip: true
    contentWidth: availableWidth

    property var activeDevice: null
    property bool connected: false
    property string pyatvVersion: ""
    property string keyboardFocus: "Unknown"
    property var accountsList: []
    property var featuresMap: ({})
    property bool pairingActive: false
    property string pairingProtocol: "Companion"
    property string pairingDeviceName: ""
    property bool pairingDeviceProvidesPin: true
    property string pairingGeneratedPin: ""

    // Generation override: "auto" | "legacy" | "tvos_hd" | "tvos_4k"
    property string guideMode: "auto"
    property bool confirmForgetArmed: false
    property bool confirmResetDefaultsArmed: false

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

    signal sendRemoteRequested(string action)
    signal sendKeyboardRequested(string op, string text)
    signal launchAppRequested(string target)
    signal loadAccountsRequested()
    signal switchAccountRequested(string accountId)
    signal startPairingRequested(string protocol)
    signal finishPairingRequested(string pin)
    signal cancelPairingRequested()
    signal openControlsRequested(string subTab)
    signal forgetDeviceRequested()
    signal resetPluginDefaultsRequested()
    signal refocusRequested()

    readonly property var specs: activeDevice && activeDevice.specs ? activeDevice.specs : null
    readonly property string detectedFamily: {
        if (specs && specs.family && specs.family !== "unknown") return String(specs.family)
        if (activeDevice && activeDevice.os === "Legacy") return "legacy"
        if (activeDevice && activeDevice.os === "TvOS") return "tvos_4k"
        return "legacy"
    }
    readonly property string effectiveFamily: guideMode === "auto" ? detectedFamily : guideMode
    readonly property bool isLegacyGuide: effectiveFamily === "legacy"

    readonly property bool companionPaired: {
        if (!activeDevice || !activeDevice.services) return false
        for (var i = 0; i < activeDevice.services.length; i++) {
            var s = activeDevice.services[i]
            if (s.protocol === "Companion" && s.paired) return true
        }
        return false
    }
    readonly property bool dmapPaired: {
        if (!activeDevice || !activeDevice.services) return false
        for (var i = 0; i < activeDevice.services.length; i++) {
            var s = activeDevice.services[i]
            if (s.protocol === "DMAP" && s.paired) return true
        }
        return false
    }
    readonly property bool textSetSupported: featuresMap && featuresMap.TextSet && featuresMap.TextSet !== "Unsupported"
    readonly property bool launchAppSupported: featuresMap && featuresMap.LaunchApp && featuresMap.LaunchApp !== "Unsupported"
    readonly property bool accountsSupported: featuresMap && featuresMap.AccountList && featuresMap.AccountList !== "Unsupported"

    function cycleGuideMode(delta) {
        var modes = ["auto", "legacy", "tvos_hd", "tvos_4k"]
        var idx = modes.indexOf(guideMode)
        if (idx < 0) idx = 0
        guideMode = modes[(idx + delta + modes.length) % modes.length]
    }

    function focusPrimaryInput() {
        if (!isLegacyGuide) appleIdInput.forceActiveFocus()
        else if (pairingActive && pairingDeviceProvidesPin) configPairPinInput.forceActiveFocus()
    }

    ColumnLayout {
        width: parent.width - 28
        x: 14
        y: 12
        spacing: 12

        PlainText {
            Layout.fillWidth: true
            text: "Nav: ↑↓ / jk = Scroll · ←→ / hl = Switch Generation Guide · i = Type Apple ID (tvOS) · 1-4 / Tab / Shift+H/L = Tabs · Esc = Back/Close"
            color: Qt.alpha(configScroll.themeForeground, 0.62)
            font.pixelSize: 10
            wrapMode: Text.WordWrap
        }

        // =============================================================
        // 1) SELECTED APPLE TV SPECS & NETWORK CARD
        // =============================================================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: specsCol.implicitHeight + 20
            radius: 10
            color: configScroll.surfaceBase
            border.color: configScroll.connected ? Qt.alpha(configScroll.themeAccent, 0.45) : configScroll.surfaceBorder

            ColumnLayout {
                id: specsCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    PlainText {
                        text: "󰔂"
                        color: configScroll.themeAccent
                        font.pixelSize: 16
                    }
                    PlainText {
                        Layout.fillWidth: true
                        text: configScroll.activeDevice
                            ? (String(configScroll.activeDevice.name || "Apple TV") + " — Hardware & Network Specs")
                            : "No Apple TV Selected"
                        color: configScroll.themeForeground
                        font.pixelSize: 13
                        font.bold: true
                    }
                    RemoteButton {
                        labelText: "Switch Device"
                        implicitHeight: 26; labelSize: 10
                        fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                        onTriggered: configScroll.openControlsRequested("devices")
                    }
                }

                PlainText {
                    Layout.fillWidth: true
                    visible: !configScroll.activeDevice
                    text: "Connect to an Apple TV under Controls → Devices & Pair to auto-detect its generation, hardware specs, IP address, and tailored Apple ID sign-in workflow."
                    color: Qt.alpha(configScroll.themeForeground, 0.72)
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                GridLayout {
                    Layout.fillWidth: true
                    visible: configScroll.activeDevice !== null
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 4

                    PlainText {
                        text: "Generation: " + (configScroll.specs && configScroll.specs.generation ? configScroll.specs.generation : (configScroll.activeDevice ? (configScroll.activeDevice.model_str || configScroll.activeDevice.model || "Unknown") : ""))
                        color: configScroll.themeForeground
                        font.pixelSize: 11; font.bold: true
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "IP Address: " + (configScroll.activeDevice ? (configScroll.activeDevice.address || "—") : "—")
                        color: configScroll.themeAccent
                        font.pixelSize: 11; font.bold: true
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "Model ID: " + (configScroll.activeDevice ? (configScroll.activeDevice.raw_model || configScroll.activeDevice.model || "—") : "—")
                            + (configScroll.specs && configScroll.specs.year ? (" (" + configScroll.specs.year + ")") : "")
                        color: Qt.alpha(configScroll.themeForeground, 0.84)
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "MAC Address: " + (configScroll.activeDevice ? (configScroll.activeDevice.mac || "—") : "—")
                        color: Qt.alpha(configScroll.themeForeground, 0.84)
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "Chip / Video: "
                            + (configScroll.specs && configScroll.specs.chip ? configScroll.specs.chip : "—")
                            + (configScroll.specs && configScroll.specs.video ? (" · " + configScroll.specs.video) : "")
                        color: Qt.alpha(configScroll.themeForeground, 0.84)
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "Memory / Storage: "
                            + (configScroll.specs && configScroll.specs.memory ? configScroll.specs.memory : "—")
                            + (configScroll.specs && configScroll.specs.storage ? (" · " + configScroll.specs.storage) : "")
                        color: Qt.alpha(configScroll.themeForeground, 0.84)
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "OS / Software: " + (configScroll.specs && configScroll.specs.os_label ? configScroll.specs.os_label : "—")
                            + (configScroll.activeDevice && configScroll.activeDevice.build_number ? (" (" + configScroll.activeDevice.build_number + ")") : "")
                        color: Qt.alpha(configScroll.themeForeground, 0.84)
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                    PlainText {
                        text: "pyatv Engine: " + (configScroll.pyatvVersion || "—")
                        color: Qt.alpha(configScroll.themeForeground, 0.84)
                        font.pixelSize: 11
                        Layout.fillWidth: true
                    }
                }

                // Active protocol chips
                Flow {
                    Layout.fillWidth: true
                    visible: configScroll.activeDevice !== null && (configScroll.activeDevice.services || []).length > 0
                    spacing: 6

                    Repeater {
                        model: configScroll.activeDevice ? (configScroll.activeDevice.services || []) : []
                        Rectangle {
                            required property var modelData
                            radius: 4
                            color: Qt.alpha(modelData.paired ? configScroll.themeAccent : configScroll.themeMuted, 0.16)
                            border.color: Qt.alpha(modelData.paired ? configScroll.themeAccent : configScroll.themeMuted, 0.4)
                            implicitWidth: protoLbl.implicitWidth + 12
                            implicitHeight: protoLbl.implicitHeight + 5

                            PlainText {
                                id: protoLbl
                                anchors.centerIn: parent
                                text: String(modelData.protocol || "") + ":" + String(modelData.port || "")
                                    + (modelData.paired ? " · Paired ✓" : (" · " + String(modelData.pairing || "")))
                                color: modelData.paired ? configScroll.themeAccent : Qt.alpha(configScroll.themeForeground, 0.78)
                                font.pixelSize: 10
                            }
                        }
                    }
                }
            }
        }

        // =============================================================
        // 2) APPLE ID / APPLE ACCOUNT ASSOCIATION ASSISTANT
        // =============================================================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: appleIdCol.implicitHeight + 20
            radius: 10
            color: configScroll.surfaceBase
            border.color: configScroll.surfaceBorder

            ColumnLayout {
                id: appleIdCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    PlainText {
                        text: "󰀵"
                        color: configScroll.themeAccent
                        font.pixelSize: 16
                    }
                    PlainText {
                        Layout.fillWidth: true
                        text: "Apple ID / Apple Account Association Assistant"
                        color: configScroll.themeForeground
                        font.pixelSize: 13
                        font.bold: true
                    }
                }

                // Generation Guide Selector (Auto-detected + override buttons)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    PlainText {
                        text: "Guide:"
                        color: Qt.alpha(configScroll.themeForeground, 0.72)
                        font.pixelSize: 11
                    }

                    Repeater {
                        model: [
                            { id: "auto", label: "Auto (" + (configScroll.detectedFamily === "legacy" ? "Gen 2/3" : (configScroll.detectedFamily === "tvos_hd" ? "HD" : "4K")) + ")" },
                            { id: "legacy", label: "Gen 2 / 3 (Legacy)" },
                            { id: "tvos_hd", label: "Apple TV HD (4th Gen)" },
                            { id: "tvos_4k", label: "Apple TV 4K (1st–3rd)" }
                        ]
                        RemoteButton {
                            required property var modelData
                            labelText: modelData.label
                            active: configScroll.guideMode === modelData.id
                            implicitHeight: 26; labelSize: 10
                            fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                            accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                            onTriggered: { configScroll.guideMode = modelData.id; configScroll.refocusRequested() }
                        }
                    }
                }

                // ---------------------------------------------------------
                // LEGACY APPLE TV (2nd / 3rd Gen — ATV SW 6.x–8.4.x)
                // ---------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: configScroll.isLegacyGuide
                    spacing: 10

                    // 2FA Password+Code Callout
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: legacyWarnCol.implicitHeight + 16
                        radius: 8
                        color: Qt.alpha(configScroll.themeWarning, 0.14)
                        border.color: Qt.alpha(configScroll.themeWarning, 0.45)

                        ColumnLayout {
                            id: legacyWarnCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 4

                            PlainText {
                                Layout.fillWidth: true
                                text: "Key Tip for Apple TV 2nd / 3rd Gen — Two-Factor Authentication (2FA) Sign-In"
                                color: configScroll.themeWarning
                                font.pixelSize: 12; font.bold: true
                                wrapMode: Text.WordWrap
                            }
                            PlainText {
                                Layout.fillWidth: true
                                text: "Legacy Apple TV software (such as ATV SW 8.4.3 on AppleTV3,2) has no separate 6-digit 2FA box. Sign in by appending the 6-digit verification code directly to the end of your password with NO space."
                                color: configScroll.themeForeground
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    // Step-by-step legacy instructions
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: legacyStepsCol.implicitHeight + 16
                        radius: 8
                        color: configScroll.surfaceRaised
                        border.color: configScroll.surfaceBorder

                        ColumnLayout {
                            id: legacyStepsCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            PlainText {
                                Layout.fillWidth: true
                                text: "Step-by-Step: Associate Your Apple Account on Apple TV 2nd / 3rd Gen"
                                color: configScroll.themeAccent
                                font.pixelSize: 12; font.bold: true
                            }
                            PlainText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: configScroll.themeForeground
                                font.pixelSize: 11
                                text: "1. On your Apple TV, press Top Menu, open Settings, then choose:\n"
                                    + "   • iTunes Store → Sign In (movies, TV shows, Apple TV+ purchases)\n"
                                    + "   • iCloud → Sign In (iCloud Photos & shared albums)\n"
                                    + "   • Computers → Turn On Home Sharing (stream local Mac/PC library)"
                            }
                            PlainText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: configScroll.themeForeground
                                font.pixelSize: 11
                                text: "2. Enter your Apple Account email, then enter your normal Apple Account password first.\n"
                                    + "   Apple TV will show an 'incorrect password / verification required' error, and a 6-digit code will pop up on your trusted iPhone, iPad, or Mac."
                            }
                            PlainText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: configScroll.themeForeground
                                font.pixelSize: 11
                                text: "3. Immediately enter your password again with the 6-digit code tacked onto the end (example: YourPassword123456 — no space!).\n"
                                    + "   Repeat if you also want to sign into iCloud or Home Sharing separately."
                            }
                            PlainText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: Qt.alpha(configScroll.themeForeground, 0.72)
                                font.pixelSize: 10
                                text: "Note: Apple TV 2nd/3rd Gen uses the legacy DMAP protocol, which does not expose a remote virtual-keyboard API (TextSet/TextAppend require tvOS Companion). AirPlay from OmaTVMote/Mac/iPhone works without signing into an Apple ID."
                            }
                        }
                    }

                    // Quick Remote Assist Bar for Legacy Setup
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        PlainText {
                            text: "Quick Assist:"
                            color: Qt.alpha(configScroll.themeForeground, 0.72)
                            font.pixelSize: 11
                        }
                        RemoteButton {
                            labelText: "Top Menu"
                            implicitHeight: 28; labelSize: 11
                            fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                            accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                            onTriggered: configScroll.sendRemoteRequested("top_menu")
                        }
                        RemoteButton {
                            iconText: "󰍜"; labelText: "Menu"
                            implicitHeight: 28; iconSize: 12; labelSize: 11
                            fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                            accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                            onTriggered: configScroll.sendRemoteRequested("menu")
                        }
                        RemoteButton {
                            labelText: "OK"
                            implicitHeight: 28; labelSize: 11
                            fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                            accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                            onTriggered: configScroll.sendRemoteRequested("select")
                        }
                        Item { Layout.fillWidth: true }
                        RemoteButton {
                            iconText: "󰌷"
                            labelText: configScroll.dmapPaired ? "DMAP Paired ✓" : "Pair DMAP"
                            active: configScroll.dmapPaired
                            implicitHeight: 28; iconSize: 12; labelSize: 11
                            fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                            accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                            onTriggered: configScroll.startPairingRequested("DMAP")
                        }
                        RemoteButton {
                            labelText: "Open D-Pad"
                            emphasized: true
                            implicitHeight: 28; labelSize: 11
                            fillColor: configScroll.themeAccent; hoverColor: configScroll.surfaceHover
                            accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.themeAccent
                            onTriggered: configScroll.openControlsRequested("remote")
                        }
                    }
                }

                // ---------------------------------------------------------
                // MODERN tvOS (Apple TV HD 4th Gen & Apple TV 4K 1st–3rd Gen)
                // ---------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !configScroll.isLegacyGuide
                    spacing: 10

                    // Easiest method callout (Proximity / QR)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: tvosTipCol.implicitHeight + 16
                        radius: 8
                        color: Qt.alpha(configScroll.themeAccent, 0.14)
                        border.color: Qt.alpha(configScroll.themeAccent, 0.42)

                        ColumnLayout {
                            id: tvosTipCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 4

                            PlainText {
                                Layout.fillWidth: true
                                text: configScroll.effectiveFamily === "tvos_hd"
                                    ? "Easiest Way on Apple TV HD (4th Gen · tvOS) — iPhone Proximity or Companion Keyboard"
                                    : "Easiest Way on Apple TV 4K (tvOS) — iPhone Proximity / QR Sign-In or Companion Keyboard"
                                color: configScroll.themeAccent
                                font.pixelSize: 12; font.bold: true
                                wrapMode: Text.WordWrap
                            }
                            PlainText {
                                Layout.fillWidth: true
                                text: "Option A (Zero Typing): Open Settings → Users and Accounts → Default User (or Add New User), choose 'Sign In with Device', and approve on your nearby iPhone/iPad.\n"
                                    + "Option B (Type From This Computer): Pair the Companion protocol below, open Settings on the TV, focus the Apple ID email field, and send your email directly from OmaTVMote!"
                                color: configScroll.themeForeground
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    // Companion Pairing & Direct TV Keyboard Assist
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: tvosAssistCol.implicitHeight + 16
                        radius: 8
                        color: configScroll.surfaceRaised
                        border.color: configScroll.surfaceBorder

                        ColumnLayout {
                            id: tvosAssistCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                PlainText {
                                    Layout.fillWidth: true
                                    text: "Live tvOS Remote Sign-In Assist (Companion Protocol)"
                                    color: configScroll.themeForeground
                                    font.pixelSize: 12; font.bold: true
                                }
                                PlainText {
                                    text: "TV Keyboard: " + configScroll.keyboardFocus
                                    color: configScroll.keyboardFocus === "Focused" ? configScroll.themeAccent : configScroll.themeMuted
                                    font.pixelSize: 10
                                }
                                RemoteButton {
                                    iconText: "󰌷"
                                    labelText: configScroll.companionPaired ? "Companion Paired ✓" : "Pair Companion"
                                    active: configScroll.companionPaired
                                    emphasized: !configScroll.companionPaired && configScroll.connected
                                    implicitHeight: 26; iconSize: 12; labelSize: 10
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: configScroll.startPairingRequested("Companion")
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                TextField {
                                    id: appleIdInput
                                    Layout.fillWidth: true
                                    placeholderText: "Apple Account email (sent straight to TV keyboard — never saved)"
                                    color: configScroll.themeForeground
                                    placeholderTextColor: configScroll.themeMuted
                                    font.pixelSize: 12
                                    background: Rectangle {
                                        radius: 6; color: configScroll.surfaceBase
                                        border.color: appleIdInput.activeFocus ? configScroll.themeAccent : configScroll.surfaceBorder
                                    }
                                    Keys.onEscapePressed: function(event) { configScroll.refocusRequested(); event.accepted = true }
                                    onAccepted: {
                                        if (text.length > 0) configScroll.sendKeyboardRequested("set", text)
                                        configScroll.refocusRequested()
                                    }
                                }

                                RemoteButton {
                                    labelText: "Send to TV"
                                    featureSupported: configScroll.textSetSupported
                                    implicitHeight: 32; labelSize: 11
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: {
                                        if (appleIdInput.text.length > 0) configScroll.sendKeyboardRequested("set", appleIdInput.text)
                                        configScroll.refocusRequested()
                                    }
                                }

                                RemoteButton {
                                    labelText: "Clear TV"
                                    featureSupported: configScroll.textSetSupported
                                    implicitHeight: 32; labelSize: 11
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeWarning; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: { configScroll.sendKeyboardRequested("clear", ""); configScroll.refocusRequested() }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                RemoteButton {
                                    iconText: "󰒓"; labelText: "Open TV Settings"
                                    featureSupported: configScroll.launchAppSupported
                                    implicitHeight: 28; iconSize: 12; labelSize: 11
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: configScroll.launchAppRequested("com.apple.TVSettings")
                                }
                                RemoteButton {
                                    iconText: "󰋜"; labelText: "Home"
                                    implicitHeight: 28; iconSize: 12; labelSize: 11
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: configScroll.sendRemoteRequested("home")
                                }
                                RemoteButton {
                                    iconText: "󰍜"; labelText: "Menu"
                                    implicitHeight: 28; iconSize: 12; labelSize: 11
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: configScroll.sendRemoteRequested("menu")
                                }
                                Item { Layout.fillWidth: true }
                                RemoteButton {
                                    iconText: "󰀄"; labelText: "Load TV Accounts"
                                    featureSupported: configScroll.accountsSupported
                                    implicitHeight: 28; iconSize: 12; labelSize: 11
                                    fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                    accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                    onTriggered: configScroll.loadAccountsRequested()
                                }
                            }

                            // Loaded tvOS User Accounts
                            Flow {
                                Layout.fillWidth: true
                                visible: configScroll.accountsList.length > 0
                                spacing: 6

                                Repeater {
                                    model: configScroll.accountsList
                                    RemoteButton {
                                        required property var modelData
                                        iconText: "󰀄"
                                        labelText: String(modelData.name || modelData.identifier || "")
                                        implicitHeight: 28; iconSize: 12; labelSize: 11
                                        fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                        accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                        onTriggered: configScroll.switchAccountRequested(modelData.identifier)
                                    }
                                }
                            }
                        }
                    }

                    // Per-Service Apple Account Checklist for tvOS
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: tvosChecklistCol.implicitHeight + 16
                        radius: 8
                        color: configScroll.surfaceRaised
                        border.color: configScroll.surfaceBorder

                        ColumnLayout {
                            id: tvosChecklistCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 5

                            PlainText {
                                Layout.fillWidth: true
                                text: "tvOS Apple Account Checklist"
                                color: configScroll.themeAccent
                                font.pixelSize: 12; font.bold: true
                            }
                            PlainText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: configScroll.themeForeground
                                font.pixelSize: 11
                                text: "• Default User & Multi-User: Settings → Users and Accounts → Default User / Add New User.\n"
                                    + "• Separate Store Account: You can assign a distinct Apple Account under Media & Purchases while keeping your main account for iCloud/Photos.\n"
                                    + "• Home Sharing: Settings → Users and Accounts → Home Sharing → Turn On Home Sharing.\n"
                                    + "• Fast Profile Switching: Hold the TV/Home button (Control Center) or switch profiles right above via Companion."
                            }
                        }
                    }
                }

                // Inline Active Pairing Prompt (when started right from Config tab!)
                Rectangle {
                    Layout.fillWidth: true
                    visible: configScroll.pairingActive
                    implicitHeight: cfgPairCol.implicitHeight + 16
                    radius: 8
                    color: Qt.alpha(configScroll.themeAccent, 0.14)
                    border.color: configScroll.themeAccent

                    ColumnLayout {
                        id: cfgPairCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 8

                        PlainText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: configScroll.themeAccent
                            font.pixelSize: 12; font.bold: true
                            text: configScroll.pairingDeviceProvidesPin
                                ? ("Pairing " + configScroll.pairingProtocol + " with " + configScroll.pairingDeviceName + " — enter the 4-digit PIN displayed on your Apple TV:")
                                : ("Pairing " + configScroll.pairingProtocol + " with " + configScroll.pairingDeviceName + " — on your Apple TV open Settings → Remotes and enter PIN " + configScroll.pairingGeneratedPin + ", then click Finish:")
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            TextField {
                                id: configPairPinInput
                                Layout.preferredWidth: 160
                                visible: configScroll.pairingDeviceProvidesPin
                                placeholderText: "4-digit PIN on TV"
                                color: configScroll.themeForeground
                                placeholderTextColor: configScroll.themeMuted
                                font.pixelSize: 13
                                background: Rectangle {
                                    radius: 6; color: configScroll.surfaceRaised
                                    border.color: configPairPinInput.activeFocus ? configScroll.themeAccent : configScroll.surfaceBorder
                                }
                                Keys.onEscapePressed: function(event) { configScroll.refocusRequested(); event.accepted = true }
                                onAccepted: {
                                    configScroll.finishPairingRequested(text)
                                    text = ""
                                    configScroll.refocusRequested()
                                }
                            }

                            RemoteButton {
                                iconText: "󰄬"; labelText: "Finish Pairing"
                                emphasized: true
                                implicitHeight: 30; iconSize: 12; labelSize: 11
                                fillColor: configScroll.themeAccent; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.themeAccent
                                onTriggered: {
                                    configScroll.finishPairingRequested(configPairPinInput.text)
                                    configPairPinInput.text = ""
                                    configScroll.refocusRequested()
                                }
                            }

                            RemoteButton {
                                iconText: "󰅖"; labelText: "Cancel"
                                implicitHeight: 30; iconSize: 12; labelSize: 11
                                fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeUrgent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: {
                                    configPairPinInput.text = ""
                                    configScroll.cancelPairingRequested()
                                    configScroll.refocusRequested()
                                }
                            }
                        }
                    }
                }
            }
        }

        // =============================================================
        // 3) GUIDED APPLE TV FACTORY RESET (GENERATION-AWARE)
        // =============================================================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: factoryCol.implicitHeight + 20
            radius: 10
            color: configScroll.surfaceBase
            border.color: Qt.alpha(configScroll.themeUrgent, 0.35)

            ColumnLayout {
                id: factoryCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    PlainText {
                        text: "󰑐"
                        color: configScroll.themeUrgent
                        font.pixelSize: 15
                    }
                    PlainText {
                        Layout.fillWidth: true
                        text: "Apple TV Factory Reset Assistant"
                        color: configScroll.themeForeground
                        font.pixelSize: 13; font.bold: true
                    }
                    Rectangle {
                        radius: 4
                        color: Qt.alpha(configScroll.themeUrgent, 0.16)
                        border.color: Qt.alpha(configScroll.themeUrgent, 0.45)
                        implicitWidth: rstTag.implicitWidth + 10
                        implicitHeight: rstTag.implicitHeight + 4
                        PlainText {
                            id: rstTag
                            anchors.centerIn: parent
                            text: configScroll.isLegacyGuide ? "Gen 2 / 3 Legacy" : "tvOS (HD / 4K)"
                            color: configScroll.themeUrgent
                            font.pixelSize: 9; font.bold: true
                        }
                    }
                }

                PlainText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: Qt.alpha(configScroll.themeForeground, 0.78)
                    font.pixelSize: 11
                    text: "Apple does not expose a network wipe/reset API over AirPlay, DMAP, or Companion — factory resets must be confirmed on the TV screen."
                }

                // Legacy Gen 2/3 Factory Reset path
                Rectangle {
                    Layout.fillWidth: true
                    visible: configScroll.isLegacyGuide
                    implicitHeight: legacyResetCol.implicitHeight + 14
                    radius: 8
                    color: configScroll.surfaceRaised
                    border.color: configScroll.surfaceBorder

                    ColumnLayout {
                        id: legacyResetCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        PlainText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: configScroll.themeForeground
                            font.pixelSize: 11
                            text: "1. Open Settings → General → Reset on your Apple TV.\n"
                                + "2. Choose one:\n"
                                + "   • Reset All Settings — fast local wipe back to factory defaults (keeps current ATV SW).\n"
                                + "   • Restore — erases everything and downloads the latest firmware over the internet.\n"
                                + "3. Confirm on-screen and keep power connected until the Apple TV reboots."
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            RemoteButton {
                                labelText: "Top Menu"
                                implicitHeight: 28; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.sendRemoteRequested("top_menu")
                            }
                            RemoteButton {
                                iconText: "󰍜"; labelText: "Menu"
                                implicitHeight: 28; iconSize: 12; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.sendRemoteRequested("menu")
                            }
                            RemoteButton {
                                labelText: "OK"
                                implicitHeight: 28; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.sendRemoteRequested("select")
                            }
                            Item { Layout.fillWidth: true }
                            RemoteButton {
                                labelText: "Open D-Pad"
                                implicitHeight: 28; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.openControlsRequested("remote")
                            }
                        }
                    }
                }

                // Modern tvOS HD / 4K Factory Reset path
                Rectangle {
                    Layout.fillWidth: true
                    visible: !configScroll.isLegacyGuide
                    implicitHeight: tvosResetCol.implicitHeight + 14
                    radius: 8
                    color: configScroll.surfaceRaised
                    border.color: configScroll.surfaceBorder

                    ColumnLayout {
                        id: tvosResetCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        PlainText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: configScroll.themeForeground
                            font.pixelSize: 11
                            text: "1. Open Settings → System → Reset on your Apple TV (or click Open TV Settings below).\n"
                                + "2. Choose one:\n"
                                + "   • Reset — fast local wipe back to factory defaults (no internet required).\n"
                                + "   • Reset and Update — wipes all data and installs the latest tvOS.\n"
                                + "3. Confirm on-screen and keep power connected until setup finishes."
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            RemoteButton {
                                iconText: "󰒓"; labelText: "Open TV Settings"
                                featureSupported: configScroll.launchAppSupported
                                implicitHeight: 28; iconSize: 12; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.launchAppRequested("com.apple.TVSettings")
                            }
                            RemoteButton {
                                iconText: "󰋜"; labelText: "Home"
                                implicitHeight: 28; iconSize: 12; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.sendRemoteRequested("home")
                            }
                            Item { Layout.fillWidth: true }
                            RemoteButton {
                                labelText: "Open D-Pad"
                                implicitHeight: 28; labelSize: 11
                                fillColor: configScroll.surfaceBase; hoverColor: configScroll.surfaceHover
                                accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                                onTriggered: configScroll.openControlsRequested("remote")
                            }
                        }
                    }
                }
            }
        }

        // =============================================================
        // 4) RESET OMATVMOTE DEFAULTS & FORGET DEVICE PAIRING
        // =============================================================
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: localResetCol.implicitHeight + 20
            radius: 10
            color: configScroll.surfaceBase
            border.color: configScroll.surfaceBorder

            ColumnLayout {
                id: localResetCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                PlainText {
                    text: "OmaTVMote & Local Pairing Reset"
                    color: configScroll.themeForeground
                    font.pixelSize: 13; font.bold: true
                }

                PlainText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: Qt.alpha(configScroll.themeForeground, 0.74)
                    font.pixelSize: 11
                    text: "Clear stored pairing credentials for the selected Apple TV from ~/.pyatv.conf, or reset OmaTVMote's own saved hosts, window geometry, and UI preferences back to factory defaults."
                }

                // Forget selected device pairing row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    PlainText {
                        Layout.fillWidth: true
                        text: configScroll.activeDevice
                            ? ("Forget pairing for " + String(configScroll.activeDevice.name || configScroll.activeDevice.address) + " (~/.pyatv.conf)")
                            : "Forget selected device pairing (~/.pyatv.conf)"
                        color: configScroll.themeForeground
                        font.pixelSize: 11
                    }

                    RemoteButton {
                        visible: !configScroll.confirmForgetArmed
                        labelText: "Forget Pairing"
                        featureSupported: configScroll.activeDevice !== null
                        implicitHeight: 28; labelSize: 11
                        fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeWarning; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                        onTriggered: {
                            if (configScroll.activeDevice) configScroll.confirmForgetArmed = true
                            configScroll.refocusRequested()
                        }
                    }

                    RemoteButton {
                        visible: configScroll.confirmForgetArmed
                        labelText: "Confirm Forget"
                        emphasized: true
                        implicitHeight: 28; labelSize: 11
                        fillColor: configScroll.themeUrgent; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeUrgent; textColor: configScroll.themeForeground; borderColor: configScroll.themeUrgent
                        onTriggered: {
                            configScroll.confirmForgetArmed = false
                            configScroll.forgetDeviceRequested()
                            configScroll.refocusRequested()
                        }
                    }

                    RemoteButton {
                        visible: configScroll.confirmForgetArmed
                        labelText: "Cancel"
                        implicitHeight: 28; labelSize: 11
                        fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                        onTriggered: { configScroll.confirmForgetArmed = false; configScroll.refocusRequested() }
                    }
                }

                // Reset OmaTVMote UI & saved hosts to factory defaults
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    PlainText {
                        Layout.fillWidth: true
                        text: "Reset OmaTVMote to factory defaults (saved hosts, zoom, skip interval, window size)"
                        color: configScroll.themeForeground
                        font.pixelSize: 11
                    }

                    RemoteButton {
                        visible: !configScroll.confirmResetDefaultsArmed
                        labelText: "Reset to Factory Defaults"
                        implicitHeight: 28; labelSize: 11
                        fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeUrgent; textColor: configScroll.themeUrgent; borderColor: Qt.alpha(configScroll.themeUrgent, 0.5)
                        onTriggered: { configScroll.confirmResetDefaultsArmed = true; configScroll.refocusRequested() }
                    }

                    RemoteButton {
                        visible: configScroll.confirmResetDefaultsArmed
                        labelText: "Confirm Reset"
                        emphasized: true
                        implicitHeight: 28; labelSize: 11
                        fillColor: configScroll.themeUrgent; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeUrgent; textColor: configScroll.themeForeground; borderColor: configScroll.themeUrgent
                        onTriggered: {
                            configScroll.confirmResetDefaultsArmed = false
                            configScroll.resetPluginDefaultsRequested()
                            configScroll.refocusRequested()
                        }
                    }

                    RemoteButton {
                        visible: configScroll.confirmResetDefaultsArmed
                        labelText: "Cancel"
                        implicitHeight: 28; labelSize: 11
                        fillColor: configScroll.surfaceRaised; hoverColor: configScroll.surfaceHover
                        accentColor: configScroll.themeAccent; textColor: configScroll.themeForeground; borderColor: configScroll.surfaceBorder
                        onTriggered: { configScroll.confirmResetDefaultsArmed = false; configScroll.refocusRequested() }
                    }
                }
            }
        }

        Item { height: 12 }
    }
}

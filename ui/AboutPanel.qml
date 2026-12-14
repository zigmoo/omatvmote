import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: aboutScroll
    focusPolicy: Qt.NoFocus
    clip: true
    contentWidth: availableWidth

    property var aboutData: null
    property bool loadingAbout: false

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

    readonly property var git: aboutData && aboutData.git ? aboutData.git : ({})
    readonly property var pyDeps: aboutData && aboutData.python_dependencies ? aboutData.python_dependencies : []
    readonly property var sysDeps: aboutData && aboutData.system_dependencies ? aboutData.system_dependencies : []

    function val(v, fallback) {
        var s = (v === undefined || v === null) ? "" : String(v).trim()
        return s.length > 0 ? s : (fallback !== undefined ? fallback : "—")
    }

    function repoRows() {
        var rows = [
            { k: "Plugin ID", v: val(aboutData ? aboutData.id : "moo.omatvmote") },
            { k: "Version", v: val(aboutData ? aboutData.version : "0.1.0") },
            { k: "Repository Path", v: val(git.repo_path || (aboutData ? aboutData.plugin_path : "")) },
            { k: "Branch", v: git.is_repo ? val(git.branch) : "Not initialized as a Git repo" },
            { k: "Number of Commits", v: git.is_repo ? String(git.commit_count || 0) : "—" },
            { k: "Current Commit", v: git.is_repo
                ? (val(git.commit_short) + (git.commit_full ? ("  (" + git.commit_full + ")") : ""))
                : "—" },
            { k: "Commit Subject", v: git.is_repo ? val(git.commit_subject) : "—" },
            { k: "Commit Date", v: git.is_repo ? val(git.commit_date) : "—" },
            { k: "Working Tree", v: git.is_repo
                ? (git.dirty ? ("Modified (" + String(git.dirty_count || 0) + " pending change" + ((git.dirty_count || 0) === 1 ? "" : "s") + ")") : "Clean")
                : "—" }
        ]
        var rems = git.remotes || []
        if (rems.length > 0) {
            var remStr = []
            for (var i = 0; i < rems.length; i++)
                remStr.push(String(rems[i].name) + " → " + String(rems[i].url))
            rows.push({ k: "Remotes", v: remStr.join("\n") })
        } else {
            rows.push({ k: "Remotes", v: "Local DIL repository (no remote configured)" })
        }
        return rows
    }

    function authorRows() {
        var taskId = val(aboutData ? aboutData.dil_task_id : "DIL-A3731", "DIL-A3731")
        var taskUrl = aboutData && aboutData.dil_task_url ? String(aboutData.dil_task_url) : ""
        return [
            { k: "Author", v: val(aboutData ? aboutData.author : "Jason Benjamin Ziegler Sr") },
            { k: "License", v: val(aboutData ? aboutData.license : "Apache-2.0") },
            { k: "DIL Project", v: "MooLab (moolab)" },
            { k: "DIL Task ID", v: taskUrl ? (taskId + "  (" + taskUrl + ")") : taskId },
            { k: "Target Desktop", v: "Omarchy Shell (third-party plugin · id: moo.omatvmote)" },
            { k: "Omarchy Symlink", v: "~/.config/omarchy/plugins/moo.omatvmote -> ~/dil/plugins/omatvmote" }
        ]
    }

    component AboutKeyValueTable: ColumnLayout {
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
                color: index % 2 === 0 ? aboutScroll.surfaceRaised : "transparent"

                RowLayout {
                    id: kvRow
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    anchors.topMargin: 5
                    anchors.bottomMargin: 5
                    spacing: 12

                    PlainText {
                        Layout.preferredWidth: 155
                        text: String(modelData.k || "")
                        color: Qt.alpha(aboutScroll.themeForeground, 0.68)
                        font.pixelSize: 11
                        font.bold: true
                    }
                    PlainText {
                        Layout.fillWidth: true
                        text: String(modelData.v || "—")
                        color: aboutScroll.themeForeground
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
            text: "Nav: ↑↓ / jk = Scroll · Ctrl+d/u / PgDn/PgUp = Page · g / Shift+G = Top/Bottom · r = Refresh · ←→ / hl / Tab / Alt+1-3 = Tabs"
            color: Qt.alpha(aboutScroll.themeForeground, 0.62)
            font.pixelSize: 10
            wrapMode: Text.WordWrap
        }

        // 1) Hero Header Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroCol.implicitHeight + 20
            radius: 10
            color: aboutScroll.surfaceBase
            border.color: Qt.alpha(aboutScroll.themeAccent, 0.45)

            ColumnLayout {
                id: heroCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 10
                        color: Qt.alpha(aboutScroll.themeAccent, 0.16)
                        border.color: Qt.alpha(aboutScroll.themeAccent, 0.5)
                        PlainText {
                            anchors.centerIn: parent
                            text: "󰻅"
                            color: aboutScroll.themeAccent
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
                                text: aboutScroll.val(aboutScroll.aboutData ? aboutScroll.aboutData.name : "OmaTVMote")
                                color: aboutScroll.themeForeground
                                font.pixelSize: 16; font.bold: true
                            }
                            Rectangle {
                                radius: 4
                                color: Qt.alpha(aboutScroll.themeAccent, 0.18)
                                border.color: Qt.alpha(aboutScroll.themeAccent, 0.45)
                                implicitWidth: verBadge.implicitWidth + 10
                                implicitHeight: verBadge.implicitHeight + 4
                                PlainText {
                                    id: verBadge
                                    anchors.centerIn: parent
                                    text: "v" + aboutScroll.val(aboutScroll.aboutData ? aboutScroll.aboutData.version : "0.1.0")
                                    color: aboutScroll.themeAccent
                                    font.pixelSize: 10; font.bold: true
                                }
                            }
                            Rectangle {
                                radius: 4
                                color: Qt.alpha(aboutScroll.themeForeground, 0.1)
                                border.color: aboutScroll.surfaceBorder
                                implicitWidth: licBadge.implicitWidth + 10
                                implicitHeight: licBadge.implicitHeight + 4
                                PlainText {
                                    id: licBadge
                                    anchors.centerIn: parent
                                    text: aboutScroll.val(aboutScroll.aboutData ? aboutScroll.aboutData.license : "Apache-2.0")
                                    color: Qt.alpha(aboutScroll.themeForeground, 0.82)
                                    font.pixelSize: 10
                                }
                            }
                            Rectangle {
                                radius: 4
                                color: Qt.alpha(aboutScroll.themeWarning, 0.16)
                                border.color: Qt.alpha(aboutScroll.themeWarning, 0.45)
                                implicitWidth: taskBadge.implicitWidth + 10
                                implicitHeight: taskBadge.implicitHeight + 4
                                PlainText {
                                    id: taskBadge
                                    anchors.centerIn: parent
                                    text: aboutScroll.val(aboutScroll.aboutData ? aboutScroll.aboutData.dil_task_id : "DIL-A3731", "DIL-A3731")
                                    color: aboutScroll.themeWarning
                                    font.pixelSize: 10; font.bold: true
                                }
                            }
                        }

                        PlainText {
                            Layout.fillWidth: true
                            text: "By " + aboutScroll.val(aboutScroll.aboutData ? aboutScroll.aboutData.author : "Jason Benjamin Ziegler Sr")
                            color: Qt.alpha(aboutScroll.themeForeground, 0.78)
                            font.pixelSize: 11
                        }
                    }

                    RemoteButton {
                        iconText: "󰑐"; labelText: aboutScroll.loadingAbout ? "Loading…" : "Refresh"
                        implicitHeight: 30; iconSize: 13; labelSize: 11
                        fillColor: aboutScroll.surfaceRaised; hoverColor: aboutScroll.surfaceHover
                        accentColor: aboutScroll.themeAccent; textColor: aboutScroll.themeForeground; borderColor: aboutScroll.surfaceBorder
                        onTriggered: aboutScroll.refreshRequested()
                    }
                }

                PlainText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: aboutScroll.val(
                        aboutScroll.aboutData ? aboutScroll.aboutData.description : "",
                        "Floating Apple TV remote control surface powered by pyatv for the Omarchy desktop."
                    )
                    color: Qt.alpha(aboutScroll.themeForeground, 0.84)
                    font.pixelSize: 11
                }
            }
        }

        // 2) Repository & Git Information Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: repoCol.implicitHeight + 20
            radius: 10
            color: aboutScroll.surfaceBase
            border.color: aboutScroll.surfaceBorder

            ColumnLayout {
                id: repoCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                PlainText {
                    text: "Repository & Commit Information"
                    color: aboutScroll.themeAccent
                    font.pixelSize: 12; font.bold: true
                }
                AboutKeyValueTable { rows: aboutScroll.repoRows() }
            }
        }

        // 3) Author & Licensing Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: authorCol.implicitHeight + 20
            radius: 10
            color: aboutScroll.surfaceBase
            border.color: aboutScroll.surfaceBorder

            ColumnLayout {
                id: authorCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    PlainText {
                        text: "Author & Licensing"
                        color: aboutScroll.themeAccent
                        font.pixelSize: 12; font.bold: true
                    }
                    Item { Layout.fillWidth: true }
                    RemoteButton {
                        visible: aboutScroll.aboutData && aboutScroll.aboutData.dil_task_url && String(aboutScroll.aboutData.dil_task_url).length > 0
                        iconText: "󰌷"
                        labelText: "Open " + aboutScroll.val(aboutScroll.aboutData ? aboutScroll.aboutData.dil_task_id : "DIL-A3731", "DIL-A3731") + " in Revelator"
                        implicitHeight: 26; iconSize: 12; labelSize: 10
                        fillColor: aboutScroll.surfaceRaised; hoverColor: aboutScroll.surfaceHover
                        accentColor: aboutScroll.themeAccent; textColor: aboutScroll.themeForeground; borderColor: aboutScroll.surfaceBorder
                        onTriggered: Qt.openUrlExternally(String(aboutScroll.aboutData.dil_task_url))
                    }
                }
                AboutKeyValueTable { rows: aboutScroll.authorRows() }
            }
        }

        // 4) Runtime & Dependencies Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: depsCol.implicitHeight + 20
            radius: 10
            color: aboutScroll.surfaceBase
            border.color: aboutScroll.surfaceBorder

            ColumnLayout {
                id: depsCol
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                PlainText {
                    text: "Runtime & Dependencies"
                    color: aboutScroll.themeAccent
                    font.pixelSize: 12; font.bold: true
                }

                AboutKeyValueTable {
                    rows: [
                        { k: "Python Runtime", v: aboutScroll.aboutData ? ("Python " + aboutScroll.val(aboutScroll.aboutData.python_version) + "  (" + aboutScroll.val(aboutScroll.aboutData.python_executable) + ")") : "—" },
                        { k: "pyatv Library", v: aboutScroll.aboutData ? ("pyatv " + aboutScroll.val(aboutScroll.aboutData.pyatv_version) + " (MIT License)") : "—" }
                    ]
                }

                // Python dependency chips
                PlainText {
                    text: "Python Packages"
                    color: Qt.alpha(aboutScroll.themeForeground, 0.72)
                    font.pixelSize: 11; font.bold: true
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: aboutScroll.pyDeps
                        Rectangle {
                            required property var modelData
                            readonly property bool ok: modelData.status === "installed"
                            radius: 5
                            color: Qt.alpha(ok ? aboutScroll.themeAccent : aboutScroll.themeUrgent, 0.14)
                            border.color: Qt.alpha(ok ? aboutScroll.themeAccent : aboutScroll.themeUrgent, 0.4)
                            implicitWidth: pyDepLbl.implicitWidth + 12
                            implicitHeight: pyDepLbl.implicitHeight + 6

                            PlainText {
                                id: pyDepLbl
                                anchors.centerIn: parent
                                text: String(modelData.name || "") + (ok ? (" " + String(modelData.version || "")) : " (missing)")
                                color: ok ? aboutScroll.themeAccent : aboutScroll.themeUrgent
                                font.pixelSize: 10
                            }
                        }
                    }
                }

                // System / Shell Dependencies
                PlainText {
                    text: "System & Shell Tools"
                    color: Qt.alpha(aboutScroll.themeForeground, 0.72)
                    font.pixelSize: 11; font.bold: true
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: aboutScroll.sysDeps
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: sysRow.implicitHeight + 10
                            radius: 6
                            color: aboutScroll.surfaceRaised
                            border.color: aboutScroll.surfaceBorder

                            RowLayout {
                                id: sysRow
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                anchors.topMargin: 5
                                anchors.bottomMargin: 5
                                spacing: 8

                                PlainText {
                                    text: modelData.available ? "✓" : "×"
                                    color: modelData.available ? aboutScroll.themeAccent : aboutScroll.themeUrgent
                                    font.pixelSize: 12; font.bold: true
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    PlainText {
                                        text: String(modelData.name || "") + (modelData.version ? ("  ·  " + String(modelData.version)) : "")
                                        color: aboutScroll.themeForeground
                                        font.pixelSize: 11; font.bold: true
                                    }
                                    PlainText {
                                        Layout.fillWidth: true
                                        text: String(modelData.role || "") + (modelData.path ? ("  (" + String(modelData.path) + ")") : "")
                                        color: Qt.alpha(aboutScroll.themeForeground, 0.68)
                                        font.pixelSize: 10
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Item { height: 12 }
    }
}

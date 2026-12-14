import QtQuick
import QtQuick.Layouts
import QtMultimedia
import qs.Ui as Ui

Rectangle {
    id: root
    objectName: "inlineCastPreviewCard"

    property bool active: false
    property string streamUrl: ""
    property string snapshotUrl: ""
    property string sourceLabel: ""
    property string resolution: ""
    property int fps: 30
    property bool muted: true

    property color themeForeground: "#e9ecef"
    property color themeAccent: "#93c5aa"
    property color themeWarning: "#edb17a"
    property color themeMuted: "#8d99ae"
    property color surfaceBase: "#1e2430"
    property color surfaceRaised: "#262e3d"
    property color surfaceHover: "#313b4d"
    property color surfaceBorder: "#3b4252"

    signal closeRequested()
    signal interactionDone()

    property bool hasStartedPlayback: false
    readonly property bool shouldPlay: active && visible && streamUrl.length > 0
    readonly property string playerStateLabel: {
        if (!shouldPlay) return "Stopped"
        if (player.error !== MediaPlayer.NoError) return "Reconnecting"
        if (player.playbackState === MediaPlayer.PlayingState) {
            if (!hasStartedPlayback && (player.mediaStatus === MediaPlayer.BufferingMedia || player.mediaStatus === MediaPlayer.StalledMedia))
                return "Buffering"
            return "Playing"
        }
        return "Loading"
    }
    readonly property string playerErrorText: player.errorString || ""

    implicitHeight: contentCol.implicitHeight + 14
    radius: 8
    color: root.surfaceRaised
    border.width: 1
    border.color: Qt.alpha(root.themeAccent, 0.45)

    onShouldPlayChanged: {
        if (shouldPlay) {
            hasStartedPlayback = false
            reconnectTimer.stop()
            player.source = ""
            player.source = streamUrl
            player.play()
        } else {
            hasStartedPlayback = false
            reconnectTimer.stop()
            player.stop()
            player.source = ""
        }
    }

    onStreamUrlChanged: {
        if (shouldPlay) {
            reconnectTimer.stop()
            player.source = ""
            player.source = streamUrl
            player.play()
        }
    }

    Timer {
        id: reconnectTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (root.shouldPlay) {
                player.stop()
                player.source = ""
                player.source = root.streamUrl
                player.play()
            }
        }
    }

    AudioOutput {
        id: previewAudio
        muted: root.muted
        volume: 1.0
    }

    MediaPlayer {
        id: player
        audioOutput: previewAudio
        videoOutput: previewVideo
        onErrorOccurred: function(err, errStr) {
            if (root.shouldPlay) reconnectTimer.restart()
        }
        onMediaStatusChanged: {
            if (!root.shouldPlay) return
            if (mediaStatus === MediaPlayer.EndOfMedia || mediaStatus === MediaPlayer.InvalidMedia) {
                reconnectTimer.restart()
            } else if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia) {
                if (playbackState !== MediaPlayer.PlayingState) player.play()
            }
        }
        onPlaybackStateChanged: {
            if (playbackState === MediaPlayer.PlayingState) root.hasStartedPlayback = true
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.fill: parent
        anchors.margins: 7
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                width: 8
                height: 8
                radius: 4
                color: root.playerStateLabel === "Playing"
                    ? "#22c55e"
                    : (root.playerStateLabel === "Reconnecting" ? root.themeWarning : root.themeAccent)
            }

            PlainText {
                text: "Inline Preview · " + root.playerStateLabel
                color: root.themeForeground
                font.pixelSize: 10
                font.bold: true
            }

            PlainText {
                Layout.fillWidth: true
                text: [
                    root.sourceLabel,
                    root.resolution,
                    root.fps + " fps"
                ].filter(function(x) { return x && x.length > 0 }).join(" · ")
                color: root.themeMuted
                font.pixelSize: 10
                elide: Text.ElideRight
            }

            CopyButton {
                objectName: "copySnapshotUrlButton"
                visible: root.snapshotUrl.length > 0
                textToCopy: root.snapshotUrl
                tooltipText: "Copy live frame snapshot URL (" + root.snapshotUrl + ") for agent/CLI inspection"
                iconSize: 12
                fillColor: "transparent"
                hoverColor: root.surfaceHover
                accentColor: root.themeAccent
                textColor: root.themeMuted
                onCopiedDone: root.interactionDone()
            }

            RemoteButton {
                objectName: "inlinePreviewMuteButton"
                iconText: root.muted ? "󰸈" : "󰕾"
                labelText: root.muted ? "Muted" : "Audio"
                active: !root.muted
                implicitHeight: 22
                iconSize: 11
                labelSize: 9
                fillColor: root.surfaceBase
                hoverColor: root.surfaceHover
                borderColor: root.surfaceBorder
                accentColor: root.themeAccent
                textColor: root.themeForeground
                onTriggered: {
                    root.muted = !root.muted
                    root.interactionDone()
                }
            }

            RemoteButton {
                objectName: "inlinePreviewReloadButton"
                iconText: "󰑐"
                implicitWidth: 22
                implicitHeight: 22
                iconSize: 11
                fillColor: root.surfaceBase
                hoverColor: root.surfaceHover
                borderColor: root.surfaceBorder
                accentColor: root.themeAccent
                textColor: root.themeForeground
                onTriggered: {
                    if (root.shouldPlay) {
                        player.stop()
                        player.source = ""
                        player.source = root.streamUrl
                        player.play()
                    }
                    root.interactionDone()
                }
            }

            RemoteButton {
                objectName: "inlinePreviewCloseButton"
                iconText: "󰅖"
                implicitWidth: 22
                implicitHeight: 22
                iconSize: 11
                fillColor: "transparent"
                hoverColor: root.surfaceHover
                borderColor: "transparent"
                accentColor: root.themeAccent
                textColor: root.themeMuted
                onTriggered: {
                    root.closeRequested()
                    root.interactionDone()
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 240
            radius: 6
            color: "#090b0f"
            border.width: 1
            border.color: root.surfaceBorder
            clip: true

            VideoOutput {
                id: previewVideo
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectFit
            }

            Rectangle {
                anchors.centerIn: parent
                visible: root.playerStateLabel !== "Playing"
                radius: 6
                color: Qt.alpha("#090b0f", 0.78)
                border.color: root.surfaceBorder
                implicitWidth: statusOverlayLbl.implicitWidth + 20
                implicitHeight: statusOverlayLbl.implicitHeight + 10

                PlainText {
                    id: statusOverlayLbl
                    anchors.centerIn: parent
                    text: root.playerStateLabel === "Reconnecting"
                        ? ("Reconnecting to live HLS stream…")
                        : ("Buffering live HLS stream…")
                    color: root.themeForeground
                    font.pixelSize: 11
                }
            }
        }
    }
}

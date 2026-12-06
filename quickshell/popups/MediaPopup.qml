pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs
import qs.ui

// Compact MPRIS media player popup opened from the center media pill.
ColumnLayout {
    id: root
    spacing: 12
    readonly property bool wantsKeyboard: false

    property int selectedIndex: -1

    readonly property var players: Mpris.players.values
    readonly property var player: {
        const list = root.players;
        if (!list || list.length === 0) return null;
        if (root.selectedIndex >= 0 && root.selectedIndex < list.length) {
            return list[root.selectedIndex];
        }
        return list.find(p => p.isPlaying) ?? list[0];
    }

    function fmtTime(sec: real): string {
        if (!isFinite(sec) || sec < 0) return "0:00";
        const total = Math.floor(sec);
        const mins = Math.floor(total / 60);
        const rem = total % 60;
        return mins + ":" + (rem < 10 ? "0" + rem : String(rem));
    }

    // Keep track position ticking smoothly while playing.
    Timer {
        interval: 1000
        running: root.player !== null && root.player.isPlaying
        repeat: true
        onTriggered: {
            if (root.player) root.player.positionChanged();
        }
    }

    // ---- player switcher (only shown when 2+ players exist) ---------------
    Flow {
        Layout.fillWidth: true
        spacing: 6
        visible: root.players.length > 1

        Repeater {
            model: root.players
            delegate: Rectangle {
                id: pChip
                required property var modelData
                required property int index
                readonly property bool current: root.player === modelData
                implicitHeight: 24
                implicitWidth: pChipRow.implicitWidth + 16
                radius: 12
                color: current ? Theme.alpha(Theme.accent, 0.2) : (pMa.containsMouse ? Theme.bgHover : Theme.bgSurface)
                border.width: 1
                border.color: current ? Theme.alpha(Theme.accent, 0.5) : Theme.alpha(Theme.borderSubtle, 0.6)

                RowLayout {
                    id: pChipRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        icon: pChip.modelData.isPlaying ? "󰐊" : "󰏤"
                        size: 11
                        color: pChip.current ? Theme.accent : Theme.textMuted
                    }
                    UiText {
                        text: pChip.modelData.identity || "Player"
                        small: true
                        strong: pChip.current
                        color: pChip.current ? Theme.textPrimary : Theme.textSecondary
                        Layout.maximumWidth: 110
                    }
                }
                MouseArea {
                    id: pMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectedIndex = pChip.index
                }
            }
        }
    }

    // ---- empty state ------------------------------------------------------
    UiText {
        visible: root.player === null
        Layout.fillWidth: true
        text: "Nothing playing"
        muted: true
    }

    // ---- artwork + metadata -----------------------------------------------
    RowLayout {
        visible: root.player !== null
        Layout.fillWidth: true
        spacing: 12

        Rectangle {
            Layout.preferredWidth: 68
            Layout.preferredHeight: 68
            radius: Theme.radiusMedium
            color: Theme.bgSurface
            border.width: 1
            border.color: Theme.alpha(Theme.borderSubtle, 0.7)
            clip: true

            Image {
                id: artImg
                anchors.fill: parent
                source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                visible: status === Image.Ready
            }

            Icon {
                anchors.centerIn: parent
                visible: artImg.status !== Image.Ready
                icon: "󰎈"
                size: 26
                color: Theme.accent
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3

            UiText {
                Layout.fillWidth: true
                text: root.player ? (root.player.trackTitle || "Unknown track") : ""
                strong: true
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            UiText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.player ? (root.player.trackArtist || "") : ""
                color: Theme.textSecondary
                small: true
            }

            UiText {
                Layout.fillWidth: true
                visible: text !== ""
                text: {
                    if (!root.player) return "";
                    const parts = [];
                    if (root.player.trackAlbum) parts.push(root.player.trackAlbum);
                    if (root.player.identity) parts.push(root.player.identity);
                    return parts.join(" · ");
                }
                muted: true
                small: true
            }
        }
    }

    // ---- seek bar + timestamps --------------------------------------------
    ColumnLayout {
        visible: root.player !== null && root.player.length > 0
        Layout.fillWidth: true
        spacing: 2

        Slider {
            Layout.fillWidth: true
            enabled: root.player !== null && root.player.canSeek
            value: root.player && root.player.length > 0
                ? Math.max(0, Math.min(1, root.player.position / root.player.length))
                : 0
            wheelStep: 0.02
            onMoved: (v) => {
                if (root.player && root.player.canSeek && root.player.length > 0) {
                    root.player.position = v * root.player.length;
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            UiText {
                text: root.player ? root.fmtTime(root.player.position) : "0:00"
                mono: true
                small: true
                muted: true
            }
            Item { Layout.fillWidth: true }
            UiText {
                text: root.player ? root.fmtTime(root.player.length) : "0:00"
                mono: true
                small: true
                muted: true
            }
        }
    }

    // ---- playback controls ------------------------------------------------
    RowLayout {
        visible: root.player !== null
        Layout.fillWidth: true
        spacing: 8

        Item { Layout.fillWidth: true }

        IconButton {
            visible: root.player !== null && root.player.shuffleSupported
            icon: "󰒟"
            size: 32
            iconSize: 15
            active: root.player !== null && root.player.shuffle
            onClicked: {
                if (root.player && root.player.shuffleSupported) root.player.shuffle = !root.player.shuffle;
            }
        }

        IconButton {
            icon: "󰒮"
            size: 34
            iconSize: 17
            enabled: root.player !== null && root.player.canGoPrevious
            onClicked: if (root.player) root.player.previous()
        }

        Rectangle {
            id: playBtn
            implicitWidth: 42
            implicitHeight: 42
            radius: 21
            color: playMa.containsMouse ? Theme.alpha(Theme.accent, 0.88) : Theme.accent
            Behavior on color { ColorAnimation { duration: 120 } }

            Icon {
                anchors.centerIn: parent
                icon: root.player && root.player.isPlaying ? "󰏤" : "󰐊"
                size: 19
                color: Theme.bgBase
            }

            MouseArea {
                id: playMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.player && root.player.canTogglePlaying) root.player.togglePlaying()
            }
        }

        IconButton {
            icon: "󰒭"
            size: 34
            iconSize: 17
            enabled: root.player !== null && root.player.canGoNext
            onClicked: if (root.player) root.player.next()
        }

        IconButton {
            visible: root.player !== null && root.player.loopSupported
            readonly property int loopState: root.player ? root.player.loopState : MprisLoopState.None
            icon: loopState === MprisLoopState.Track ? "󰑘" : "󰑖"
            size: 32
            iconSize: 15
            active: loopState !== MprisLoopState.None
            onClicked: {
                if (!root.player || !root.player.loopSupported) return;
                if (root.player.loopState === MprisLoopState.None) root.player.loopState = MprisLoopState.Playlist;
                else if (root.player.loopState === MprisLoopState.Playlist) root.player.loopState = MprisLoopState.Track;
                else root.player.loopState = MprisLoopState.None;
            }
        }

        Item { Layout.fillWidth: true }
    }

    // ---- player volume (if supported) -------------------------------------
    RowLayout {
        visible: root.player !== null && root.player.volumeSupported
        Layout.fillWidth: true
        spacing: 8

        Icon {
            icon: root.player && root.player.volume > 0 ? "󰕾" : "󰝟"
            size: 14
            color: Theme.textMuted
        }
        Slider {
            Layout.fillWidth: true
            value: root.player ? Math.max(0, Math.min(1, root.player.volume)) : 0
            onMoved: (v) => { if (root.player && root.player.volumeSupported) root.player.volume = v; }
        }
        UiText {
            Layout.preferredWidth: 34
            horizontalAlignment: Text.AlignRight
            text: root.player ? Math.round(root.player.volume * 100) + "%" : ""
            mono: true
            small: true
            muted: true
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs
import qs.ui

// MPRIS media player popup opened from the center media pill.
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

    Title { visible: root.player === null; title: I18n.tr("Nothing is playing") }

    // ---- player switcher (only shown when 2+ players exist) ---------------
    Flow {
        Layout.fillWidth: true
        spacing: 6
        visible: root.players.length > 1

        Repeater {
            model: root.players
            delegate: OptionChip {
                required property var modelData
                required property int index
                icon: modelData.isPlaying ? "play_arrow" : "pause"
                label: modelData.identity || I18n.tr("Player")
                on: root.player === modelData
                onToggled: root.selectedIndex = index
            }
        }
    }

    // ---- cover, title -------------------------------------------------------
    RowLayout {
        visible: root.player !== null
        Layout.fillWidth: true
        spacing: 16

        ClippingRectangle {
            Layout.preferredWidth: 104
            Layout.preferredHeight: 104
            radius: Theme.radiusOuter
            color: Theme.primaryContainer

            Image {
                id: artImg
                anchors.fill: parent
                source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
            }
            Icon {
                anchors.centerIn: parent
                visible: artImg.status !== Image.Ready
                icon: "music_note"
                size: 40
                color: Theme.textOnPrimaryContainer
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            UiText {
                Layout.fillWidth: true
                text: root.player ? (root.player.trackTitle || I18n.tr("Unknown track")) : ""
                title: true
                size: 19
                wrapMode: Text.WordWrap
                maximumLineCount: 2
            }
            UiText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.player ? (root.player.trackArtist || "") : ""
            }
            UiText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.player ? [root.player.trackAlbum, root.player.identity].filter(t => t).join(", ") : ""
                muted: true
                size: 13
            }
        }
    }

    // ---- position ------------------------------------------------------------
    Level {
        visible: root.player !== null && root.player.length > 0
        Layout.fillWidth: true
        thickness: 18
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
        visible: root.player !== null && root.player.length > 0
        Layout.fillWidth: true
        Layout.topMargin: -8
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        UiText { Layout.fillWidth: true; text: root.player ? root.fmtTime(root.player.position) : "0:00"; muted: true; size: 13 }
        UiText { text: root.player ? root.fmtTime(root.player.length) : "0:00"; muted: true; size: 13 }
    }

    // ---- playback -------------------------------------------------------------
    RowLayout {
        visible: root.player !== null
        Layout.fillWidth: true
        spacing: 6

        IconButton {
            visible: root.player !== null && root.player.shuffleSupported
            icon: "shuffle"
            size: 44
            active: root.player !== null && root.player.shuffle
            onClicked: {
                if (root.player && root.player.shuffleSupported) root.player.shuffle = !root.player.shuffle;
            }
        }
        IconButton {
            icon: "skip_previous"
            size: 52
            tonal: true
            enabled: root.player !== null && root.player.canGoPrevious
            onClicked: if (root.player) root.player.previous()
        }
        // Round while paused, squarer while playing, like Android's player.
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 52
            radius: root.player && root.player.isPlaying ? 16 : 26
            color: Theme.primary
            Behavior on radius { NumberAnimation { duration: 180 } }
            Rectangle { anchors.fill: parent; radius: parent.radius; color: Theme.textOnPrimary; opacity: playMa.containsMouse ? 0.1 : 0 }
            Icon {
                anchors.centerIn: parent
                icon: root.player && root.player.isPlaying ? "pause" : "play_arrow"
                size: 28
                color: Theme.textOnPrimary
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
            icon: "skip_next"
            size: 52
            tonal: true
            enabled: root.player !== null && root.player.canGoNext
            onClicked: if (root.player) root.player.next()
        }
        IconButton {
            visible: root.player !== null && root.player.loopSupported
            readonly property int loopState: root.player ? root.player.loopState : MprisLoopState.None
            icon: loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
            size: 44
            active: loopState !== MprisLoopState.None
            onClicked: {
                if (!root.player || !root.player.loopSupported) return;
                if (root.player.loopState === MprisLoopState.None) root.player.loopState = MprisLoopState.Playlist;
                else if (root.player.loopState === MprisLoopState.Playlist) root.player.loopState = MprisLoopState.Track;
                else root.player.loopState = MprisLoopState.None;
            }
        }
    }

    // ---- player volume (if supported) -------------------------------------
    Level {
        visible: root.player !== null && root.player.volumeSupported
        Layout.fillWidth: true
        icon: root.player && root.player.volume > 0 ? "volume_up" : "volume_off"
        value: root.player ? root.player.volume : 0
        label: Math.round(value * 100) + "%"
        onMoved: (v) => { if (root.player && root.player.volumeSupported) root.player.volume = v; }
    }
}

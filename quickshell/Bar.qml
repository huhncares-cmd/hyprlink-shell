pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import qs
import qs.ui

PanelWindow {
    id: bar
    required property var targetScreen
    screen: targetScreen

    anchors { top: true; left: true; right: true }
    implicitHeight: Theme.barHeight + 8
    exclusiveZone: Theme.barHeight + 4
    color: "transparent"
    WlrLayershell.namespace: "quickshell-bar"
    WlrLayershell.layer: WlrLayer.Top

    // Look the monitor up by name: Hyprland.monitorFor() keeps a stale object after a
    // monitor is re-applied (lid switch, config reload) and the workspace highlight dies.
    readonly property var monitor: {
        const name = targetScreen ? targetScreen.name : "";
        const mons = Hyprland.monitors.values;
        for (let i = 0; i < mons.length; i++) {
            if (mons[i].name === name) return mons[i];
        }
        return Hyprland.focusedMonitor;
    }
    // Prefer the workspace flagged active on this monitor; the monitor's own activeWorkspace
    // is the fallback (both are refreshed on workspace/monitor events below).
    readonly property int activeWorkspace: {
        const name = monitor ? monitor.name : "";
        const ws = Hyprland.workspaces.values.find(w => w.active && w.monitor && w.monitor.name === name);
        if (ws) return ws.id;
        return monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1;
    }
    readonly property var player: {
        const players = Mpris.players.values;
        return players.find(p => p.isPlaying) ?? (players.length > 0 ? players[0] : null);
    }

    function popupOpen(name: string): bool {
        return Theme.activePopup === name && Theme.activeScreen === bar.targetScreen;
    }
    function toggle(name: string) {
        Theme.togglePopup(name, bar.targetScreen);
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            if (n.startsWith("monitor") || n === "configreloaded") {
                Hyprland.refreshMonitors();
                Hyprland.refreshWorkspaces();
            } else if (n === "workspacev2" || n === "focusedmonv2" || n === "moveworkspacev2") {
                // Cheap safety net: re-read the monitor list so a stale monitor object never
                // keeps showing the old workspace.
                Hyprland.refreshMonitors();
            }
        }
    }

    PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource] }
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Rectangle {
        anchors { fill: parent; topMargin: 6; bottomMargin: 2; leftMargin: 12; rightMargin: 12 }
        radius: Theme.radiusMedium
        color: Theme.alpha(Theme.bgBase, 0.92)
        border.width: 1
        border.color: Theme.alpha(Theme.borderSubtle, 0.8)

        // ---------------------------------------------------------- left
        RowLayout {
            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 10

            BarPill {
                icon: "󰣇"
                iconColor: Theme.accent
                active: Theme.aiSidebarOpen && Theme.aiSidebarScreen === bar.targetScreen
                onClicked: (m) => m.button === Qt.RightButton
                    ? Quickshell.execDetached(["ulauncher-toggle"])
                    : Theme.toggleAiSidebar(bar.targetScreen)
            }

            BarGroup {
                Repeater {
                    model: {
                        const name = bar.monitor ? bar.monitor.name : "";
                        const mons = Hyprland.monitors.values.filter(m =>
                            m.name !== "FALLBACK" && (!m.lastIpcObject || !m.lastIpcObject.mirrorOf || m.lastIpcObject.mirrorOf === "none")
                        );
                        const externals = mons.filter(m => m.name !== "eDP-1");
                        // Main monitor priority matches hyprland.lua: DP-5, DP-3, any external, else eDP-1
                        let mainName = "eDP-1";
                        if (externals.length > 0) {
                            const pref = externals.find(m => m.name === "DP-5")
                                || externals.find(m => m.name === "DP-3")
                                || externals[0];
                            mainName = pref.name;
                        }
                        // Secondary right monitor (8..9) only exists when 2+ externals are connected
                        let secName = "";
                        if (externals.length > 1) {
                            const sec = externals.find(m => m.name === "DP-6" && m.name !== mainName)
                                || externals.find(m => m.name === "DP-4" && m.name !== mainName)
                                || externals.find(m => m.name !== mainName);
                            if (sec) secName = sec.name;
                        }
                        let ids = (name === "eDP-1" && externals.length > 0)
                            ? [6, 7]
                            : (secName !== "" && name === secName)
                                ? [8, 9]
                                : [1, 2, 3, 4, 5];
                        for (const ws of Hyprland.workspaces.values) {
                            if (ws.id > 0 && ws.monitor && ws.monitor.name === name && !ids.includes(ws.id)) ids.push(ws.id);
                        }
                        return ids.sort((a, b) => a - b);
                    }

                    delegate: Item {
                        id: chip
                        required property int modelData
                        readonly property bool current: bar.activeWorkspace === modelData
                        readonly property bool occupied: Hyprland.workspaces.values.some(w => w.id === modelData && w.toplevels.values.length > 0)

                        implicitWidth: current ? 34 : 26
                        implicitHeight: 26
                        Behavior on implicitWidth { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            radius: 13
                            color: chip.current ? Theme.accent : (wsMa.containsMouse ? Theme.bgHover : "transparent")
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }
                        // Icon centres the glyph's ink, so single digits sit exactly in the middle.
                        Icon {
                            anchors.centerIn: parent
                            icon: String(chip.modelData)
                            size: 13
                            font.family: Theme.fontSans
                            font.weight: chip.current || chip.occupied ? Font.DemiBold : Font.Normal
                            color: chip.current ? Theme.bgBase : (chip.occupied ? Theme.textPrimary : Theme.textMuted)
                        }
                        // Dot = workspace has windows.
                        Rectangle {
                            visible: chip.occupied && !chip.current
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
                            width: 4
                            height: 4
                            radius: 2
                            color: Theme.accent
                        }
                        MouseArea {
                            id: wsMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Hyprland.dispatch("hl.dsp.focus({ workspace = " + chip.modelData + " })")
                        }
                    }
                }
            }

            // Active window: app class as a small tag, then the title.
            RowLayout {
                spacing: 8
                visible: !!(Hyprland.activeToplevel && Hyprland.activeToplevel.title)
                readonly property var ipc: Hyprland.activeToplevel && Hyprland.activeToplevel.lastIpcObject ? Hyprland.activeToplevel.lastIpcObject : ({})
                Rectangle {
                    visible: !!parent.ipc.class
                    implicitHeight: 22
                    implicitWidth: appTag.implicitWidth + 16
                    radius: 11
                    color: Theme.alpha(Theme.accent, 0.12)
                    UiText {
                        id: appTag
                        anchors.centerIn: parent
                        text: (parent.parent.ipc.class || "").replace(/^.*\./, "")
                        small: true
                        strong: true
                        color: Theme.accent
                    }
                }
                UiText {
                    Layout.maximumWidth: 320
                    text: Hyprland.activeToplevel && Hyprland.activeToplevel.title ? Hyprland.activeToplevel.title : ""
                    color: Theme.textSecondary
                }
            }
        }

        // -------------------------------------------------------- center
        RowLayout {
            anchors.centerIn: parent
            spacing: 6

            BarGroup {
                BarPill {
                    icon: NotificationStore.dnd ? "󰂛" : "󰃭"
                    iconColor: NotificationStore.dnd ? Theme.warning : (NotificationStore.unreadCount > 0 ? Theme.accent : Theme.textSecondary)
                    label: Qt.locale("en_US").toString(clock.date, "ddd dd MMM  HH:mm")
                    badgeCount: NotificationStore.unreadCount
                    active: bar.popupOpen("calendar")
                    onClicked: (m) => {
                        if (m.button === Qt.RightButton) {
                            NotificationStore.dnd = !NotificationStore.dnd;
                        } else {
                            bar.toggle("calendar");
                        }
                    }
                }

                BarPill {
                    visible: bar.player !== null && bar.player.trackTitle !== ""
                    icon: bar.player && bar.player.isPlaying ? "󰏤" : "󰐊"
                    label: bar.player ? (bar.player.trackArtist ? bar.player.trackTitle + " · " + bar.player.trackArtist : bar.player.trackTitle) : ""
                    active: bar.popupOpen("media")
                    onClicked: (m) => {
                        if (m.button === Qt.LeftButton) bar.toggle("media");
                        else if (m.button === Qt.MiddleButton) bar.player.togglePlaying();
                        else bar.player.next();
                    }
                    onScrolled: (d) => d > 0 ? bar.player.next() : bar.player.previous()
                }
            }
        }

        // --------------------------------------------------------- right
        RowLayout {
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 2

            Repeater {
                model: SystemTray.items
                delegate: Rectangle {
                    id: trayItem
                    required property var modelData
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 13
                    color: trayMa.containsMouse ? Theme.bgHover : "transparent"

                    IconImage {
                        id: trayIcon
                        anchors.centerIn: parent
                        implicitSize: 16
                        source: trayItem.modelData.icon
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: trayIcon
                        source: trayIcon
                        saturation: trayMa.containsMouse ? 0 : -0.8
                        colorization: trayMa.containsMouse ? 0 : 0.5
                        colorizationColor: Theme.textSecondary
                    }
                    MouseArea {
                        id: trayMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (m) => {
                            const item = trayItem.modelData;
                            if (m.button === Qt.LeftButton && !item.onlyMenu) {
                                item.activate();
                            } else if (item.hasMenu) {
                                const pos = trayItem.mapToItem(null, 0, trayItem.height + 4);
                                item.display(bar, Math.round(pos.x), Math.round(pos.y));
                            } else {
                                item.secondaryActivate();
                            }
                        }
                    }
                }
            }

            Item { implicitWidth: 6 }

            // Quick tools: tinted so they stand apart from the passive tray icons.
            BarPill {
                tool: true
                icon: "󰕰"
                active: bar.popupOpen("workspaces")
                onClicked: bar.toggle("workspaces")
            }
            Item { implicitWidth: 4 }
            BarPill {
                tool: true
                icon: "󰅍"
                active: bar.popupOpen("clipboard")
                onClicked: bar.toggle("clipboard")
            }
            Item { implicitWidth: 4 }
            BarPill {
                tool: true
                icon: "󰸉"
                active: bar.popupOpen("wallpaper")
                onClicked: bar.toggle("wallpaper")
            }

            Item { implicitWidth: 8 }

            BarGroup {
                BarPill {
                    readonly property var sink: Pipewire.defaultAudioSink
                    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
                    readonly property int volume: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
                    icon: muted ? "󰝟" : (volume > 50 ? "󰕾" : volume > 0 ? "󰖀" : "󰕿")
                    iconColor: muted ? Theme.danger : Theme.textSecondary
                    label: muted ? "" : volume + "%"
                    active: bar.popupOpen("audio")
                    onClicked: (m) => {
                        if (m.button === Qt.MiddleButton && sink && sink.audio) sink.audio.muted = !sink.audio.muted;
                        else bar.toggle("audio");
                    }
                    onScrolled: (d) => {
                        if (sink && sink.audio) sink.audio.volume = Math.max(0, Math.min(1.2, sink.audio.volume + (d > 0 ? 0.03 : -0.03)));
                    }
                }

                BarPill {
                    readonly property var adapter: Bluetooth.defaultAdapter
                    readonly property var connected: Bluetooth.devices.values.filter(d => d.connected)
                    icon: !adapter || !adapter.enabled ? "󰂲" : (connected.length > 0 ? "󰂱" : "󰂯")
                    label: connected.length > 0 ? (connected[0].name || connected[0].deviceName) : ""
                    active: bar.popupOpen("bluetooth")
                    onClicked: bar.toggle("bluetooth")
                }

                BarPill {
                    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
                    readonly property var network: wifi ? wifi.networks.values.find(n => n.connected) ?? null : null
                    readonly property bool wired: Networking.devices.values.some(d => d.type === DeviceType.Wired && d.connected)
                    icon: wired ? "󰈀" : !Networking.wifiEnabled ? "󰤮" : !network ? "󰤯"
                        : network.signalStrength >= 0.75 ? "󰤨" : network.signalStrength >= 0.5 ? "󰤥" : network.signalStrength >= 0.25 ? "󰤢" : "󰤟"
                    label: wired ? "LAN" : (network ? network.name : "")
                    active: bar.popupOpen("wifi")
                    onClicked: bar.toggle("wifi")
                }

                BarPill {
                    readonly property var battery: UPower.displayDevice
                    readonly property int percent: battery && battery.isPresent ? Math.round(battery.percentage * 100) : 100
                    readonly property bool charging: battery && (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.FullyCharged)
                    icon: charging ? "󰂄" : percent >= 90 ? "󰁹" : percent >= 70 ? "󰂀" : percent >= 50 ? "󰁾" : percent >= 30 ? "󰁼" : percent >= 15 ? "󰁺" : "󰂎"
                    iconColor: charging ? Theme.success : (percent <= 20 ? Theme.danger : Theme.textSecondary)
                    label: percent + "%"
                    active: bar.popupOpen("power")
                    onClicked: bar.toggle("power")
                }
            }
        }
    }
}

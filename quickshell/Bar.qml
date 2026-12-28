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
    exclusiveZone: Theme.barHeight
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

    Item {
        anchors { fill: parent; topMargin: 8; bottomMargin: 8; leftMargin: 12; rightMargin: 12 }

        // ---------------------------------------------------------- left
        RowLayout {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 8

            // Assistant (right click: app launcher), only while it is switched on in HyprLink
            BarIsland {
                visible: Theme.aiEnabled
                BarPill {
                    icon: "chat_bubble"
                    active: Theme.aiSidebarOpen && Theme.aiSidebarScreen === bar.targetScreen
                    onClicked: (m) => m.button === Qt.RightButton
                        ? Quickshell.execDetached(["ulauncher-toggle"])
                        : Theme.toggleAiSidebar(bar.targetScreen)
                }
            }

            BarIsland {
                spacing: 3
                Repeater {
                    model: {
                        const name = bar.monitor ? bar.monitor.name : "";
                        const mons = Hyprland.monitors.values.filter(m =>
                            m.name !== "FALLBACK" && (!m.lastIpcObject || !m.lastIpcObject.mirrorOf || m.lastIpcObject.mirrorOf === "none")
                        );
                        const isBuiltin = (m) => /^(eDP|LVDS)/i.test(m.name || "");
                        const builtin = mons.find(isBuiltin);
                        const externals = mons.filter(m => !isBuiltin(m));
                        // Main monitor priority: first external monitor, else built-in / first monitor
                        let mainName = builtin ? builtin.name : (mons.length > 0 ? mons[0].name : name);
                        if (externals.length > 0) {
                            mainName = externals[0].name;
                        }
                        // Secondary monitor (8..9) when 2+ externals are connected
                        let secName = "";
                        if (externals.length > 1) {
                            const sec = externals.find(m => m.name !== mainName);
                            if (sec) secName = sec.name;
                        }
                        let ids = (builtin && name === builtin.name && externals.length > 0)
                            ? [6, 7]
                            : (secName !== "" && name === secName)
                                ? [8, 9]
                                : [1, 2, 3, 4, 5];
                        for (const ws of Hyprland.workspaces.values) {
                            if (ws.id > 0 && ws.monitor && ws.monitor.name === name && !ids.includes(ws.id)) ids.push(ws.id);
                        }
                        return ids.sort((a, b) => a - b);
                    }

                    // Filled = you are here, raised = has windows, flat = empty.
                    delegate: Rectangle {
                        id: chip
                        required property int modelData
                        readonly property bool current: bar.activeWorkspace === modelData
                        readonly property bool occupied: Hyprland.workspaces.values.some(w => w.id === modelData && w.toplevels.values.length > 0)

                        implicitWidth: current ? 44 : 30
                        implicitHeight: 30
                        radius: 15
                        color: current ? Theme.primary : wsMa.containsMouse ? Theme.containerHighest : occupied ? Theme.containerHigh : "transparent"
                        Behavior on implicitWidth { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                        Behavior on color { ColorAnimation { duration: 140 } }

                        UiText {
                            anchors.centerIn: parent
                            text: String(chip.modelData)
                            strong: chip.current || chip.occupied
                            color: chip.current ? Theme.textOnPrimary : chip.occupied ? Theme.text : Theme.outline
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

            // Active window: app first, then its title.
            BarIsland {
                id: windowIsland
                readonly property var window: Hyprland.activeToplevel
                readonly property string app: window && window.wayland ? (window.wayland.appId || "").replace(/^.*\./, "") : ""
                readonly property string title: window && window.title ? window.title : ""
                visible: title !== ""
                padding: 16
                spacing: 8
                UiText { visible: text !== ""; text: windowIsland.app; strong: true }
                UiText {
                    visible: text.toLowerCase() !== windowIsland.app.toLowerCase()
                    Layout.maximumWidth: 280
                    text: windowIsland.title
                    muted: true
                }
            }
        }

        // -------------------------------------------------------- center
        RowLayout {
            anchors.centerIn: parent
            spacing: 8

            BarIsland {
                BarPill {
                    icon: NotificationStore.dnd ? "notifications_off" : ""
                    detail: Qt.locale("en_US").toString(clock.date, "ddd dd MMM")
                    label: Qt.locale("en_US").toString(clock.date, "HH:mm")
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
            }

            BarIsland {
                visible: bar.player !== null && bar.player.trackTitle !== ""
                BarPill {
                    icon: bar.player && bar.player.isPlaying ? "pause" : "play_arrow"
                    iconColor: Theme.primary
                    label: bar.player ? bar.player.trackTitle : ""
                    maxLabel: 200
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
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8

            BarIsland {
                visible: trayItems.count > 0
                Repeater {
                    id: trayItems
                    model: SystemTray.items
                    delegate: Rectangle {
                        id: trayItem
                        required property var modelData
                        implicitWidth: 30
                        implicitHeight: 30
                        radius: 15
                        color: trayMa.containsMouse ? Theme.containerHighest : "transparent"

                        IconImage {
                            id: trayIcon
                            anchors.centerIn: parent
                            implicitSize: 17
                            source: trayItem.modelData.icon
                            visible: false
                        }
                        MultiEffect {
                            anchors.fill: trayIcon
                            source: trayIcon
                            saturation: trayMa.containsMouse ? 0 : -0.8
                            colorization: trayMa.containsMouse ? 0 : 0.5
                            colorizationColor: Theme.textDim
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
            }

            BarIsland {
                BarPill { icon: "view_carousel"; active: bar.popupOpen("workspaces"); onClicked: bar.toggle("workspaces") }
                BarPill { icon: "content_paste"; active: bar.popupOpen("clipboard"); onClicked: bar.toggle("clipboard") }
                BarPill { icon: "wallpaper"; active: bar.popupOpen("wallpaper"); onClicked: bar.toggle("wallpaper") }
                BarPill { visible: Theme.displayCount > 1; icon: "monitor"; active: bar.popupOpen("displays"); onClicked: bar.toggle("displays") }
            }

            BarIsland {
                BarPill {
                    readonly property var sink: Pipewire.defaultAudioSink
                    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
                    readonly property int volume: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
                    icon: muted ? "volume_off" : volume > 50 ? "volume_up" : volume > 0 ? "volume_down" : "volume_mute"
                    iconColor: muted ? Theme.error : Theme.textDim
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
                    icon: !adapter || !adapter.enabled ? "bluetooth_disabled" : connected.length > 0 ? "bluetooth_connected" : "bluetooth"
                    label: connected.length > 0 ? (connected[0].name || connected[0].deviceName) : ""
                    maxLabel: 120
                    active: bar.popupOpen("bluetooth")
                    onClicked: bar.toggle("bluetooth")
                }

                BarPill {
                    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
                    readonly property var network: wifi ? wifi.networks.values.find(n => n.connected) ?? null : null
                    readonly property bool wired: Networking.devices.values.some(d => d.type === DeviceType.Wired && d.connected)
                    icon: wired ? "lan" : !Networking.wifiEnabled ? "wifi_off" : !network ? "signal_wifi_0_bar" : Theme.wifiIcon(network.signalStrength)
                    label: wired ? "LAN" : (network ? network.name : "")
                    maxLabel: 120
                    active: bar.popupOpen("wifi")
                    onClicked: bar.toggle("wifi")
                }

                BarPill {
                    readonly property var battery: UPower.displayDevice
                    readonly property int percent: battery && battery.isPresent ? Math.round(battery.percentage * 100) : 100
                    readonly property bool charging: battery && (battery.state === UPowerDeviceState.Charging || battery.state === UPowerDeviceState.FullyCharged)
                    icon: Theme.batteryIcon(percent, charging)
                    iconColor: percent <= 20 && !charging ? Theme.error : Theme.textDim
                    label: percent + "%"
                    active: bar.popupOpen("power")
                    onClicked: bar.toggle("power")
                }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs
import qs.ui

ColumnLayout {
    id: root
    spacing: 10
    readonly property bool wantsKeyboard: false

    PwObjectTracker { objects: Pipewire.nodes.values }

    component VolumeRow: RowLayout {
        id: row
        property var node: null
        property string icon: ""
        property string mutedIcon: ""
        readonly property bool muted: node && node.audio ? node.audio.muted : false
        Layout.fillWidth: true
        spacing: 8
        visible: node !== null && node.audio !== null

        IconButton {
            icon: row.muted ? row.mutedIcon : row.icon
            iconColor: row.muted ? Theme.danger : Theme.textSecondary
            onClicked: row.node.audio.muted = !row.node.audio.muted
        }
        Slider {
            Layout.fillWidth: true
            value: row.node && row.node.audio ? row.node.audio.volume : 0
            fill: row.muted ? Theme.textMuted : Theme.accent
            onMoved: (v) => row.node.audio.volume = v
        }
        UiText {
            Layout.preferredWidth: 36
            horizontalAlignment: Text.AlignRight
            text: row.node && row.node.audio ? Math.round(row.node.audio.volume * 100) + "%" : ""
            muted: true
            mono: true
            small: true
        }
    }

    component DeviceList: ColumnLayout {
        id: list
        property bool sinks: true
        Layout.fillWidth: true
        spacing: 2
        Repeater {
            model: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink === list.sinks)
            delegate: ListItem {
                required property var modelData
                readonly property var current: list.sinks ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
                Layout.fillWidth: true
                title: modelData.description || modelData.nickname || modelData.name
                icon: {
                    const n = (title + " " + (modelData.name || "")).toLowerCase();
                    if (!list.sinks) return n.includes("headset") || n.includes("bluez") ? "󰋎" : "󰍬";
                    if (n.includes("hdmi") || n.includes("displayport")) return "󰍹";
                    if (n.includes("bluez") || n.includes("headphone") || n.includes("headset")) return "󰋋";
                    if (n.includes("dock") || n.includes("usb")) return "󰓃";
                    return "󰓃";
                }
                selected: current !== null && current.id === modelData.id
                onClicked: {
                    if (list.sinks) Pipewire.preferredDefaultAudioSink = modelData;
                    else Pipewire.preferredDefaultAudioSource = modelData;
                }
            }
        }
    }

    SectionHeader { Layout.fillWidth: true; title: "Output"; icon: "󰕾" }
    VolumeRow { node: Pipewire.defaultAudioSink; icon: "󰕾"; mutedIcon: "󰝟" }
    DeviceList { sinks: true }

    Divider {}

    SectionHeader { Layout.fillWidth: true; title: "Microphone"; icon: "󰍬" }
    VolumeRow { node: Pipewire.defaultAudioSource; icon: "󰍬"; mutedIcon: "󰍭" }
    DeviceList { sinks: false }
}

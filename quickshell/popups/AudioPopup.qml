pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs
import qs.ui

GridLayout {
    id: root
    columns: 1
    rowSpacing: 10
    readonly property bool wantsKeyboard: false

    PwObjectTracker { objects: Pipewire.nodes.values }

    component Volume: Level {
        property var node: null
        property string mutedIcon: ""
        property string openIcon: ""
        readonly property bool muted: node && node.audio ? node.audio.muted : false
        Layout.fillWidth: true
        visible: node !== null && node.audio !== null
        icon: muted ? mutedIcon : openIcon
        iconButton: true
        dimmed: muted
        value: node && node.audio ? node.audio.volume : 0
        label: muted ? I18n.tr("Muted") : I18n.percent(Math.round(value * 100))
        onMoved: (v) => node.audio.volume = v
        onIconClicked: node.audio.muted = !node.audio.muted
    }

    component Devices: Group {
        id: list
        property bool sinks: true
        Repeater {
            model: Pipewire.nodes.values.filter(n => n.audio && !n.isStream && n.isSink === list.sinks)
            delegate: ListItem {
                required property var modelData
                readonly property var current: list.sinks ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
                title: modelData.description || modelData.nickname || modelData.name
                icon: {
                    const n = (title + " " + (modelData.name || "")).toLowerCase();
                    if (!list.sinks) return n.includes("headset") || n.includes("bluez") ? "headset_mic" : "mic";
                    if (n.includes("hdmi") || n.includes("displayport")) return "monitor";
                    if (n.includes("bluez") || n.includes("headphone") || n.includes("headset")) return "headphones";
                    return "speaker";
                }
                selected: current !== null && current.id === modelData.id
                onClicked: {
                    if (list.sinks) Pipewire.preferredDefaultAudioSink = modelData;
                    else Pipewire.preferredDefaultAudioSource = modelData;
                }
            }
        }
    }

    Title { Layout.row: 0; title: I18n.tr("Sound") }
    MenuSection {
        menu: "audio"
        name: "speakers"
        Volume { node: Pipewire.defaultAudioSink; openIcon: "volume_up"; mutedIcon: "volume_off" }
        Devices { sinks: true }
    }
    MenuSection {
        menu: "audio"
        name: "microphone"
        Heading { title: I18n.tr("Microphone") }
        Volume { node: Pipewire.defaultAudioSource; openIcon: "mic"; mutedIcon: "mic_off" }
        Devices { sinks: false }
    }
}

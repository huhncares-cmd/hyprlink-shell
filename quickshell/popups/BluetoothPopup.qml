pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import qs
import qs.ui

ColumnLayout {
    id: root
    spacing: 10
    readonly property bool wantsKeyboard: false
    readonly property var adapter: Bluetooth.defaultAdapter

    Component.onCompleted: if (adapter && adapter.enabled) adapter.discovering = true
    Component.onDestruction: if (adapter && adapter.enabled) adapter.discovering = false

    Title {
        title: "Bluetooth"
        IconButton {
            visible: root.adapter && root.adapter.enabled
            icon: root.adapter && root.adapter.discovering ? "bluetooth_searching" : "refresh"
            active: root.adapter && root.adapter.discovering
            onClicked: root.adapter.discovering = !root.adapter.discovering
        }
        Toggle {
            checked: root.adapter ? root.adapter.enabled : false
            onToggled: (v) => { if (root.adapter) root.adapter.enabled = v; }
        }
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: 380

        Repeater {
            model: Bluetooth.devices.values
                .filter(d => (d.name || d.deviceName || "").trim().length > 0)
                .sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || (a.name || "").localeCompare(b.name || ""))

            delegate: ListItem {
                required property var modelData
                icon: modelData.connected ? "bluetooth_connected" : "bluetooth"
                iconColor: selected ? Theme.textOnPrimary : modelData.paired ? Theme.primary : Theme.textDim
                title: modelData.name || modelData.deviceName
                subtitle: (modelData.connected ? I18n.tr("Connected") : modelData.paired ? I18n.tr("Paired") : "")
                    + (modelData.batteryAvailable && modelData.battery > 0 ? ", " + I18n.tr("{percent} battery", { percent: I18n.percent(Math.round(modelData.battery * 100)) }) : "")
                selected: modelData.connected
                onClicked: {
                    if (modelData.connected) {
                        modelData.disconnect();
                    } else if (modelData.paired) {
                        if (!modelData.trusted) modelData.trusted = true;
                        modelData.connect();
                    } else {
                        modelData.pair();
                    }
                }
            }
        }
    }

    UiText {
        Layout.leftMargin: 8
        visible: !root.adapter || !root.adapter.enabled
        text: I18n.tr("Bluetooth is turned off")
        muted: true
    }
}

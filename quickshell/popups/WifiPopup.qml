pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import qs
import qs.ui

ColumnLayout {
    id: root
    spacing: 10

    property var passwordTarget: null
    property var forgetTarget: null
    readonly property bool wantsKeyboard: passwordTarget !== null
    readonly property var device: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null

    Component.onCompleted: if (device) device.scannerEnabled = true
    Component.onDestruction: if (device) device.scannerEnabled = false

    function signalIcon(s: real): string {
        return s >= 0.75 ? "󰤨" : s >= 0.5 ? "󰤥" : s >= 0.25 ? "󰤢" : "󰤟";
    }
    function isOpen(net: var): bool {
        return net.security === WifiSecurityType.Open || net.security === WifiSecurityType.Owe;
    }
    function connectWithPassword() {
        if (passwordTarget && psk.text.length > 0) passwordTarget.connectWithPsk(psk.text);
        passwordTarget = null;
        psk.text = "";
    }
    function confirmForget() {
        if (!forgetTarget) return;
        const net = forgetTarget;
        const ssid = net.name || "";
        forgetTarget = null;
        try { net.forget(); } catch (e) {}
        if (ssid.length > 0) {
            Quickshell.execDetached(["nmcli", "connection", "delete", "id", "--", ssid]);
        }
    }

    SectionHeader {
        Layout.fillWidth: true
        title: "Wi-Fi"
        icon: "󰤨"
        Toggle {
            checked: Networking.wifiEnabled
            onToggled: (v) => Networking.wifiEnabled = v
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.passwordTarget !== null
        spacing: 6

        UiText {
            Layout.fillWidth: true
            text: root.passwordTarget ? "Password for \"" + root.passwordTarget.name + "\"" : ""
            muted: true
        }
        TextField {
            id: psk
            Layout.fillWidth: true
            password: true
            placeholder: "Password"
            onAccepted: root.connectWithPassword()
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Button { text: "Cancel"; onClicked: { root.passwordTarget = null; psk.text = ""; } }
            Button { text: "Connect"; primary: true; onClicked: root.connectWithPassword() }
        }
    }

    Card {
        Layout.fillWidth: true
        visible: root.forgetTarget !== null

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            UiText {
                Layout.fillWidth: true
                text: root.forgetTarget ? "Forget Wi-Fi \"" + root.forgetTarget.name + "\"?" : ""
                strong: true
            }
            UiText {
                Layout.fillWidth: true
                text: "The saved password and profile will be removed."
                small: true
                muted: true
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 6
                Button { text: "Cancel"; onClicked: root.forgetTarget = null }
                Button { text: "Forget"; icon: "󰆴"; danger: true; onClicked: root.confirmForget() }
            }
        }
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: 340

        Repeater {
            model: !root.device || !Networking.wifiEnabled ? [] : root.device.networks.values
                .filter(n => n.name && n.name.trim().length > 0)
                .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))

            delegate: ListItem {
                id: netItem
                required property var modelData
                Layout.fillWidth: true
                icon: root.signalIcon(modelData.signalStrength)
                title: modelData.name
                subtitle: modelData.stateChanging ? "Connecting…" : modelData.connected ? "Connected" : modelData.known ? "Saved" : ""
                selected: modelData.connected

                Icon {
                    visible: !root.isOpen(netItem.modelData)
                    icon: "󰌾"
                    size: 12
                    color: Theme.textMuted
                }

                IconButton {
                    visible: netItem.modelData.known || netItem.modelData.connected
                    icon: "󰆴"
                    size: 26
                    iconSize: 13
                    danger: true
                    onClicked: {
                        root.passwordTarget = null;
                        root.forgetTarget = netItem.modelData;
                    }
                }

                onClicked: {
                    root.forgetTarget = null;
                    if (modelData.connected) modelData.disconnect();
                    else if (modelData.known || root.isOpen(modelData)) modelData.connect();
                    else {
                        root.passwordTarget = modelData;
                        psk.focusInput();
                    }
                }
            }
        }
    }

    UiText {
        visible: !Networking.wifiEnabled
        text: "Wi-Fi is turned off"
        muted: true
    }
}

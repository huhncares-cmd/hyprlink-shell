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
            Quickshell.execDetached(["nmcli", "--", "connection", "delete", "id", ssid]);
        }
    }

    Title {
        title: I18n.tr("Wi-Fi")
        Toggle {
            checked: Networking.wifiEnabled
            onToggled: (v) => Networking.wifiEnabled = v
        }
    }

    Group {
        visible: root.passwordTarget !== null
        GroupBox {
            UiText { Layout.fillWidth: true; text: root.passwordTarget ? I18n.tr("Password for {name}", { name: root.passwordTarget.name }) : ""; strong: true }
            TextField { id: psk; Layout.fillWidth: true; password: true; placeholder: I18n.tr("Password"); onAccepted: root.connectWithPassword() }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Button { Layout.fillWidth: true; text: I18n.tr("Cancel"); onClicked: { root.passwordTarget = null; psk.text = ""; } }
                Button { Layout.fillWidth: true; text: I18n.tr("Connect"); primary: true; onClicked: root.connectWithPassword() }
            }
        }
    }

    Group {
        visible: root.forgetTarget !== null
        GroupBox {
            spacing: 6
            UiText { Layout.fillWidth: true; text: root.forgetTarget ? I18n.tr("Forget {name}?", { name: root.forgetTarget.name }) : ""; strong: true }
            UiText { Layout.fillWidth: true; text: I18n.tr("The saved password is removed as well."); muted: true; wrapMode: Text.WordWrap }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 6
                Button { Layout.fillWidth: true; text: I18n.tr("Cancel"); onClicked: root.forgetTarget = null }
                Button { Layout.fillWidth: true; text: I18n.tr("Forget"); danger: true; onClicked: root.confirmForget() }
            }
        }
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: 380

        Repeater {
            model: !root.device || !Networking.wifiEnabled ? [] : root.device.networks.values
                .filter(n => n.name && n.name.trim().length > 0)
                .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))

            delegate: ListItem {
                id: netItem
                required property var modelData
                icon: Theme.wifiIcon(modelData.signalStrength)
                iconColor: selected ? Theme.textOnPrimary : modelData.known ? Theme.primary : Theme.textDim
                title: modelData.name
                subtitle: modelData.stateChanging ? I18n.tr("Connecting…") : modelData.connected ? I18n.tr("Connected") : modelData.known ? I18n.tr("Saved") : ""
                selected: modelData.connected

                Icon {
                    visible: !root.isOpen(netItem.modelData)
                    icon: "lock"
                    size: 16
                    color: netItem.selected ? Theme.textOnPrimary : Theme.textDim
                }
                IconButton {
                    visible: netItem.modelData.known || netItem.modelData.connected
                    icon: "delete_outline"
                    danger: true
                    ink: netItem.selected ? Theme.textOnPrimary : Theme.textDim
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
        Layout.leftMargin: 8
        visible: !Networking.wifiEnabled
        text: I18n.tr("Wi-Fi is turned off")
        muted: true
    }
}

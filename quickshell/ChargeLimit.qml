pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.ui

// Stops charging early (at 80 % on most laptops), which a battery that is plugged in all day thanks
// with a longer life. UPower does it and remembers it; without a choice in the settings nothing is
// changed. "dock" means: while another screen than the built-in one is connected.
Singleton {
    id: root

    readonly property string choice: Settings.values.charge ?? ""      // "", "off", "dock", "always"
    readonly property bool docked: Quickshell.screens.some(s => !/^(eDP|LVDS|DSI)/.test(s.name))
    readonly property bool wanted: choice === "always" || (choice === "dock" && docked)
    property string device: ""          // "" = no battery that can do it
    property bool enabled: false
    property int end: 80

    function apply() {
        if (root.device === "" || root.choice === "" || root.wanted === root.enabled) return;
        change.command = ["busctl", "call", "org.freedesktop.UPower", root.device, "org.freedesktop.UPower.Device", "EnableChargeThreshold", "b", String(root.wanted)];
        change.running = true;
    }
    onWantedChanged: settle.restart()
    onChoiceChanged: settle.restart()
    Component.onCompleted: look.exec(look.command)

    // A dock takes a moment until its screens are there, and they come and go meanwhile.
    Timer {
        id: settle
        interval: 3000
        onTriggered: look.exec(look.command)
    }

    JsonCommand {
        id: look
        command: ["sh", "-c",
            "for bat in $(busctl call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower EnumerateDevices | grep -o '/[^\"]*/battery_[^\"]*'); do " +
            "set -- $(busctl get-property org.freedesktop.UPower \"$bat\" org.freedesktop.UPower.Device ChargeThresholdSupported ChargeThresholdEnabled ChargeEndThreshold | cut -d' ' -f2); " +
            "[ \"$1\" = true ] && printf '{\"device\":\"%s\",\"enabled\":%s,\"end\":%s}' \"$bat\" \"$2\" \"$3\" && break; done"]
        onResult: (d) => {
            root.enabled = d.enabled;
            root.end = d.end;
            root.device = d.device;
            root.apply();
        }
    }
    Process {
        id: change
        onExited: (code) => {
            if (code === 0) root.enabled = root.wanted;
            else console.warn("ChargeLimit: UPower did not change the charge limit");
        }
    }
}

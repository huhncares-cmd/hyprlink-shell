pragma Singleton
import Quickshell
import Quickshell.Hyprland
import "settings.js" as Parts

// Lock, log out, sleep, reboot and power off: for the system menu, the session screen and the launcher.
Singleton {
    id: root

    readonly property var actions: Parts.menus.find(m => m.id === "power").sections.find(s => s.id === "session").buttons
    readonly property var commands: ({
        lock: ["sh", "-c", "pidof hyprlock >/dev/null || exec hyprlock"],
        sleep: ["systemctl", "suspend"],
        reboot: ["systemctl", "reboot"],
        poweroff: ["systemctl", "poweroff"]
    })

    function run(id: string) {
        Theme.closePopup();
        if (id === "logout") Hyprland.dispatch("hl.dsp.exit()");
        else Quickshell.execDetached(root.commands[id]);
    }

    // The session screen, with one of them chosen already
    function ask(id: string, screen: var) {
        Theme.sessionChoice = id;
        Theme.openPopup("session", screen);
    }
}

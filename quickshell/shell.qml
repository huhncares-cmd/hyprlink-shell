//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.ui

Scope {
    id: root

    JsonCommand {
        id: warmPhone
        onResult: (data) => Theme.cachedPhoneStatus = data
    }

    JsonCommand {
        id: screenQuery
        onResult: (data) => Theme.displayCount = Theme.list(data).filter(m => !m.disabled && m.name !== "FALLBACK").length
    }
    Timer { id: countScreens; interval: 500; running: true; onTriggered: screenQuery.exec(Theme.displaysCommand) }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name.startsWith("monitor") || event.name === "configreloaded") countScreens.restart();
        }
    }

    Component.onCompleted: {
        Quickshell.execDetached(Theme.bridge(["--daemon"]));
        // Re-applies the palette (Hyprland borders reset to the static config on restart)
        Quickshell.execDetached(["python3", Theme.script("theme-sync.py")]);
        warmPhone.exec(Theme.bridge(["--phone-status"]));
    }

    function focusedScreen(): var {
        const mon = Hyprland.focusedMonitor;
        return Quickshell.screens.find(s => mon && s.name === mon.name) ?? Quickshell.screens[0] ?? null;
    }

    // qs ipc call shell <function> [args]
    IpcHandler {
        target: "shell"
        function togglePopup(name: string): void { Theme.togglePopup(name, root.focusedScreen()); }
        function openPopup(name: string): void { Theme.openPopup(name, root.focusedScreen()); }
        function toggleWallpaper(): void { Theme.togglePopup("wallpaper", root.focusedScreen()); }
        function toggleCalendar(): void { Theme.togglePopup("calendar", root.focusedScreen()); }
        function toggleWorkspaces(): void {
            Theme.workspacesFocusSave = false;
            Theme.togglePopup("workspaces", root.focusedScreen());
        }
        function openSaveWorkspace(): void {
            Theme.workspacesFocusSave = true;
            Theme.openPopup("workspaces", root.focusedScreen());
        }
        function toggleAiSidebar(): void { Theme.toggleAiSidebar(root.focusedScreen()); }
        function toggleNotifications(): void { Theme.togglePopup("calendar", root.focusedScreen()); }
        function toggleMedia(): void { Theme.togglePopup("media", root.focusedScreen()); }
        function dismissNotifications(): void { NotificationStore.clearAllToasts(); }
        function closePopups(): void {
            Theme.closePopup();
            Theme.closeAiSidebar();
        }
        function getClipboard(): string { return Quickshell.clipboardText || ""; }
        function setClipboard(text: string): string {
            Quickshell.clipboardText = text;
            return "ok";
        }
    }

    Variants {
        model: Quickshell.screens
        Scope {
            id: perScreen
            required property var modelData
            Bar { targetScreen: perScreen.modelData }
            ControlPopups { targetScreen: perScreen.modelData }
            NotificationOverlay { targetScreen: perScreen.modelData }
            AiSidebar { targetScreen: perScreen.modelData }
        }
    }
}

//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.ui
import qs.settings

Scope {
    id: root

    JsonCommand {
        id: warmPhone
        onResult: (data) => Theme.cachedPhoneStatus = data
    }

    Component.onCompleted: {
        Quickshell.execDetached(Theme.bridge(["--daemon"]));
        // Re-applies the palette (Hyprland borders reset to the static config on restart)
        Quickshell.execDetached(["python3", Theme.script("theme-sync.py")]);
        warmPhone.exec(Theme.bridge(["--phone-status"]));
        ChargeLimit.docked; // it works without being shown, so somebody has to ask for it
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
        function openSettings(page: string): void { Theme.openSettings(page, root.focusedScreen()); }
        function toggleSettings(): void { Theme.toggleSettings(root.focusedScreen()); }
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
        function toggleLauncher(): void { Theme.togglePopup("launcher", root.focusedScreen()); }
        function toggleEmoji(): void {
            if (Theme.activePopup === "emoji") Theme.closePopup();
            else pointer.exec(["sh", "-c", "printf '['; hyprctl -j cursorpos; printf ,; hyprctl -j activewindow; printf ']'"]);
        }
        function toggleSession(): void {
            Theme.sessionChoice = "";
            Theme.togglePopup("session", root.focusedScreen());
        }
        function randomWallpaper(): void { Wallpapers.shuffle(); }
        function toggleMedia(): void { Theme.togglePopup("media", root.focusedScreen()); }
        function dismissNotifications(): void { NotificationStore.clearAllToasts(); }
        function closePopup(): void { Theme.closePopup(); }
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

    // The emoji picker opens at the mouse pointer if that is in the active window, otherwise in its middle.
    JsonCommand {
        id: pointer
        onResult: (d) => {
            const screen = root.focusedScreen(), mouse = d[0], win = d[1] ?? {};
            const [x, y, w, h] = win.at ? [win.at[0], win.at[1], win.size[0], win.size[1]] : [screen?.x ?? 0, screen?.y ?? 0, screen?.width ?? 0, screen?.height ?? 0];
            const inside = mouse.x >= x && mouse.x < x + w && mouse.y >= y && mouse.y < y + h;
            const spot = inside ? mouse : { x: x + w / 2 - 194, y: y + h / 2 - 190 };
            Theme.emojiSpot = screen ? { x: spot.x - screen.x, y: spot.y - screen.y } : null;
            Theme.openPopup("emoji", screen);
        }
    }

    LazyLoader {
        active: Theme.activePopup === "launcher"
        Launcher {}
    }
    LazyLoader {
        active: Theme.activePopup === "emoji"
        EmojiPicker {}
    }
    LazyLoader {
        active: Theme.activePopup === "session"
        SessionScreen {}
    }

    LazyLoader {
        active: Theme.settingsOpen
        SettingsWindow {}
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

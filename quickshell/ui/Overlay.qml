import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs

// A window above everything on the active screen that has the keyboard and closes with a click next
// to it. For what a shortcut opens: launcher, emoji picker, session screen.
PanelWindow {
    id: win
    readonly property real screenWidth: screen ? screen.width : 1920
    readonly property real screenHeight: screen ? screen.height : 1080

    screen: Theme.activeScreen
    anchors { top: true; left: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    focusable: true

    WlrLayershell.namespace: "quickshell-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    HyprlandFocusGrab {
        active: true
        windows: [win]
        onCleared: Theme.closePopup()
    }
}

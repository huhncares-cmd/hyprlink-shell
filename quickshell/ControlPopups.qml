pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.popups

// One popup window per screen; the content is loaded for the active popup only.
PanelWindow {
    id: win
    required property var targetScreen
    screen: targetScreen

    readonly property string mode: Theme.activePopup
    readonly property bool isShowing: mode !== "" && (Theme.activeScreen === targetScreen || Theme.activeScreen === null)
    readonly property real screenWidth: targetScreen ? targetScreen.width : 1920
    readonly property real screenHeight: targetScreen ? targetScreen.height : 1080

    visible: isShowing
    anchors { top: true; right: true }
    margins {
        top: 6
        right: (mode === "calendar" || mode === "media") ? Math.max(12, Math.floor((screenWidth - implicitWidth) / 2)) : 12
    }
    implicitWidth: ({ wallpaper: 500, calendar: 440, workspaces: 430, media: 380 })[mode] ?? 360
    implicitHeight: card.height + 8
    exclusiveZone: 0
    color: "transparent"
    focusable: true

    WlrLayershell.namespace: "quickshell-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: loader.item && loader.item.wantsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    HyprlandFocusGrab {
        active: win.isShowing
        windows: [win]
        onCleared: Theme.closePopup()
    }

    Rectangle {
        id: card
        width: parent.width
        height: Math.min(loader.implicitHeight + 32, win.screenHeight - 72)
        radius: Theme.radiusLarge
        color: Theme.alpha(Theme.bgBase, 0.97)
        border.width: 1
        border.color: Theme.alpha(Theme.borderFocus, 0.6)
        clip: true

        Flickable {
            anchors { fill: parent; margins: 16 }
            contentWidth: width
            contentHeight: loader.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Loader {
                id: loader
                width: parent.width
                active: win.isShowing
                sourceComponent: ({
                    wifi: wifiPopup,
                    bluetooth: bluetoothPopup,
                    audio: audioPopup,
                    power: systemPopup,
                    wallpaper: wallpaperPopup,
                    calendar: calendarPopup,
                    media: mediaPopup,
                    clipboard: clipboardPopup,
                    workspaces: workspacePopup,
                    notifications: calendarPopup,
                })[win.mode] ?? null
            }
        }
    }

    Component { id: wifiPopup; WifiPopup {} }
    Component { id: bluetoothPopup; BluetoothPopup {} }
    Component { id: audioPopup; AudioPopup {} }
    Component { id: systemPopup; SystemPopup {} }
    Component { id: wallpaperPopup; WallpaperPopup {} }
    Component { id: calendarPopup; CalendarPopup {} }
    Component { id: mediaPopup; MediaPopup {} }
    Component { id: clipboardPopup; ClipboardPopup {} }
    Component { id: workspacePopup; WorkspacePopup {} }
}

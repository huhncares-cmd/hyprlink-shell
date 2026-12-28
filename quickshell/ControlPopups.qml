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
    // Kept until the popup closes: taking the keyboard back would end the focus grab and close it.
    property bool keyboard: false
    readonly property bool wantsKeyboard: loader.item !== null && loader.item.wantsKeyboard === true
    onWantsKeyboardChanged: if (wantsKeyboard) keyboard = true
    onIsShowingChanged: if (!isShowing) keyboard = false
    readonly property real screenWidth: targetScreen ? targetScreen.width : 1920
    readonly property real screenHeight: targetScreen ? targetScreen.height : 1080

    visible: isShowing
    anchors { top: !Settings.atBottom; bottom: Settings.atBottom; right: true }
    margins {
        top: 4
        bottom: 4
        right: (mode === "calendar" || mode === "media") ? Math.max(12, Math.floor((screenWidth - implicitWidth) / 2)) : 12
    }
    implicitWidth: ({ wallpaper: 520, calendar: 440, workspaces: 440, displays: 440 })[mode] ?? 388
    implicitHeight: card.height + 8
    exclusiveZone: 0
    color: "transparent"
    focusable: true

    WlrLayershell.namespace: "quickshell-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: keyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    HyprlandFocusGrab {
        active: win.isShowing
        windows: [win]
        onCleared: Theme.closePopup()
    }

    Rectangle {
        id: card
        width: parent.width
        height: Math.min(loader.implicitHeight + 28, win.screenHeight - 72)
        radius: Theme.radiusOuter
        color: Theme.surface
        // Barely visible on a wallpaper, but separates the window from a black one behind it
        border.width: 1
        border.color: Theme.containerHigh

        Flickable {
            anchors { fill: parent; margins: 14 }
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
                    displays: displaysPopup,
                    more: morePopup,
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
    Component { id: displaysPopup; DisplaysPopup {} }
    Component { id: morePopup; MorePopup {} }
}

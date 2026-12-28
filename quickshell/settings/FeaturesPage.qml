pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// What runs in the background. Icons and menus are on the other pages.
ColumnLayout {
    id: root
    spacing: 10
    readonly property var phone: Theme.cachedPhoneStatus
    readonly property bool linked: phone.bridge !== undefined

    JsonCommand { id: status; onResult: (data) => Theme.cachedPhoneStatus = data }
    Component.onCompleted: status.exec(Theme.bridge(["--phone-status"]))
    function hyprlink(option: string) {
        status.exec(["sh", "-c", "HL=\"$(command -v hyprlink || echo \"$HOME/.local/bin/hyprlink\")\"; \"$HL\" \"$1\" >/dev/null; \"$HL\" --phone-status", "_", option]);
    }

    Hint { text: "These run in the background. Off means they really stop. To only hide a button, use Bar or Menus." }

    Heading { title: "HyprLink" }
    Group {
        ListItem {
            icon: "smartphone"
            title: "Phone connection"
            subtitle: root.linked ? "Lets paired phones reach this computer" : "Needs HyprLink"
            interactive: false
            Toggle {
                enabled: root.linked
                checked: root.linked && root.phone.bridge.running === true
                onToggled: root.hyprlink("--toggle")
            }
        }
        ListItem {
            icon: "chat_bubble"
            title: "Assistant"
            subtitle: root.phone.ai_available === true ? "Here and on the phone" : "Needs HyprLink"
            interactive: false
            Toggle {
                enabled: root.phone.ai_available === true
                checked: Theme.aiEnabled
                onToggled: (v) => root.hyprlink(v ? "--ai-enable" : "--ai-disable")
            }
        }
        ListItem {
            visible: root.linked
            icon: "tune"
            title: "More in HyprLink"
            subtitle: "What the phone may do, clipboard, updates"
            onClicked: {
                Theme.settingsOpen = false;
                Quickshell.execDetached(Theme.bridge(["gui", "--page", "settings"]));
            }
            Icon { icon: "open_in_new"; size: 18; color: Theme.textDim; Layout.rightMargin: 6 }
        }
    }

    Heading { title: "This shell" }
    Group {
        ListItem {
            icon: "notifications"
            title: "Notifications"
            subtitle: Settings.on("notifications") ? "Shows messages from apps and your phone" : "Another program can show them after the next login"
            onClicked: Settings.setOn("notifications", !Settings.on("notifications"))
            Toggle {
                checked: Settings.on("notifications")
                onToggled: (v) => Settings.setOn("notifications", v)
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui
import "../settings.js" as Parts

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

    Hint { text: I18n.tr("These run in the background. Off means they really stop. To only hide a button, use Bar or Menus.") }

    Heading { title: "HyprLink" }
    Group {
        ListItem {
            icon: "smartphone"
            title: I18n.tr("Phone connection")
            subtitle: root.linked ? I18n.tr("Lets paired phones reach this computer") : I18n.tr("Needs HyprLink")
            interactive: false
            Toggle {
                enabled: root.linked
                checked: root.linked && root.phone.bridge.running === true
                onToggled: root.hyprlink("--toggle")
            }
        }
        ListItem {
            icon: "chat_bubble"
            title: I18n.tr("Assistant")
            subtitle: root.phone.ai_available === true ? I18n.tr("Here and on the phone") : I18n.tr("Needs HyprLink")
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
            title: I18n.tr("More in HyprLink")
            subtitle: I18n.tr("What the phone may do, clipboard, updates")
            onClicked: {
                Theme.settingsOpen = false;
                Quickshell.execDetached(Theme.bridge(["gui", "--page", "settings"]));
            }
            Icon { icon: "open_in_new"; size: 18; color: Theme.textDim; Layout.rightMargin: 6 }
        }
    }

    Heading { title: I18n.tr("This shell") }
    Group {
        ListItem {
            icon: "notifications"
            title: I18n.tr("Notifications")
            subtitle: Settings.on("notifications") ? I18n.tr("Shows messages from apps and your phone") : I18n.tr("Another program can show them after the next login")
            onClicked: Settings.setOn("notifications", !Settings.on("notifications"))
            Toggle {
                checked: Settings.on("notifications")
                onToggled: (v) => Settings.setOn("notifications", v)
            }
        }
    }

    Heading { visible: ChargeLimit.device !== ""; title: I18n.tr("Stop charging at {percent}", { percent: I18n.percent(ChargeLimit.end) }) }
    Segmented {
        visible: ChargeLimit.device !== ""
        options: [{ label: I18n.tr("Never"), value: "off" }, { label: I18n.tr("At the dock"), value: "dock" }, { label: I18n.tr("Always"), value: "always" }]
        current: ChargeLimit.choice || (ChargeLimit.enabled ? "always" : "off")
        onPicked: (v) => Settings.change({ charge: v })
    }
    Hint {
        visible: ChargeLimit.device !== ""
        text: I18n.tr("Good for a battery that is plugged in all day. At the dock means while another screen is connected.")
    }

    Heading { title: I18n.tr("Language") }
    Segmented {
        options: [{ label: I18n.tr("Automatic"), value: "auto" }].concat(Parts.languages.map(l => ({ label: l.name, value: l.id })))
        current: Settings.values.language
        onPicked: (v) => Settings.change({ language: v })
    }
    Hint { text: I18n.tr("Automatic is the language of the system. HyprLink on this computer follows this choice.") }
}

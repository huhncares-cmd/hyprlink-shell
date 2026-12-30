import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs
import qs.ui
import "../settings.js" as Parts

// Where the screens stand, their desktops, and what closing the laptop does.
ColumnLayout {
    id: root
    spacing: 10

    function setLid(option: string, value: bool) {
        Settings.change({ lid: Object.assign({}, Desk.lid, { [option]: value }) });
    }

    SetupHint { visible: !Desk.ready }
    ScreenDesk { visible: Desk.ready; Layout.fillWidth: true; showDesktops: true }

    Heading { visible: Desk.ready; title: I18n.tr("Desktops") }
    Segmented {
        visible: Desk.ready
        options: [
            { label: I18n.tr("Own for each screen"), value: false },
            { label: I18n.tr("Shared by all screens"), value: true }
        ]
        current: Desk.shared
        onPicked: (v) => Settings.change({ desktops: { shared: v, count: Desk.count } })
    }
    Hint {
        visible: Desk.ready
        text: Desk.shared ? I18n.tr("Every desktop can be shown on every screen: it opens where you are.")
            : I18n.tr("Every desktop stays on its screen. The primary screen has the first ones.")
    }
    Group {
        visible: Desk.ready && Desk.shared
        ListItem {
            interactive: false
            icon: "filter_none"
            title: I18n.tr("Number of desktops")
            Stepper { value: Desk.count; onMoved: (v) => Settings.change({ desktops: { shared: true, count: v } }) }
        }
    }

    Heading { visible: lid.visible; title: I18n.tr("When the laptop is closed") }
    Group {
        id: lid
        visible: Desk.ready && Desk.info.laptop === true
        ListItem {
            title: I18n.tr("Turn its screen off")
            subtitle: I18n.tr("While another screen is connected")
            onClicked: root.setLid("screen_off", !Desk.lid.screen_off)
            Toggle { checked: Desk.lid.screen_off === true; onToggled: (v) => root.setLid("screen_off", v) }
        }
        ListItem {
            title: I18n.tr("Lock the computer")
            onClicked: root.setLid("lock", !Desk.lid.lock)
            Toggle { checked: Desk.lid.lock === true; onToggled: (v) => root.setLid("lock", v) }
        }
    }

    // Only where hypridle asks for it
    FileView { id: idle; path: Settings.configDir + "/hypr/hypridle.conf"; blockLoading: true; printErrors: false }
    Heading { visible: autoLock.visible; title: I18n.tr("Lock on battery") }
    Segmented {
        id: autoLock
        visible: idle.text().includes("auto-lock.sh")
        options: Parts.lockTimes.map(m => ({ value: m, label: m === 0 ? I18n.tr("Never") : I18n.tr("{n} min", { n: m }) }))
        current: Settings.values.autoLock
        onPicked: (v) => Settings.change({ autoLock: v })
    }
    Hint { visible: autoLock.visible; text: I18n.tr("After this time without any input. While it is plugged in, the screen never locks by itself.") }
}

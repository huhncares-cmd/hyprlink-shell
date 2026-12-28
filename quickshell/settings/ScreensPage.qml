import QtQuick
import QtQuick.Layouts
import qs
import qs.ui

// Where the screens stand, their desktops, and what closing the laptop does.
ColumnLayout {
    id: root
    spacing: 10

    function setLid(option: string, value: bool) {
        Settings.change({ lid: Object.assign({}, Desk.lid, { [option]: value }) });
    }

    SetupHint { visible: !Desk.ready }
    ScreenDesk { visible: Desk.ready; Layout.fillWidth: true; showDesktops: true }

    Heading { visible: Desk.ready; title: "Desktops" }
    Segmented {
        visible: Desk.ready
        options: [
            { label: "Own for each screen", value: false },
            { label: "Shared by all screens", value: true }
        ]
        current: Desk.shared
        onPicked: (v) => Settings.change({ desktops: { shared: v, count: Desk.count } })
    }
    Hint {
        visible: Desk.ready
        text: Desk.shared ? "Every desktop can be shown on every screen: it opens where you are."
            : "Every desktop stays on its screen. The primary screen has the first ones."
    }
    Group {
        visible: Desk.ready && Desk.shared
        ListItem {
            interactive: false
            icon: "filter_none"
            title: "Number of desktops"
            Stepper { value: Desk.count; onMoved: (v) => Settings.change({ desktops: { shared: true, count: v } }) }
        }
    }

    Heading { visible: lid.visible; title: "When the laptop is closed" }
    Group {
        id: lid
        visible: Desk.ready && Desk.info.laptop === true
        ListItem {
            title: "Turn its screen off"
            subtitle: "While another screen is connected"
            onClicked: root.setLid("screen_off", !Desk.lid.screen_off)
            Toggle { checked: Desk.lid.screen_off === true; onToggled: (v) => root.setLid("screen_off", v) }
        }
        ListItem {
            title: "Lock the computer"
            onClicked: root.setLid("lock", !Desk.lid.lock)
            Toggle { checked: Desk.lid.lock === true; onToggled: (v) => root.setLid("lock", v) }
        }
    }
}

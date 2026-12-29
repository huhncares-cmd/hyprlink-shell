pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import "../settings.js" as Parts

// The menus themselves, to be changed right where one looks at them.
ColumnLayout {
    id: root
    spacing: 10
    property string menu: Parts.menus[0].id

    Segmented {
        options: Parts.menus.map(m => ({ label: I18n.tr(m.name), icon: m.icon, value: m.id }))
        current: root.menu
        onPicked: (v) => root.menu = v
    }
    Hint {
        text: root.menu === "power" ? I18n.tr("Drag the sections, or hide them on the right. Click a round button to hide or show it.")
            : I18n.tr("Drag the sections, or hide them on the right.")
    }

    MenuEditor {
        Layout.fillWidth: true
        menu: root.menu
    }

    Button {
        Layout.topMargin: 8
        text: I18n.tr("Reset this menu")
        icon: "restart_alt"
        onClicked: Settings.resetMenu(root.menu)
    }
}

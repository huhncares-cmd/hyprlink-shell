import QtQuick.Layouts
import Quickshell
import qs

// Part of a menu that can be moved or left out in the settings. The menu is a GridLayout with one
// column, whose rows follow the chosen order. While it is edited, hidden parts are pale instead of gone.
ColumnLayout {
    property string menu: ""
    property string name: ""
    property bool available: true
    readonly property bool chosen: Settings.shows(menu, name)
    readonly property bool editing: QsWindow.window?.previews === true
    Layout.fillWidth: true
    Layout.row: Settings.values.menus[menu].indexOf(name) + 1
    Layout.minimumHeight: editing ? 46 : 0
    visible: available && (chosen || editing)
    opacity: chosen ? 1 : 0.3
    spacing: 10
}
